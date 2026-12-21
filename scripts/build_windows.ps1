# Build the Windows release on hosts with either Visual Studio desktop
# development or standalone MSVC and the per-user Windows SDK tools.
[CmdletBinding()]
param([switch]$Connected)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $env:LOCALAPPDATA 'AlHaqHMS\build-tools'
$oldPath, $oldInclude, $oldLib = $env:Path, $env:INCLUDE, $env:LIB
Push-Location $root
try {
    if (!(Test-Path .flutter-plugins-dependencies) -or !(Test-Path .dart_tool/package_config.json)) {
        $ErrorActionPreference = 'Continue'
        $restore = & flutter pub get 2>&1
        $restoreCode = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        # Flutter can fail to create links after successfully resolving packages.
        if ($restoreCode -and ($restore -join ' ') -notmatch 'requires symlink support') {
            throw ($restore -join [Environment]::NewLine)
        }
    }
    # Dart recognizes directory junctions as links even without Developer Mode.
    $links = New-Item -ItemType Directory -Force 'windows/flutter/ephemeral/.plugin_symlinks'
    $metadata = Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json
    foreach ($plugin in $metadata.plugins.windows) {
        $path = Join-Path $links.FullName $plugin.name
        $source = (Resolve-Path -LiteralPath $plugin.path).Path
        if (!(Test-Path -LiteralPath $path)) {
            New-Item -ItemType Junction -Path $path -Target $source | Out-Null
        } elseif ((Get-Item -LiteralPath $path -Force).Target -and
                  ((Get-Item -LiteralPath $path -Force).Target[0].TrimEnd('\') -ne $source.TrimEnd('\'))) {
            throw "Stale plugin link $path. Run flutter clean and retry."
        }
    }
    $options = @('build', 'windows', '--release', '--no-pub')
    if ($Connected) { $options += '--dart-define-from-file=.env.flutter' }
    # Flutter writes generated_config.cmake before checking Visual Studio.
    $ErrorActionPreference = 'Continue'
    $output = & flutter @options 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if (!$code) {
        $output | Write-Output
        return
    }
    if (($output -join ' ') -notmatch 'Unable to find suitable Visual Studio toolchain') {
        throw ($output -join [Environment]::NewLine)
    }

    Write-Host 'Using standalone MSVC, CMake and Ninja.'
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $vs = & $vswhere -products '*' -all -latest -property installationPath
    $vc = (Get-ChildItem "$vs\VC\Tools\MSVC" -Directory | Sort-Object Name -Descending | Select-Object -First 1).FullName
    $sdk = Join-Path $tools 'sdk'
    $headers = Join-Path $sdk 'Include\10.0.26100.0'
    $bin = Join-Path $sdk 'bin\10.0.26100.0\x64'
    foreach ($file in @("$vc\bin\Hostx64\x64\cl.exe", "$bin\rc.exe", "$headers\um\Windows.h",
                        "$tools\atl\include\atlstr.h", "$tools\cmake\bin\ninja.exe", "$sdk\um\x64\kernel32.lib")) {
        if (!(Test-Path -LiteralPath $file)) {
            throw "Missing $file. Install Visual Studio Desktop development with C++, ATL, CMake and the Windows SDK."
        }
    }
    $env:Path = "$tools\cmake\bin;$vc\bin\Hostx64\x64;$bin;$oldPath"
    $env:INCLUDE = "$vc\include;$tools\atl\include;$headers\ucrt;$headers\shared;$headers\um;$headers\winrt;$headers\cppwinrt"
    $env:LIB = "$vc\lib\x64;$tools\atl\lib\x64;$sdk\ucrt\x64;$sdk\um\x64"
    $build = 'build/windows/ninja-x64'
    $release = Join-Path $root 'build\windows\x64\runner\Release'
    & cmake.exe -S windows -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release -DFLUTTER_TARGET_PLATFORM=windows-x64 "-DCMAKE_INSTALL_PREFIX:PATH=$release"
    if ($LASTEXITCODE) { throw 'Windows CMake configuration failed.' }
    & cmake.exe --build $build --target install --parallel 3
    if ($LASTEXITCODE) { throw 'Windows release build failed.' }
    # Ship the runtime used by the standalone compiler alongside the app.
    $version = Split-Path -Leaf $vc
    $crt = Get-ChildItem "$vs\VC\Redist\MSVC\$version\x64\Microsoft.VC*.CRT" -Directory | Select-Object -First 1
    if ($crt) {
        foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
            Copy-Item -LiteralPath (Join-Path $crt.FullName $dll) -Destination $release
        }
    }
    foreach ($item in 'flutter_application_1.exe', 'flutter_windows.dll', 'data\app.so', 'data\flutter_assets') {
        if (!(Test-Path -LiteralPath (Join-Path $release $item))) { throw "Missing Windows output $item" }
    }
    Write-Host "Built $release\flutter_application_1.exe"
} finally {
    $env:Path, $env:INCLUDE, $env:LIB = $oldPath, $oldInclude, $oldLib
    Pop-Location
}
