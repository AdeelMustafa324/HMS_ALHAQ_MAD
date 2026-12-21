$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
$privateValues = @{}
try {
    node scripts/demo_check.mjs
    if ($LASTEXITCODE -ne 0) { throw 'Demo checks failed. Follow the actions above.' }
    $answer = Read-Host 'Seed synthetic DEMO records on the configured test project? [y/N]'
    if ($answer -match '^(y|yes)$') {
        node scripts/demo_seed.mjs
        if ($LASTEXITCODE -eq 2) { Write-Warning 'Review skipped items above before presenting.' }
        elseif ($LASTEXITCODE -ne 0) { throw 'Demo seed stopped.' }
    }
    foreach ($name in @('SUPABASE_SECRET_KEY','SUPABASE_SERVICE_ROLE_KEY','HMS_SUPABASE_SECRET_KEY','HMS_DEMO_ADMIN_PASSWORD','HMS_DEMO_STAFF_PASSWORD','SUPABASE_ACCESS_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name, 'Process')
        if ($null -ne $value) {
            $privateValues[$name] = $value
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
    }
    flutter run -d chrome --dart-define-from-file=.env.flutter
    if ($LASTEXITCODE -ne 0) { throw 'Flutter launch failed.' }
} finally {
    foreach ($name in $privateValues.Keys) {
        [Environment]::SetEnvironmentVariable($name, $privateValues[$name], 'Process')
    }
    Pop-Location
}
