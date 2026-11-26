<#
  Island desktop host, built only from parts Microsoft signs (so Smart App Control allows it):
  Windows PowerShell + Windows Forms + the Edge WebView2 runtime.

  - Borderless, always-on-top window at the top-center of the main screen.
  - The window is cut to the island's exact shape, so clicks around it go to the apps underneath.
  - Shows the same island page as the website, from ..\..\dist (run "npm run build" in island\web after changes).
  - Music from any app (media-watch.ps1), full clipboard history, tray icon.

  Start it with the Island shortcut, or:
    conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "<this file>"
#>
$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$desktopDir = Split-Path $here -Parent
# Installed copy (from the download): page is in ..\app. Developer copy: page is the build in ..\..\dist.
$dist = Join-Path $desktopDir 'app'
if (-not (Test-Path (Join-Path $dist 'index.html'))) { $dist = Join-Path (Split-Path $desktopDir -Parent) 'dist' }
$dataDir = Join-Path $env:LOCALAPPDATA 'Island'
$null = New-Item -ItemType Directory -Force $dataDir
$logFile = Join-Path $dataDir 'host.log'

function Write-Log([string]$message) {
    try { Add-Content -Path $logFile -Value "[$(Get-Date -Format s)] $message" } catch { }
}

# ---------- One copy only ----------
$isFirst = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Local\IslandDesktopHost', [ref]$isFirst)
if (-not $isFirst) { exit 0 }

# ---------- A few Windows calls, defined in memory (nothing compiled to disk) ----------
$script:Native = $null
try {
    $assembly = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
        (New-Object Reflection.AssemblyName 'IslandNative'), [Reflection.Emit.AssemblyBuilderAccess]::Run)
    $module = $assembly.DefineDynamicModule('IslandNative')
    $builder = $module.DefineType('IslandNative.Win32', 'Public, Class, Sealed, Abstract')
    $signatures = @(
        @('SetProcessDpiAwarenessContext', [bool], [Type[]]@([IntPtr])),
        @('GetWindowLong', [int], [Type[]]@([IntPtr], [int])),
        @('SetWindowLong', [int], [Type[]]@([IntPtr], [int], [int])),
        @('SetWindowPos', [bool], [Type[]]@([IntPtr], [IntPtr], [int], [int], [int], [int], [uint32]))
    )
    foreach ($sig in $signatures) {
        $method = $builder.DefinePInvokeMethod($sig[0], 'user32.dll',
            [Reflection.MethodAttributes]'Public, Static, PinvokeImpl', [Reflection.CallingConventions]::Standard,
            $sig[1], $sig[2], [Runtime.InteropServices.CallingConvention]::Winapi, [Runtime.InteropServices.CharSet]::Auto)
        $method.SetImplementationFlags([Reflection.MethodImplAttributes]::PreserveSig)
    }
    $script:Native = $builder.CreateType()
    # Sharp text on scaled displays (125%, 150%...).
    $null = $script:Native::SetProcessDpiAwarenessContext([IntPtr]::new(-4))
}
catch { Write-Log "Windows helpers unavailable: $_" }

