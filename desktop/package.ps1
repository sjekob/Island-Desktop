# Builds public\downloads\Island-Windows.zip (the "Download for Windows" file on the site).
# Run after changing the page or the desktop host, then commit the zip:
#   powershell -ExecutionPolicy Bypass -File desktop\package.ps1
$ErrorActionPreference = 'Stop'
$desktop = $PSScriptRoot
$web = Split-Path $desktop -Parent

# 1. Fresh page build
Push-Location $web
try {
    & npm.cmd run build
    if ($LASTEXITCODE -ne 0) { throw 'npm run build failed' }
}
finally { Pop-Location }

# 2. Stage the files
$stagingRoot = Join-Path $env:TEMP 'island-package'
$stage = Join-Path $stagingRoot 'Island'
if (Test-Path $stagingRoot) { Remove-Item -Recurse -Force $stagingRoot }
$null = New-Item -ItemType Directory -Force $stage, (Join-Path $stage 'host')

# Page (without the downloads folder, so the zip never contains itself)
Copy-Item -Recurse (Join-Path $web 'dist') (Join-Path $stage 'app')
$nested = Join-Path $stage 'app\downloads'
if (Test-Path $nested) { Remove-Item -Recurse -Force $nested }

Copy-Item (Join-Path $desktop 'host\island-host.ps1'), (Join-Path $desktop 'host\sidebar.ps1'), (Join-Path $desktop 'host\bridge.js') (Join-Path $stage 'host')
Copy-Item -Recurse (Join-Path $desktop 'host\webview2') (Join-Path $stage 'host\webview2')
Copy-Item (Join-Path $desktop 'media-common.ps1'), (Join-Path $desktop 'media-watch.ps1'), (Join-Path $desktop 'audio.ps1'), (Join-Path $desktop 'ai-watch.ps1'), (Join-Path $desktop 'claude-limits.ps1'), (Join-Path $desktop 'island.ico') $stage
Copy-Item (Join-Path $desktop 'installer\*') $stage

# .cmd and .txt files with Windows line endings
Get-ChildItem $stage -File | Where-Object { $_.Extension -in '.cmd', '.txt' } | ForEach-Object {
    $text = [IO.File]::ReadAllText($_.FullName) -replace "`r?`n", "`r`n"
    [IO.File]::WriteAllText($_.FullName, $text, [Text.Encoding]::ASCII)
}

# 3. Zip
$outDir = Join-Path $web 'public\downloads'
$null = New-Item -ItemType Directory -Force $outDir
$zip = Join-Path $outDir 'Island-Windows.zip'
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path $stage -DestinationPath $zip
Remove-Item -Recurse -Force $stagingRoot

$size = [Math]::Round((Get-Item $zip).Length / 1MB, 2)
Write-Host "Built $zip ($size MB)" -ForegroundColor Green
