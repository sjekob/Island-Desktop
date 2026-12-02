# Installs Island (desktop overlay) for the current Windows user. No admin rights needed.
# Copies the app to %LOCALAPPDATA%\Programs\Island, adds Desktop + Start menu shortcuts,
# optionally starts it when you sign in, then opens it.
# -Startup yes|no answers the "start when you sign in" question without asking.
param([ValidateSet('ask', 'yes', 'no')][string]$Startup = 'ask')
$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Island'

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }

Say ''
Say '  Island for Windows' 'White'
Say '  -----------------' 'DarkGray'

# 1. Edge WebView2 runtime (built into Windows 11 and up-to-date Windows 10)
$webview2 = @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
    'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
    'HKCU:\Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
) | ForEach-Object { (Get-ItemProperty $_ -ErrorAction SilentlyContinue).pv } | Where-Object { $_ -and $_ -ne '0.0.0.0' }
if (-not $webview2) {
    Say '  Island needs the Microsoft Edge WebView2 Runtime, which is missing on this PC.' 'Yellow'
    Say '  Opening the download page. Install it, then run "Install Island" again.' 'Yellow'
    Start-Process 'https://developer.microsoft.com/microsoft-edge/webview2/#download'
    exit 1
}

# 2. Close a running copy so files can be replaced
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match 'island-host\.ps1|media-watch\.ps1|ai-watch\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

# 3. Copy files
Say "  Installing to $dest"
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
$null = New-Item -ItemType Directory -Force $dest
foreach ($item in 'app', 'host', 'media-common.ps1', 'media-watch.ps1', 'audio.ps1', 'ai-watch.ps1', 'claude-limits.ps1', 'island.ico', 'uninstall.ps1', 'Uninstall Island.cmd', 'README.txt') {
    Copy-Item -Recurse -Force (Join-Path $source $item) $dest
}
# Files from the internet are marked by Windows; this copy is trusted now.
Get-ChildItem -Recurse -File $dest | Unblock-File

# 4. Shortcuts
$hostScript = Join-Path $dest 'host\island-host.ps1'
$shell = New-Object -ComObject WScript.Shell
function New-Shortcut([string]$file) {
    $link = $shell.CreateShortcut($file)
    $link.TargetPath = Join-Path $env:WINDIR 'System32\conhost.exe'
    $link.Arguments = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "' + $hostScript + '"'
    $link.WorkingDirectory = Join-Path $dest 'host'
    $link.IconLocation = (Join-Path $dest 'island.ico') + ',0'
    $link.Description = 'Island'
    $link.Save()
}
New-Shortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Island.lnk')
New-Shortcut (Join-Path ([Environment]::GetFolderPath('Programs')) 'Island.lnk')

$uninstall = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'Uninstall Island.lnk'))
$uninstall.TargetPath = Join-Path $dest 'Uninstall Island.cmd'
$uninstall.WorkingDirectory = $dest
$uninstall.Save()
Say '  Added Island to your desktop and Start menu.' 'Green'

# 5. Start with Windows?
$answer = switch ($Startup) {
    'yes' { 'y' }
    'no' { 'n' }
    default { Read-Host '  Start Island automatically when you sign in? (Y/n)' }
}
$startupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Island.lnk'
if ($answer -notmatch '^(n|no)$') {
    New-Shortcut $startupLink
    Say '  Island will start when you sign in. (Turn it off any time from its tray icon.)' 'Green'
}
elseif (Test-Path $startupLink) { Remove-Item $startupLink }

# 6. Open it
Start-Process (Join-Path ([Environment]::GetFolderPath('Programs')) 'Island.lnk')
Say ''
Say '  Done! Island is at the top of your screen. Click it to open.' 'White'
Say '  Its icon is in the tray (bottom-right). Right-click it for options or to quit.' 'Gray'
Say ''
