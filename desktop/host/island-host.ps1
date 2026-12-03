<#
  Island desktop host, built only from parts Microsoft signs (so Smart App Control allows it):
  Windows PowerShell + Windows Forms + the Edge WebView2 runtime.

  - Borderless, always-on-top window at the top-center of the main screen.
  - The window is cut to the island's exact shape, so clicks around it go to the apps underneath.
  - Shows the same island page as the website, from ..\..\dist (run "npm run build" in island\web after changes).
  - Music from any app (media-watch.ps1), full clipboard history, tray icon.
  - Volume mixer (audio.ps1), AI token counts (ai-watch.ps1) and the see-through Glass theme.
  - AI side bar on an edge of the screen (sidebar.ps1); drag to move it, Ctrl+Alt+A tucks it away.
  - Steps aside while a game or video fills the screen.
  - Ctrl+Alt+Space (or Ctrl+Alt+I if that is taken) opens the island; Ctrl+Alt+H hides or brings it back.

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
        @('SetWindowPos', [bool], [Type[]]@([IntPtr], [IntPtr], [int], [int], [int], [int], [uint32])),
        @('RegisterHotKey', [bool], [Type[]]@([IntPtr], [int], [uint32], [uint32])),
        @('SetWindowCompositionAttribute', [int], [Type[]]@([IntPtr], [IntPtr])),
        @('GetAsyncKeyState', [int16], [Type[]]@([int])),
        @('GetForegroundWindow', [IntPtr], [Type[]]@()),
        @('GetWindowRect', [bool], [Type[]]@([IntPtr], [IntPtr])),
        @('GetClassName', [int], [Type[]]@([IntPtr], [Text.StringBuilder], [int])),
        @('GetWindowThreadProcessId', [uint32], [Type[]]@([IntPtr], [IntPtr]))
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
$script:hasAudio = $false
try { . (Join-Path $desktopDir 'audio.ps1'); $script:hasAudio = $true }
catch { Write-Log "volume mixer unavailable: $_" }
$webviewDir = Join-Path $here 'webview2'
Add-Type -Path (Join-Path $webviewDir 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $webviewDir 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($webviewDir)

if (-not (Test-Path (Join-Path $dist 'index.html'))) {
    [System.Windows.Forms.MessageBox]::Show("The island page hasn't been built yet.`nRun 'npm run build' in the island\web folder.", 'Island') | Out-Null
    exit 1
}

# ---------- Window ----------
$WIDTH = 580   # page pixels; big enough for the expanded panel (560 x 450)
$HEIGHT = 470
$script:scale = 1.0
$script:current = @{ w = 172.0; h = 38.0; r = 19.0; top = 6.0 } # r = corner radius, top = gap above the island
$script:glass = $false
$script:watchVolume = $false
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
    $corner = $script:current.r
    $gap = $script:current.top
    $width = [Math]::Max(2, [int][Math]::Round($w * $s))
    $height = [Math]::Max(2, [int][Math]::Round($h * $s))
    $x = [int](($form.ClientSize.Width - $width) / 2)
    $y = [int]($gap * $s)
    $d = [int][Math]::Max(2, 2 * [Math]::Min($height / 2, $corner * $s))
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
            $script:current.w = $w
            $script:current.h = $h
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
            Register-Hotkeys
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

# Let the windows behind show through wherever the page is see-through. Returns $false if Windows refuses.
function Set-WindowSeeThrough($window, $view, [bool]$on) {
    if (-not $script:Native) { return $false }
    $marshal = [Runtime.InteropServices.Marshal]
    $accent = $marshal::AllocHGlobal(16)
    $data = $marshal::AllocHGlobal(3 * [IntPtr]::Size)
    try {
        $state = if ($on) { 2 } else { 0 }           # 2 = per-pixel see-through
        $marshal::WriteInt32($accent, 0, $state)
        $marshal::WriteInt32($accent, 4, 2)
        $marshal::WriteInt32($accent, 8, 0x01000000) # practically clear; the page adds the tint
        $marshal::WriteInt32($accent, 12, 0)
        $marshal::WriteIntPtr($data, 0, [IntPtr]::new(19)) # "accent policy"
        $marshal::WriteIntPtr($data, [IntPtr]::Size, $accent)
        $marshal::WriteIntPtr($data, 2 * [IntPtr]::Size, [IntPtr]::new(16))
        if ($script:Native::SetWindowCompositionAttribute($window.Handle, $data) -eq 0) { Write-Log 'see-through: Windows refused'; return $false }
        $view.DefaultBackgroundColor = if ($on) { [System.Drawing.Color]::Transparent } else { [System.Drawing.Color]::Black }
        $window.Invalidate()
        $true
    }
    finally { $marshal::FreeHGlobal($data); $marshal::FreeHGlobal($accent) }
}

# The Glass theme.
function Set-Glass([bool]$on) {
    if ($script:glass -eq $on) { return }
    if (Set-WindowSeeThrough $form $webview $on) { $script:glass = $on }
}

function Send-Volume {
    if (-not $script:hasAudio) { Send-ToPage 'volume' '{"error":"The volume mixer could not start. See host.log."}'; return }
    try { Send-ToPage 'volume' (ConvertTo-Json -InputObject (Get-AudioState) -Compress -Depth 4) }
    catch {
        Write-Log "volume: $_"
        Send-ToPage 'volume' '{"error":"Windows has no sound device Island can control right now."}'
    }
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
            if ($msg.data.r -gt 0) { $script:current.r = [double]$msg.data.r }
            if ($null -ne $msg.data.top) { $script:current.top = [double]$msg.data.top }
            Start-ShapeAnimation ([double]$msg.data.w) ([double]$msg.data.h)
        }
        'glass' { Set-Glass ([bool]$msg.data) }
        'side' { Set-SideBar ([bool]$msg.data) }
        'side-place' { Set-SidePlace ([string]$msg.data.edge) ([double]$msg.data.pos) }
        'fullscreen-hide' {
            $script:fs.wanted = [bool]$msg.data
            Update-Fullscreen
        }
        'ai-feature' {
            $script:ai.feature = [bool]$msg.data
            if (-not $script:ai.feature) {
                $script:ai.wanted = $false
                Stop-Watcher $script:ai
                $script:ai.last = $null
                # Not tracking means not keeping anything either.
                Remove-Item -Path (Join-Path $dataDir 'ai-cache.tsv*') -ErrorAction SilentlyContinue
            }
        }
        'collapsed' { $script:fs.opened = $false }
        'volume-watch' {
            $script:watchVolume = [bool]$msg.data
            if ($script:watchVolume) { Send-Volume }
        }
        'volume-cmd' {
            if ($script:hasAudio -and @('volume', 'mute') -contains $msg.data.cmd) {
                try { Set-AudioValue ([string]$msg.data.id) ([string]$msg.data.cmd) ([double]$msg.data.value) }
                catch { Write-Log "volume: $_" }
            }
        }
        'ai-live' {
            # The scanner looks for this file before asking Claude Code for the live limits.
            $off = Join-Path $dataDir 'claude-live.off'
            if (-not [bool]$msg.data) { [IO.File]::WriteAllText($off, '') }
            elseif (Test-Path -LiteralPath $off) { Remove-Item -LiteralPath $off -Force }
        }
        'ai-refresh' {
            if ($script:ai.process -and -not $script:ai.process.HasExited) {
                try { $script:ai.process.StandardInput.WriteLine('refresh'); $script:ai.process.StandardInput.Flush() } catch { }
            }
        }
        'ai-watch' {
            $script:ai.wanted = [bool]$msg.data
            if (-not $script:ai.wanted) { Stop-Watcher $script:ai; $script:ai.last = $null }
            elseif ($script:ai.last) { Send-ToPage 'ai' $script:ai.last; Send-ToSide 'ai' $script:ai.last } # the page was reloaded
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
$script:holdBlur = $false
$form.add_Deactivate({ if (-not $script:holdBlur) { Send-ToPage 'blur' 'null' } })

. (Join-Path $here 'sidebar.ps1')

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

# ---------- AI token counts (only while the page asks for them) ----------
$script:ai = @{ feature = $true; wanted = $false; process = $null; read = $null; last = $null; retryAt = [DateTime]::MinValue }

function Start-Watcher($watcher, [string]$file, [string]$extra = '') {
    try {
        $info = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
        $info.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" {1}' -f (Join-Path $desktopDir $file), $extra
        $info.UseShellExecute = $false
        $info.RedirectStandardInput = $true
        $info.RedirectStandardOutput = $true
        $info.CreateNoWindow = $true
        $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $watcher.process = [System.Diagnostics.Process]::Start($info)
        $watcher.read = $watcher.process.StandardOutput.ReadLineAsync()
    }
    catch { Write-Log "$file start: $_"; $watcher.process = $null; $watcher.retryAt = [DateTime]::Now.AddSeconds(30) }
}

function Stop-Watcher($watcher) {
    try { if ($watcher.process -and -not $watcher.process.HasExited) { $watcher.process.Kill() } } catch { }
    $watcher.process = $null
    $watcher.read = $null
}

# ---------- Out of the way during full screen ----------
$script:fs = @{ wanted = $false; active = $false; seen = 0; opened = $false; hidden = @{} }

# True when the window in front covers the whole main screen the way games and videos do.
# $null when the window in front is Island's own, which says nothing either way.
function Test-Fullscreen {
    $front = $script:Native::GetForegroundWindow()
    if ($front -eq [IntPtr]::Zero) { return $false }
    $marshal = [Runtime.InteropServices.Marshal]
    $memory = $marshal::AllocHGlobal(16)
    try {
        $null = $script:Native::GetWindowThreadProcessId($front, $memory)
        if ($marshal::ReadInt32($memory) -eq $PID) { return $null }
        $name = New-Object System.Text.StringBuilder 128
        $null = $script:Native::GetClassName($front, $name, 128)
        # The desktop itself and the shell's own full-screen layers.
        if (@('Progman', 'WorkerW', 'Shell_TrayWnd', 'XamlExplorerHostIslandWindow', 'Windows.UI.Core.CoreWindow') -contains "$name") { return $false }
        $style = $script:Native::GetWindowLong($front, -16)
        # A maximised ordinary window (title bar and all) is not full screen, even with the taskbar hidden.
        if (($style -band 0x01000000) -and (($style -band 0x00C00000) -eq 0x00C00000)) { return $false }
        if (-not $script:Native::GetWindowRect($front, $memory)) { return $false }
        $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $marshal::ReadInt32($memory, 0) -le $bounds.Left -and $marshal::ReadInt32($memory, 4) -le $bounds.Top -and
        $marshal::ReadInt32($memory, 8) -ge $bounds.Right -and $marshal::ReadInt32($memory, 12) -ge $bounds.Bottom
    }
    finally { $marshal::FreeHGlobal($memory) }
}

# Hides or shows without handing the keyboard to Island, and only brings back what it hid itself.
function Set-Stepped($window, [string]$name, [bool]$away) {
    if (-not $window) { return }
    if ($away -and $window.Visible -and -not $script:fs.hidden[$name]) {
        $null = $script:Native::SetWindowPos($window.Handle, [IntPtr]::Zero, 0, 0, 0, 0, 0x97) # hide
        $script:fs.hidden[$name] = $true
    }
    elseif (-not $away -and $script:fs.hidden[$name]) {
        if ($window.Visible) { $null = $script:Native::SetWindowPos($window.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53) } # show
        $script:fs.hidden[$name] = $false
    }
}

function Update-Fullscreen {
    if (-not $script:Native) { return }
    $now = if ($script:fs.wanted) { Test-Fullscreen } else { $false }
    if ($null -ne $now) {
        # Two looks in a row, so a window passing through doesn't make the island blink.
        if ($now -eq $script:fs.active) { $script:fs.seen = 0 }
        elseif (++$script:fs.seen -ge 2 -or -not $script:fs.wanted) {
            $script:fs.active = [bool]$now
            $script:fs.seen = 0
            $script:fs.opened = $false
            Send-ToPage 'fullscreen' $(if ($now) { 'true' } else { 'false' })
        }
    }
    Set-Stepped $form 'island' ($script:fs.active -and -not $script:fs.opened)
    Set-Stepped $script:side.form 'side' $script:fs.active
}

# ---------- Keyboard shortcuts that work in any app ----------
# Windows Forms wants a class that watches its messages. PowerShell's own classes can't express that
# method, so it is built in memory, instruction by instruction (nothing compiled to disk).
function New-HotkeyFilter {
    $assembly = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
        (New-Object Reflection.AssemblyName 'IslandKeys'), [Reflection.Emit.AssemblyBuilderAccess]::Run)
    $type = $assembly.DefineDynamicModule('IslandKeys').DefineType('IslandKeys.Filter', 'Public, Class')
    $type.AddInterfaceImplementation([System.Windows.Forms.IMessageFilter])
    $queue = $type.DefineField('Pressed', [System.Collections.Queue], 'Public')
    $message = [System.Windows.Forms.Message]
    $method = $type.DefineMethod('PreFilterMessage', [Reflection.MethodAttributes]'Public, Virtual',
        [bool], [Type[]]@($message.MakeByRefType()))
    $op = [Reflection.Emit.OpCodes]
    $il = $method.GetILGenerator()
    $id = $il.DeclareLocal([IntPtr])
    $other = $il.DefineLabel()
    # if (message.Msg != WM_HOTKEY) return false
    $il.Emit($op::Ldarg_1)
    $il.Emit($op::Call, $message.GetProperty('Msg').GetGetMethod())
    $il.Emit($op::Ldc_I4, 0x0312)
    $il.Emit($op::Bne_Un, $other)
    # Pressed.Enqueue(message.WParam.ToInt32()); return true
    $il.Emit($op::Ldarg_1)
    $il.Emit($op::Call, $message.GetProperty('WParam').GetGetMethod())
    $il.Emit($op::Stloc, $id)
    $il.Emit($op::Ldarg_0)
    $il.Emit($op::Ldfld, $queue)
    $il.Emit($op::Ldloca_S, $id)
    $il.Emit($op::Call, [IntPtr].GetMethod('ToInt32', [Type[]]@()))
    $il.Emit($op::Box, [int])
    $il.Emit($op::Callvirt, [System.Collections.Queue].GetMethod('Enqueue'))
    $il.Emit($op::Ldc_I4_1)
    $il.Emit($op::Ret)
    $il.MarkLabel($other)
    $il.Emit($op::Ldc_I4_0)
    $il.Emit($op::Ret)
    $filter = [Activator]::CreateInstance($type.CreateType())
    $filter.Pressed = New-Object System.Collections.Queue
    $filter
}

$script:hotkeys = $null
try {
    $script:hotkeys = New-HotkeyFilter
    [System.Windows.Forms.Application]::AddMessageFilter($script:hotkeys)
}
catch { Write-Log "shortcuts unavailable: $_" }

function Register-Hotkeys {
    if (-not $script:Native -or -not $script:hotkeys) { return }
    # 0x4003 = Ctrl + Alt, without auto-repeat
    if (-not $script:Native::RegisterHotKey($form.Handle, 1, 0x4003, 0x20)) {
        Write-Log 'Ctrl+Alt+Space is taken by another app; using Ctrl+Alt+I to open the island'
        if (-not $script:Native::RegisterHotKey($form.Handle, 1, 0x4003, 0x49)) { Write-Log 'Ctrl+Alt+I is taken too' }
    }
    if (-not $script:Native::RegisterHotKey($form.Handle, 2, 0x4003, 0x48)) { Write-Log 'Ctrl+Alt+H is taken by another app' }
    if (-not $script:Native::RegisterHotKey($form.Handle, 3, 0x4003, 0x41)) { Write-Log 'Ctrl+Alt+A is taken by another app' }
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

            # AI tokens
            if ($script:ai.process) {
                while ($script:ai.read -and $script:ai.read.IsCompleted) {
                    $line = $script:ai.read.Result
                    if ($null -eq $line) {
                        Stop-Watcher $script:ai
                        $script:ai.retryAt = [DateTime]::Now.AddSeconds(30)
                        break
                    }
                    if ($line.StartsWith('{')) { $script:ai.last = $line; Send-ToPage 'ai' $line; Send-ToSide 'ai' $line }
                    $script:ai.read = $script:ai.process.StandardOutput.ReadLineAsync()
                }
            }
            elseif ($script:ai.wanted -and [DateTime]::Now -ge $script:ai.retryAt) { Start-Watcher $script:ai 'ai-watch.ps1' ('-DataDir "{0}"' -f $dataDir) }

            # Keyboard shortcuts
            while ($script:hotkeys -and $script:hotkeys.Pressed.Count) {
                switch ($script:hotkeys.Pressed.Dequeue()) {
                    1 { Open-Island }
                    2 {
                        if ($script:fs.hidden['island']) { Show-OverFullscreen }
                        elseif (-not $form.Visible) { $form.Show() }
                        else { Send-ToPage 'hide' 'null' }
                    }
                    3 { Send-ToPage 'side' '"toggle-hidden"' }
                }
            }

            # Volume, while the mixer is on screen
            if ($script:watchVolume -and $script:tick % 5 -eq 2 -and $form.Visible) { Send-Volume }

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

            if ($script:tick % 2 -eq 1) { Update-Fullscreen }
            if ($script:tick % 10 -eq 5) { Update-SideBar }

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

# Asked for while something fills the screen: show the island on top until you're done with it.
function Show-OverFullscreen {
    if (-not $script:fs.active) { return }
    $script:fs.opened = $true
    Set-Stepped $form 'island' $false
}

function Open-Island {
    Show-OverFullscreen
    if (-not $form.Visible) { $form.Show() }
    $form.Activate()
    Send-ToPage 'toggle' 'null'
}

function Stop-Island {
    try { $tray.Visible = $false; $tray.Dispose() } catch { }
    try { if ($script:media -and -not $script:media.HasExited) { $script:media.Kill() } } catch { }
    Stop-Watcher $script:ai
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
$sideItem = New-Object System.Windows.Forms.ToolStripMenuItem 'AI side bar'
$sideItem.add_Click({ Send-ToPage 'side' '"toggle"' })
$null = $menu.Items.Add($sideItem)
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
        $sideItem.Checked = $script:side.on
        $sideItem.Visible = $script:ai.feature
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
    Stop-Watcher $script:ai
    $script:mutex.ReleaseMutex()
}
