# Optional: shows your real Claude plan limits in Island.
#
# Claude Code hands the limits to one thing only, its status line. Add this to %USERPROFILE%\.claude\settings.json
# (use forward slashes, and the folder Island is installed in):
#
#   "statusLine": {
#     "type": "command",
#     "command": "powershell -NoProfile -ExecutionPolicy Bypass -File C:/Users/YOU/AppData/Local/Programs/Island/claude-limits.ps1"
#   }
#
# Each time Claude Code draws its status line, this saves the two percentages and their reset times for
# Island, and prints them. Nothing else from what Claude Code passes in is kept, and nothing is sent anywhere.
# Limits are only passed for claude.ai Pro, Max and Ultra plans, after the first reply in a session.
param([string]$DataDir = (Join-Path $env:LOCALAPPDATA 'Island'))
try {
    Add-Type -AssemblyName System.Web.Extensions
    $parser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $parser.MaxJsonLength = [int]::MaxValue
    $reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), [System.Text.Encoding]::UTF8)
    $data = $parser.DeserializeObject($reader.ReadToEnd())
    $rate = $data['rate_limits']
    $keep = @{ at = [DateTimeOffset]::Now.ToUnixTimeMilliseconds() }
    $text = @()
    foreach ($slot in @(@('five_hour', '5h'), @('seven_day', 'week'))) {
        $window = if ($rate) { $rate[$slot[0]] }
        if (-not $window -or $null -eq $window['used_percentage'] -or -not $window['resets_at']) { continue }
        $keep[$slot[0]] = @{ used_percentage = [double]$window['used_percentage']; resets_at = [long]$window['resets_at'] }
        $text += "$($slot[1]) $([Math]::Round([double]$window['used_percentage']))%"
    }
    if ($text.Count) {
        $null = New-Item -ItemType Directory -Force $DataDir
        [IO.File]::WriteAllText((Join-Path $DataDir 'claude-limits.json'), (ConvertTo-Json -InputObject $keep -Compress))
    }
    $model = if ($data['model']) { [string]$data['model']['display_name'] }
    (@($model) + $text | Where-Object { $_ }) -join ' | '
}
catch { 'Island: limits unavailable' }
