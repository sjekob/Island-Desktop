# Reports every app that is playing media (Spotify, Chrome/YouTube, Edge, Media Player...) as one JSON line per second,
# and runs play/pause/next/previous/seek commands that arrive as JSON lines on stdin.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. "$PSScriptRoot\media-common.ps1"

$manager = Get-MediaManager
$artTried = @{}
$artSent = @{}

# PowerShell can't use the WinRT stream interfaces directly, so go through reflection.
$script:ContentTypeProp = [Windows.Storage.Streams.IContentTypeProvider].GetProperty('ContentType')
$script:AsStreamForRead = [System.IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [Type[]]@([Windows.Storage.Streams.IInputStream]))

function Get-Art($thumbnail) {
    try {
        $stream = Await ($thumbnail.OpenReadAsync()) ([Windows.Storage.Streams.IRandomAccessStreamWithContentType])
        $type = $script:ContentTypeProp.GetValue($stream)
        if (-not $type) { $type = 'image/jpeg' }
        $source = $script:AsStreamForRead.Invoke($null, @($stream))
        $memory = New-Object System.IO.MemoryStream
        $source.CopyTo($memory)
        $source.Dispose()
        if ($memory.Length -eq 0 -or $memory.Length -gt 3MB) { return $null }
        "data:$type;base64," + [Convert]::ToBase64String($memory.ToArray())
    }
    catch { $null }
}

function Invoke-MediaCommand($line) {
    try {
        $command = $line | ConvertFrom-Json
        $session = $manager.GetSessions() | Where-Object { $_.SourceAppUserModelId -eq $command.id } | Select-Object -First 1
        if (-not $session) { $session = $manager.GetCurrentSession() }
        if (-not $session) { return }
        $operation = switch ($command.cmd) {
            'toggle' { $session.TryTogglePlayPauseAsync() }
            'next' { $session.TrySkipNextAsync() }
            'prev' { $session.TrySkipPreviousAsync() }
            'seek' { $session.TryChangePlaybackPositionAsync([long]([double]$command.value * 10000000)) }
        }
        if ($operation) { $null = Await $operation ([bool]) }
    }
    catch { }
}

function Write-State {
    $list = New-Object System.Collections.ArrayList
    foreach ($session in $manager.GetSessions()) {
        try {
            $id = $session.SourceAppUserModelId
            $props = Await ($session.TryGetMediaPropertiesAsync()) $script:PropsType
            $info = $session.GetPlaybackInfo()
            $timeline = $session.GetTimelineProperties()
            $playing = "$($info.PlaybackStatus)" -eq 'Playing'

            $position = $timeline.Position.TotalSeconds
            $duration = ($timeline.EndTime - $timeline.StartTime).TotalSeconds
            if ($playing -and $timeline.LastUpdatedTime.Year -gt 2000) {
                $drift = ([DateTimeOffset]::Now - $timeline.LastUpdatedTime).TotalSeconds
                if ($drift -gt 0 -and $drift -lt 21600) { $position += $drift }
            }

            # Artwork is sent once per track (it's big); the page remembers it.
            $key = "$id|$($props.Title)|$($props.Artist)"
            $art = $null
            # Apps often send the cover a moment after the title, so retry (at most every 3 s) until we have it.
            if (-not $artSent.ContainsKey($key) -and $props.Thumbnail) {
                $lastTry = $artTried[$key]
                if (-not $lastTry -or ([DateTime]::Now - $lastTry).TotalSeconds -ge 3) {
                    $artTried[$key] = [DateTime]::Now
                    $found = Get-Art $props.Thumbnail
                    if ($found) { $art = $found; $artSent[$key] = $true }
                }
            }

            $null = $list.Add([ordered]@{
                    id       = $id
                    title    = "$($props.Title)"
                    artist   = "$($props.Artist)"
                    album    = "$($props.AlbumTitle)"
                    playing  = $playing
                    position = [math]::Round([math]::Max(0, $position), 1)
                    duration = [math]::Round([math]::Max(0, $duration), 1)
                    canSeek  = [bool]$info.Controls.IsPlaybackPositionEnabled
                    art      = $art
                })
        }
        catch { }
    }
    if ($artTried.Count -gt 60) { $artTried.Clear(); $artSent.Clear() }
    $json = ConvertTo-Json -InputObject @($list) -Compress -Depth 3
    try {
        [Console]::Out.WriteLine($json)
        [Console]::Out.Flush()
    }
    catch { exit 0 } # Island closed
}

$stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput())
$pending = $stdin.ReadLineAsync()
$nextReport = [DateTime]::MinValue

while ($true) {
    $handled = $false
    while ($pending.IsCompleted) {
        $line = $pending.Result
        if ($null -eq $line) { exit 0 } # Island closed
        Invoke-MediaCommand $line
        $handled = $true
        $pending = $stdin.ReadLineAsync()
    }
    if ($handled) { Start-Sleep -Milliseconds 250; $nextReport = [DateTime]::MinValue }
    if ([DateTime]::Now -ge $nextReport) {
        Write-State
        $nextReport = [DateTime]::Now.AddSeconds(1)
    }
    Start-Sleep -Milliseconds 100
}
