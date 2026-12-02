# The AI side bar: a second small window on the left or right edge of the screen, showing the same page with ?view=side.
# You can drag it up and down, or across to the other edge.
# Dot-sourced by island-host.ps1, whose window, helpers and message handling it shares.
#
# The window is always see-through, so the page can draw the curved shape with smooth edges.
# The window's cut-out follows the same outline, so clicks everywhere else reach the apps underneath.

$script:side = @{
    on = $false; form = $null; view = $null; pending = $null; timer = $null
    shape = @{ w = 52.0; h = 124.0; hidden = $false } # page pixels
    edge = 'right'; pos = 0.5 # 0 at the top of the screen, 1 at the bottom
    drag = $null
}
$SIDE_FLARE = 16.0   # where the bar curves into the screen edge
$SIDE_CORNER = 18.0

function Send-ToSide([string]$type, [string]$dataJson) {
    try {
        if ($script:side.view -and $script:side.view.CoreWebView2) {
            $script:side.view.CoreWebView2.PostWebMessageAsJson("{`"type`":`"$type`",`"data`":$dataJson}")
        }
    }
    catch { Write-Log "side send: $_" }
}

function New-SidePath {
    $s = $script:scale
    $shape = $script:side.shape
    $w = [single]($shape.w * $s)
    $h = [single]($shape.h * $s)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.FillMode = 'Winding'
    if ($shape.hidden) {
        # A slim tab, halfway down the bar.
        $left = [single]($w - 8 * $s)
        $top = [single]($h / 2 - 30 * $s)
        $d = [single](8 * $s)
        $path.AddArc($left, $top, $d, $d, 180, 90)
        $path.AddLine($w, $top, $w, [single]($top + 60 * $s))
        $path.AddArc($left, [single]($top + 60 * $s - $d), $d, $d, 90, 90)
        $path.CloseFigure()
    }
    else {
        $f = [single]($SIDE_FLARE * $s)
        $r = [single]($SIDE_CORNER * $s)
        $path.AddArc([single]($w - 2 * $f), [single](-$f), [single](2 * $f), [single](2 * $f), 0, 90)
        $path.AddArc(0, $f, [single](2 * $r), [single](2 * $r), 270, -90)
        $path.AddArc(0, [single]($h - $f - 2 * $r), [single](2 * $r), [single](2 * $r), 180, -90)
        $path.AddArc([single]($w - 2 * $f), [single]($h - $f), [single](2 * $f), [single](2 * $f), 270, 90)
        $path.CloseFigure()
    }
    if ($script:side.edge -eq 'left') {
        $mirror = New-Object System.Drawing.Drawing2D.Matrix(-1, 0, 0, 1, $w, 0)
        $path.Transform($mirror)
        $mirror.Dispose()
    }
    $path
}

function Get-SideLocation([int]$w, [int]$h) {
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $x = if ($script:side.edge -eq 'left') { $bounds.X } else { $bounds.Right - $w }
    $y = $bounds.Y + [int](($bounds.Height - $h) * $script:side.pos)
    New-Object System.Drawing.Point($x, $y)
}

function Update-SidePlacement {
    $window = $script:side.form
    if (-not $window) { return }
    $s = $script:scale
    $shape = $script:side.shape
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = [int][Math]::Round($shape.w * $s)
    $h = [int][Math]::Round($shape.h * $s)
    $window.Bounds = New-Object System.Drawing.Rectangle((Get-SideLocation $w $h), (New-Object System.Drawing.Size($w, $h)))
    $path = New-SidePath
    $region = New-Object System.Drawing.Region($path)
    # A hair wider than the drawing, so the cut-out never shaves its smooth edge.
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::Black), 3
    $path.Widen($pen)
    $region.Union($path)
    $old = $window.Region
    $window.Region = $region
    $path.Dispose()
    $pen.Dispose()
    if ($old) { $old.Dispose() }
    $script:side.placedFor = "$bounds|$s"
}

function Set-SidePlace([string]$edge, [double]$pos) {
    if ($script:side.drag -and $script:side.drag.Enabled) { return } # the mouse decides right now
    $script:side.edge = if ($edge -eq 'left') { 'left' } else { 'right' }
    $script:side.pos = [Math]::Min(1.0, [Math]::Max(0.0, $pos))
    Send-ToSide 'sidedock' "`"$($script:side.edge)`""
    Update-SidePlacement
}

# The window follows the mouse until the button is let go, hopping to whichever edge is nearer.
function Start-SideDrag {
    if (-not $script:Native -or -not $script:side.form) { return }
    if (-not $script:side.drag) {
        $script:side.drag = New-Object System.Windows.Forms.Timer
        $script:side.drag.Interval = 15
        $script:side.drag.add_Tick({
                try { Step-SideDrag }
                catch { Write-Log "side drag: $_"; $script:side.drag.Stop() }
            })
    }
    $script:side.grab = [System.Windows.Forms.Cursor]::Position.Y - $script:side.form.Top
    $script:side.drag.Start()
}

function Step-SideDrag {
    # Either mouse button, so swapped buttons work too.
    $down = ($script:Native::GetAsyncKeyState(1) -band 0x8000) -or ($script:Native::GetAsyncKeyState(2) -band 0x8000)
    if (-not $down) {
        $script:side.drag.Stop()
        $where = @{ edge = $script:side.edge; pos = [Math]::Round($script:side.pos, 4) }
        Send-ToPage 'sidemove' (ConvertTo-Json -InputObject $where -Compress)
        return
    }
    $mouse = [System.Windows.Forms.Cursor]::Position
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $window = $script:side.form
    $edge = if ($mouse.X -lt $bounds.X + $bounds.Width / 2) { 'left' } else { 'right' }
    $travel = [Math]::Max(1, $bounds.Height - $window.Height)
    $script:side.pos = [Math]::Min(1.0, [Math]::Max(0.0, ($mouse.Y - $script:side.grab - $bounds.Y) / $travel))
    if ($edge -ne $script:side.edge) {
        $script:side.edge = $edge
        Send-ToSide 'sidedock' "`"$edge`""
        Update-SidePlacement
    }
    else { $window.Location = Get-SideLocation $window.Width $window.Height }
}

