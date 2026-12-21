# Use the local Flutter SDK assets on Windows where the test server can miss the CanvasKit route.
$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
$code = 1
$owned = @()
try {
    $flutterRoot = Split-Path -Parent (Split-Path -Parent (Get-Command flutter).Source)
    $source = Join-Path $flutterRoot 'bin\cache\flutter_web_sdk\canvaskit'
    $dest = Join-Path (Resolve-Path 'test').Path 'canvaskit'
    if (!(Test-Path -LiteralPath $dest)) {
        New-Item -ItemType Directory -Path $dest | Out-Null
        $owned += $dest
        foreach ($variant in @('', 'chromium', 'webparagraph')) {
            if ($variant) {New-Item -ItemType Directory -Path (Join-Path $dest $variant) | Out-Null}
            foreach ($name in @('canvaskit.js','canvaskit.wasm')) {
                $relative = if ($variant) {Join-Path $variant $name} else {$name}
                Copy-Item -LiteralPath (Join-Path $source $relative) -Destination (Join-Path $dest $relative)
            }
        }
    }
    $fonts = Join-Path (Resolve-Path 'test').Path 'qa_fonts'
    if (!(Test-Path -LiteralPath $fonts)) {
        New-Item -ItemType Directory -Path $fonts | Out-Null
        $owned += $fonts
        Get-ChildItem 'assets/fonts' -Filter '*.ttf' -File | Copy-Item -Destination $fonts
    }
    flutter test --platform chrome --no-pub --reporter expanded
    $code = $LASTEXITCODE
} finally {
    foreach ($path in $owned) {
        $actual=(Resolve-Path -LiteralPath $path).Path
        $allowed=@((Join-Path (Resolve-Path 'test').Path 'canvaskit'),(Join-Path (Resolve-Path 'test').Path 'qa_fonts'))
        if ($actual -in $allowed -and !((Get-Item -LiteralPath $actual).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $actual -Recurse -Force
        }
    }
    Pop-Location
}
exit $code
