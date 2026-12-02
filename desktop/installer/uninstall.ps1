# Removes Island: stops it, deletes its shortcuts and program folder.
# Asks before deleting your notes and settings.
$ErrorActionPreference = 'Continue'
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Island'
$data = Join-Path $env:LOCALAPPDATA 'Island'

Write-Host ''
Write-Host '  Uninstalling Island...' -ForegroundColor White

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match 'island-host\.ps1|media-watch\.ps1|ai-watch\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

foreach ($file in @(
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Island.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Island.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Uninstall Island.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Startup')) 'Island.lnk'))) {
    if (Test-Path $file) { Remove-Item -Force $file }
}

$answer = Read-Host '  Also delete your Island notes, pinned clips and settings? (y/N)'
if ($answer -match '^(y|yes)$' -and (Test-Path $data)) {
    Remove-Item -Recurse -Force $data
    Write-Host '  Your Island data was deleted.' -ForegroundColor Gray
}

# The program folder holds this script, so remove it after we exit.
Start-Process -WindowStyle Hidden cmd.exe -ArgumentList "/c timeout /t 2 /nobreak >nul & rmdir /s /q `"$dest`""
Write-Host '  Island was removed.' -ForegroundColor Green
Write-Host ''