function New-SideBar {
    $window = New-Object System.Windows.Forms.Form
    $window.Text = 'Island AI'
    $window.FormBorderStyle = 'None'
    $window.ShowInTaskbar = $false
    $window.TopMost = $true
    $window.StartPosition = 'Manual'
    $window.BackColor = [System.Drawing.Color]::Black
    $view = New-Object Microsoft.Web.WebView2.WinForms.WebView2
    $view.Dock = 'Fill'
    $view.DefaultBackgroundColor = [System.Drawing.Color]::Black
    $properties = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
    $properties.UserDataFolder = Join-Path $dataDir 'WebView2' # shared, so both windows see the same settings
    $view.CreationProperties = $properties
    $window.Controls.Add($view)
    $script:side.form = $window
    $script:side.view = $view

    $window.add_HandleCreated({
            try {
                if ($script:Native) {
                    $handle = $script:side.form.Handle
                    $ex = $script:Native::GetWindowLong($handle, -20)
                    $null = $script:Native::SetWindowLong($handle, -20, ($ex -bor 0x80))
                    $null = Set-WindowSeeThrough $script:side.form $script:side.view $true
                }
                Update-SidePlacement
            }
            catch { Write-Log "side handle: $_" }
        })
    $window.add_Shown({ $null = $script:side.view.EnsureCoreWebView2Async($null) })

    $view.add_CoreWebView2InitializationCompleted({
            param($sender, $e)
            try {
                if (-not $e.IsSuccess) { Write-Log "side bar failed to start: $($e.InitializationException)"; return }
                $core = $script:side.view.CoreWebView2
                $core.Settings.IsZoomControlEnabled = $false
                $core.Settings.IsStatusBarEnabled = $false
                $core.Settings.AreDefaultContextMenusEnabled = $false
                $core.SetVirtualHostNameToFolderMapping('island.local', $dist,
                    [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)
                $core.add_WebMessageReceived({
                        param($s, $args2)
                        try { Receive-FromSide $args2.WebMessageAsJson } catch { Write-Log "side message: $_" }
                    })
                $script:side.pending = $core.AddScriptToExecuteOnDocumentCreatedAsync($bridgeJs)
                $script:side.timer.Start()
            }
            catch { Write-Log "side init: $_" }
        })

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 30
    $timer.add_Tick({
            if ($script:side.pending -and $script:side.pending.IsCompleted) {
                $script:side.timer.Stop()
                $script:side.view.CoreWebView2.Navigate('https://island.local/index.html?view=side')
            }
        })
    $script:side.timer = $timer
}

function Set-SideBar([bool]$on) {
    if ($on -eq $script:side.on) { return }
    $script:side.on = $on
    if (-not $on) {
        if ($script:side.form) { $script:side.form.Hide() }
        return
    }
    if (-not $script:side.form) { New-SideBar }
    # Showing a window gives it the keyboard; hand it straight back without closing the island.
    $wasActive = [System.Windows.Forms.Form]::ActiveForm -eq $form
    $script:holdBlur = $true
    try {
        $script:side.form.Show()
        Update-SidePlacement
        if ($wasActive) { $form.Activate() }
    }
    finally { $script:holdBlur = $false }
}

function Receive-FromSide([string]$json) {
    $msg = $json | ConvertFrom-Json
    switch ($msg.type) {
        'side-ready' {
            Send-ToSide 'sidedock' "`"$($script:side.edge)`""
            if ($script:ai.last) { Send-ToSide 'ai' $script:ai.last }
        }
        'side-drag' { Start-SideDrag }
        'side-shape' {
            $w = [double]$msg.data.w
            $h = [double]$msg.data.h
            if ($w -lt 40 -or $w -gt 200 -or $h -lt 80 -or $h -gt 800) { return }
            $script:side.shape = @{ w = $w; h = $h; hidden = [bool]$msg.data.hidden }
            Update-SidePlacement
        }
        'side-action' {
            $action = [string]$msg.data
            if ($action -notmatch '^(open(:(claude|codex|gemini|antigravity))?|settings|hide|show)$') { return }
            if ($action -match '^(open|settings)') {
                if (-not $form.Visible) { $form.Show() }
                $form.Activate()
            }
            Send-ToPage 'side' "`"$action`""
        }
    }
}

# Called from the host's background timer every 2 s.
function Update-SideBar {
    if (-not $script:side.on -or -not $script:side.form -or -not $script:side.form.Visible) { return }
    if ($script:Native) { $null = $script:Native::SetWindowPos($script:side.form.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x13) }
    if ("$([System.Windows.Forms.Screen]::PrimaryScreen.Bounds)|$($script:scale)" -ne $script:side.placedFor) { Update-SidePlacement }
}
