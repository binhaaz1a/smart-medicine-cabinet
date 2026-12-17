$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$config = Get-Content -Raw app/firebase.web.json | ConvertFrom-Json
foreach ($name in 'FIREBASE_API_KEY','FIREBASE_APP_ID','FIREBASE_PROJECT_ID','FIREBASE_SENDER_ID','FIREBASE_AUTH_DOMAIN') {
    if ([string]::IsNullOrWhiteSpace($config.$name)) { throw "Missing $name" }
}
if ($config.private_key -or $config.FIREBASE_APP_ID -notmatch ':web:' -or $config.MONITOR_ONLY -ne $true) {
    throw 'Use Firebase Web app settings and MONITOR_ONLY=true. Never use an Admin key here.'
}
$project = $config.FIREBASE_PROJECT_ID
if ($project -notmatch '^[a-z][a-z0-9-]+$') { throw 'Invalid project ID' }
Push-Location app
try {
    & C:\dev\flutter-sdk\bin\flutter.bat build web --release --no-web-resources-cdn --output=build/monitor --dart-define-from-file=firebase.web.json
    if ($LASTEXITCODE -ne 0) { throw 'Flutter build failed' }
} finally { Pop-Location }
Write-Host "Deploy Hosting and Firestore rules to $project"
& npx.cmd --yes firebase-tools@14 deploy --config firebase.monitor.json --project $project --only "firestore:rules,hosting"
if ($LASTEXITCODE -ne 0) { throw 'Firebase deploy failed' }
