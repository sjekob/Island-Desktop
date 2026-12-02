# The AI side bar: a second small window on the right edge of the screen, showing the same page with ?view=side.
# Dot-sourced by island-host.ps1, whose window, helpers and message handling it shares.
#
# The window is always see-through, so the page can draw the curved shape with smooth edges.
# The window's cut-out follows the same outline, so clicks everywhere else reach the apps underneath.

$script:side = @{
    on = $false; form = $null; view = $null; pending = $null; timer = $null
    shape = @{ w = 72.0; h = 220.0; hidden = $false } # page pixels
}
$SIDE_FLARE = 22.0   # where the bar curves into the screen edge
$SIDE_CORNER = 24.0
$SIDE_BUTTON = 36.0  # the two round buttons under the bar
$SIDE_GAP = 8.0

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
        # A slim tab, halfway down.
        $left = [single]($w - 10 * $s)
        $top = [single]($h / 2 - 36 * $s)
        $d = [single](10 * $s)
        $path.AddArc($left, $top, $d, $d, 180, 90)
        $path.AddLine($w, $top, $w, [single]($top + 72 * $s))
        $path.AddArc($left, [single]($top + 72 * $s - $d), $d, $d, 90, 90)
        $path.CloseFigure()
        return $path
    }
    $f = [single]($SIDE_FLARE * $s)
    $r = [single]($SIDE_CORNER * $s)
    $path.AddArc([single]($w - 2 * $f), [single](-$f), [single](2 * $f), [single](2 * $f), 0, 90)
    $path.AddArc(0, $f, [single](2 * $r), [single](2 * $r), 270, -90)
    $path.AddArc(0, [single]($h - $f - 2 * $r), [single](2 * $r), [single](2 * $r), 180, -90)
    $path.AddArc([single]($w - 2 * $f), [single]($h - $f), [single](2 * $f), [single](2 * $f), 270, 90)
    $path.CloseFigure()
    $button = [single]($SIDE_BUTTON * $s)
    $x = [single](($w - $button) / 2)
    foreach ($i in 0, 1) {
        $y = [single]($h + ($SIDE_GAP + $i * ($SIDE_BUTTON + $SIDE_GAP)) * $s)
        $path.StartFigure()
        $path.AddEllipse($x, $y, $button, $button)
    }
    $path
}

function Update-SidePlacement {
    $window = $script:side.form
    if (-not $window) { return }
    $s = $script:scale
    $shape = $script:side.shape
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = [int][Math]::Round($shape.w * $s)
    $h = [int][Math]::Round(($shape.h + 2 * ($SIDE_BUTTON + $SIDE_GAP)) * $s)
    $window.Bounds = New-Object System.Drawing.Rectangle(($bounds.Right - $w), ($bounds.Y + [int](($bounds.Height - $h) / 2)), $w, $h)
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
        'side-ready' { if ($script:ai.last) { Send-ToSide 'ai' $script:ai.last } }
        'side-shape' {
            $w = [double]$msg.data.w
            $h = [double]$msg.data.h
            if ($w -lt 40 -or $w -gt 200 -or $h -lt 100 -or $h -gt 800) { return }
            $script:side.shape = @{ w = $w; h = $h; hidden = [bool]$msg.data.hidden }
            Update-SidePlacement
        }
        'side-action' {
            $action = [string]$msg.data
            if (@('open', 'settings', 'hide', 'show') -notcontains $action) { return }
            if (@('open', 'settings') -contains $action) {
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
