# Only the public settings for this staging project may enter the web bundle.
$ErrorActionPreference='Stop'
Push-Location (Join-Path $PSScriptRoot '..')
try {
    $settings = Get-Content .env.flutter -Raw | ConvertFrom-StringData
    $unexpected = $settings.Keys | Where-Object {$_ -notin @('SUPABASE_URL','HMS_SCHEMA_VERSION','SUPABASE_PUBLISHABLE_KEY')}
    if ($unexpected -or $settings.SUPABASE_URL -ne 'https://wcqupnyrowjovqabocrr.supabase.co' -or
        $settings.HMS_SCHEMA_VERSION -ne 'staff_v2' -or $settings.SUPABASE_PUBLISHABLE_KEY -notlike 'sb_publishable_*') {
        throw 'Check the three public staging settings in .env.flutter.'
    }
    flutter build web --release --no-pub --no-wasm-dry-run --no-web-resources-cdn --dart-define-from-file=.env.flutter
    if ($LASTEXITCODE -ne 0) {throw 'Flutter web compilation failed.'}
    $client=[IO.File]::ReadAllText((Resolve-Path 'build/web/main.dart.js').Path)
    if (!$client.Contains($settings.SUPABASE_URL) -or !$client.Contains($settings.SUPABASE_PUBLISHABLE_KEY) -or $client -match 'sb_secret_[A-Za-z0-9_-]{12,}') {
        throw 'Public web configuration verification failed.'
    }
    Write-Output 'PASS public project configuration in compiled app'
} finally {Pop-Location}
