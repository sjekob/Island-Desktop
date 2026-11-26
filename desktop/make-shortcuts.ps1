# Creates "Island" shortcuts (desktop + Start menu) that open the desktop overlay.
# They start host\island-host.ps1 (PowerShell + Edge WebView2, all Microsoft-signed, so Smart App Control allows it)
# through conhost --headless, so no console window appears.
# -Startup also starts Island when you sign in to Windows (Startup folder).
# Run again any time; it overwrites the old shortcuts.
param([switch]$Startup)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$appDir = $PSScriptRoot
$hostScript = Join-Path $appDir 'host\island-host.ps1'
$conhost = Join-Path $env:WINDIR 'System32\conhost.exe'
$icon = Join-Path $appDir 'island.ico'
if (-not (Test-Path $hostScript)) { throw "Missing $hostScript" }

# ---- Icon: black pill with white outline and dot (256 px PNG inside an .ico) ----
$size = 256
$bmp = New-Object System.Drawing.Bitmap $size, $size
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.Clear([System.Drawing.Color]::Transparent)
$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$h = 120; $y = ($size - $h) / 2; $x = 16; $w = $size - 32
$path.AddArc($x, $y, $h, $h, 90, 180)
$path.AddArc($x + $w - $h, $y, $h, $h, 270, 180)
$path.CloseFigure()
$g.FillPath([System.Drawing.Brushes]::Black, $path)
$pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 14
$g.DrawPath($pen, $path)
$g.FillEllipse([System.Drawing.Brushes]::White, 170, 108, 40, 40)
$g.Dispose()
$png = New-Object System.IO.MemoryStream
$bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$bytes = $png.ToArray()

$ico = New-Object System.IO.MemoryStream
$writer = New-Object System.IO.BinaryWriter $ico
$writer.Write([UInt16]0); $writer.Write([UInt16]1); $writer.Write([UInt16]1)   # header: icon, 1 image
$writer.Write([byte]0); $writer.Write([byte]0); $writer.Write([byte]0); $writer.Write([byte]0) # 256x256
$writer.Write([UInt16]1); $writer.Write([UInt16]32)                              # planes, bpp
$writer.Write([UInt32]$bytes.Length); $writer.Write([UInt32]22)                   # size, offset
$writer.Write($bytes)
$writer.Flush()
[System.IO.File]::WriteAllBytes($icon, $ico.ToArray())

# ---- Shortcuts ----
$shell = New-Object -ComObject WScript.Shell
$targets = @(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Island.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'Island.lnk')
)
if ($Startup) { $targets += (Join-Path ([Environment]::GetFolderPath('Startup')) 'Island.lnk') }
foreach ($file in $targets) {
    $link = $shell.CreateShortcut($file)
    $link.TargetPath = $conhost
    $link.Arguments = '--headless powershell.exe -NoProfile -STA -File "' + $hostScript + '"'
    $link.WorkingDirectory = Split-Path $hostScript
    $link.IconLocation = "$icon,0"
    $link.Description = 'Island: Dynamic Island-style overlay'
    $link.Save()
    "Created $file"
}