# ---------- Libraries ----------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$webviewDir = Join-Path $here 'webview2'
Add-Type -Path (Join-Path $webviewDir 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $webviewDir 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($webviewDir)

if (-not (Test-Path (Join-Path $dist 'index.html'))) {
    [System.Windows.Forms.MessageBox]::Show("The island page hasn't been built yet.`nRun 'npm run build' in the island\web folder.", 'Island') | Out-Null
    exit 1
}

# ---------- Window ----------
$WIDTH = 540   # page pixels; big enough for the expanded panel (520 x 380)
$HEIGHT = 400
$TOP = 6       # gap above the island
$script:scale = 1.0
$script:current = @{ w = 172.0; h = 38.0 }
$script:anim = $null

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Island'
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.StartPosition = 'Manual'
$form.BackColor = [System.Drawing.Color]::Black

function Set-IslandShape([double]$w, [double]$h) {
    $s = $script:scale
    $width = [Math]::Max(2, [int][Math]::Round($w * $s))
    $height = [Math]::Max(2, [int][Math]::Round($h * $s))
    $x = [int](($form.ClientSize.Width - $width) / 2)
    $y = [int]($TOP * $s)
    $d = [int][Math]::Max(2, 2 * [Math]::Min($height / 2, 28 * $s))
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $width - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $width - $d, $y + $height - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $height - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    $old = $form.Region
    $form.Region = New-Object System.Drawing.Region($path)
    $path.Dispose()
    if ($old) { $old.Dispose() }
}

function Update-Placement {
    if (-not $script:scaleFromPage) { $script:scale = $form.DeviceDpi / 96.0 }
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = [int]($WIDTH * $script:scale)
    $h = [int]($HEIGHT * $script:scale)
    $form.Bounds = New-Object System.Drawing.Rectangle(($bounds.X + [int](($bounds.Width - $w) / 2)), $bounds.Y, $w, $h)
    $script:placedFor = "$($bounds)|$($form.DeviceDpi)"
    Set-IslandShape $script:current.w $script:current.h
}

# Grow/shrink the window's shape in step with the page's own animation (300 ms, ease-out).
function Start-ShapeAnimation([double]$w, [double]$h) {
    if ($w -le 0 -or $h -le 0) { return }
    $script:anim = @{ fromW = $script:current.w; fromH = $script:current.h; toW = $w; toH = $h; start = [DateTime]::Now }
    $animTimer.Start()
}

$animTimer = New-Object System.Windows.Forms.Timer
$animTimer.Interval = 15
$animTimer.add_Tick({
        try {
            $a = $script:anim
            if (-not $a) { $animTimer.Stop(); return }
            $t = [Math]::Min(1.0, ([DateTime]::Now - $a.start).TotalMilliseconds / 300.0)
            $e = 1 - [Math]::Pow(1 - $t, 3)
            # Never smaller than either end while moving, so nothing gets clipped mid-animation.
            $w = $a.fromW + ($a.toW - $a.fromW) * $e
            $h = $a.fromH + ($a.toH - $a.fromH) * $e
            $script:current = @{ w = $w; h = $h }
            Set-IslandShape ([Math]::Max($w, [Math]::Min($a.fromW, $a.toW))) ([Math]::Max($h, [Math]::Min($a.fromH, $a.toH)))
            if ($t -ge 1) { $script:anim = $null; $animTimer.Stop(); Set-IslandShape $a.toW $a.toH }
        }
        catch { Write-Log "anim: $_"; $animTimer.Stop() }
    })

$form.add_HandleCreated({
        try {
            if ($script:Native) {
                # Tool window: never in Alt+Tab.
                $ex = $script:Native::GetWindowLong($form.Handle, -20)
                $null = $script:Native::SetWindowLong($form.Handle, -20, ($ex -bor 0x80))
            }
            Update-Placement
        }
        catch { Write-Log "handle: $_" }
    })
$form.add_DpiChanged({ try { Update-Placement } catch { Write-Log "dpi: $_" } })

# ---------- Web view ----------
$bridgeJs = Get-Content -Raw -Path (Join-Path $here 'bridge.js')
$webview = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$webview.Dock = 'Fill'
# Black, not transparent: WebView2 can't see through to the window behind it, so "transparent" edges came out white.
# The window's cut-out already gives the pill its shape.
$webview.DefaultBackgroundColor = [System.Drawing.Color]::Black
$creation = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
$creation.UserDataFolder = Join-Path $dataDir 'WebView2'
$webview.CreationProperties = $creation
$form.Controls.Add($webview)

function Send-ToPage([string]$type, [string]$dataJson) {
    try {
        if ($webview.CoreWebView2) { $webview.CoreWebView2.PostWebMessageAsJson("{`"type`":`"$type`",`"data`":$dataJson}") }
    }
    catch { Write-Log "send: $_" }
}

$allowedCommands = @('toggle', 'next', 'prev', 'seek')
function Receive-FromPage([string]$json) {
    $msg = $json | ConvertFrom-Json
    switch ($msg.type) {
        'size' {
            # Use the page's own pixel scale so the cut-out lines up exactly with what it draws.
            $dpr = [double]$msg.data.dpr
            if ($dpr -gt 0 -and [Math]::Abs($dpr - $script:scale) -gt 0.01) {
                Write-Log ("scale {0} -> {1} (DeviceDpi {2}, client {3}, page width {4})" -f $script:scale, $dpr, $form.DeviceDpi, $form.ClientSize.Width, $msg.data.vw)
                $script:scale = $dpr
                $script:scaleFromPage = $true
                Update-Placement
            }
            Start-ShapeAnimation ([double]$msg.data.w) ([double]$msg.data.h)
        }
        'media-cmd' {
            if ($allowedCommands -contains $msg.data.cmd -and $script:media -and -not $script:media.HasExited) {
                $line = @{ id = [string]$msg.data.id; cmd = [string]$msg.data.cmd; value = [double]$msg.data.value } | ConvertTo-Json -Compress
                $script:media.StandardInput.WriteLine($line)
            }
        }
    }
}

$script:pendingScript = $null
$webview.add_CoreWebView2InitializationCompleted({
        param($sender, $e)
        try {
            if (-not $e.IsSuccess) { Write-Log "WebView2 failed to start: $($e.InitializationException)"; return }
            $core = $webview.CoreWebView2
            $core.Settings.IsZoomControlEnabled = $false
            $core.Settings.IsStatusBarEnabled = $false
            $core.Settings.AreDefaultContextMenusEnabled = $true
            $core.SetVirtualHostNameToFolderMapping('island.local', $dist,
                [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)
            $core.add_WebMessageReceived({
                    param($s, $args2)
                    try { Receive-FromPage $args2.WebMessageAsJson } catch { Write-Log "message: $_" }
                })
            # Links open in your normal browser, never inside the island.
            $core.add_NewWindowRequested({
                    param($s, $args3)
                    $args3.Handled = $true
                    if ($args3.Uri -match '^https?://') { Start-Process $args3.Uri }
                })
            $script:pendingScript = $core.AddScriptToExecuteOnDocumentCreatedAsync($bridgeJs)
            $startTimer.Start()
        }
        catch { Write-Log "init: $_" }
    })

# Navigate once the bridge script is registered.
$startTimer = New-Object System.Windows.Forms.Timer
$startTimer.Interval = 30
$startTimer.add_Tick({
        if ($script:pendingScript -and $script:pendingScript.IsCompleted) {
            $startTimer.Stop()
            $webview.CoreWebView2.Navigate('https://island.local/index.html')
        }
    })

$form.add_Shown({ $null = $webview.EnsureCoreWebView2Async($null) })
$form.add_Deactivate({ Send-ToPage 'blur' 'null' })

# ---------- Music from any app (Spotify, Chrome/YouTube, Edge, Media Player...) ----------
$script:media = $null
$script:mediaRead = $null
$script:mediaRestartAt = [DateTime]::MinValue

function Start-Media {
    try {
        $info = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
        # Bypass applies to this one process only, so it also works on PCs where scripts are off by default.
        $info.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $desktopDir 'media-watch.ps1')
        $info.UseShellExecute = $false
        $info.RedirectStandardInput = $true
        $info.RedirectStandardOutput = $true
        $info.CreateNoWindow = $true
        $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $script:media = [System.Diagnostics.Process]::Start($info)
        $script:media.StandardInput.AutoFlush = $true
        $script:mediaRead = $script:media.StandardOutput.ReadLineAsync()
    }
    catch { Write-Log "media start: $_"; $script:media = $null; $script:mediaRestartAt = [DateTime]::Now.AddSeconds(30) }
}

# ---------- Background work: music lines, clipboard, staying on top ----------
$script:lastClip = try { [System.Windows.Forms.Clipboard]::GetText() } catch { '' }
$script:tick = 0

$workTimer = New-Object System.Windows.Forms.Timer
$workTimer.Interval = 200
$workTimer.add_Tick({
        $script:tick++
        try {
            # Music
            if ($script:media) {
                while ($script:mediaRead -and $script:mediaRead.IsCompleted) {
                    $line = $script:mediaRead.Result
                    if ($null -eq $line) {
                        $script:media = $null
                        $script:mediaRestartAt = [DateTime]::Now.AddSeconds(5)
                        break
                    }
                    if ($line.StartsWith('[')) { Send-ToPage 'media' $line }
                    $script:mediaRead = $script:media.StandardOutput.ReadLineAsync()
                }
            }
            elseif ([DateTime]::Now -ge $script:mediaRestartAt) { Start-Media }

            # Clipboard, once a second (skips what password managers mark as secret)
            if ($script:tick % 5 -eq 0) {
                $data = [System.Windows.Forms.Clipboard]::GetDataObject()
                if ($data -and $data.GetDataPresent([System.Windows.Forms.DataFormats]::UnicodeText)) {
                    $formats = $data.GetFormats() -join '|'
                    if ($formats -notmatch 'ExcludeClipboardContentFromMonitorProcessing|Clipboard Viewer Ignore') {
                        $text = [string]$data.GetData([System.Windows.Forms.DataFormats]::UnicodeText)
                        if ($text -and $text -ne $script:lastClip) {
                            $script:lastClip = $text
                            Send-ToPage 'clip' (ConvertTo-Json -InputObject $text -Compress)
                        }
                    }
                }
            }

            # Every 2 s: stay above other always-on-top windows; follow screen/scale changes.
            if ($script:tick % 10 -eq 0 -and $form.Visible) {
                if ($script:Native) { $null = $script:Native::SetWindowPos($form.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x13) }
                $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
                if ("$($bounds)|$($form.DeviceDpi)" -ne $script:placedFor) { Update-Placement }
            }
        }
        catch { Write-Log "work: $_" }
    })

# ---------- Tray ----------
$startupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Island.lnk'

function Set-IslandShortcut([string]$file) {
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($file)
    $link.TargetPath = Join-Path $env:WINDIR 'System32\conhost.exe'
    $link.Arguments = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "' + $PSCommandPath + '"'
    $link.WorkingDirectory = $here
    $ico = Join-Path $desktopDir 'island.ico'
    if (Test-Path $ico) { $link.IconLocation = "$ico,0" }
    $link.Description = 'Island'
    $link.Save()
}

function New-TrayIcon {
    $size = 32
    $bmp = New-Object System.Drawing.Bitmap $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(2, 9, 14, 14, 90, 180)
    $path.AddArc(16, 9, 14, 14, 270, 180)
    $path.CloseFigure()
    $g.FillPath([System.Drawing.Brushes]::Black, $path)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 2
    $g.DrawPath($pen, $path)
    $g.FillEllipse([System.Drawing.Brushes]::White, 20, 13, 6, 6)
    $g.Dispose()
    [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

function Open-Island {
    if (-not $form.Visible) { $form.Show() }
    $form.Activate()
    Send-ToPage 'toggle' 'null'
}

function Stop-Island {
    try { $tray.Visible = $false; $tray.Dispose() } catch { }
    try { if ($script:media -and -not $script:media.HasExited) { $script:media.Kill() } } catch { }
    [System.Windows.Forms.Application]::Exit()
}

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = New-TrayIcon
$tray.Text = 'Island'
$menu = New-Object System.Windows.Forms.ContextMenuStrip

$null = $menu.Items.Add('Open island', $null, { Open-Island })
$hideItem = New-Object System.Windows.Forms.ToolStripMenuItem 'Hide island'
$hideItem.CheckOnClick = $true
$hideItem.add_Click({ if ($hideItem.Checked) { $form.Hide() } else { $form.Show() } })
$null = $menu.Items.Add($hideItem)
$null = $menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$startupItem = New-Object System.Windows.Forms.ToolStripMenuItem 'Start with Windows'
$startupItem.CheckOnClick = $true
$startupItem.add_Click({
        try {
            if ($startupItem.Checked) { Set-IslandShortcut $startupLink }
            elseif (Test-Path $startupLink) { Remove-Item $startupLink }
        }
        catch { Write-Log "startup: $_" }
    })
$null = $menu.Items.Add($startupItem)
$null = $menu.Items.Add('Add desktop shortcut', $null, {
        try { Set-IslandShortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Island.lnk') } catch { Write-Log "shortcut: $_" }
    })
$null = $menu.Items.Add('Reload island', $null, { try { $webview.Reload() } catch { } })
$null = $menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$null = $menu.Items.Add('Quit Island', $null, { Stop-Island })
$menu.add_Opening({
        $startupItem.Checked = Test-Path $startupLink
        $hideItem.Checked = -not $form.Visible
    })
$tray.ContextMenuStrip = $menu
$tray.add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { Open-Island } })
$tray.Visible = $true

# ---------- Go ----------
Write-Log 'Island host starting'
Start-Media
$workTimer.Start()
try {
    [System.Windows.Forms.Application]::Run($form)
}
catch { Write-Log "fatal: $_" }
finally {
    try { $tray.Dispose() } catch { }
    try { if ($script:media -and -not $script:media.HasExited) { $script:media.Kill() } } catch { }
    $script:mutex.ReleaseMutex()
}
