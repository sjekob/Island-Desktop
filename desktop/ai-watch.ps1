# Counts the tokens your AI coding tools used, straight from the logs they already write on this PC:
#   Claude Code  %USERPROFILE%\.claude\projects      (or CLAUDE_CONFIG_DIR)
#   Codex CLI    %USERPROFILE%\.codex\sessions       (or CODEX_HOME)
#   Gemini CLI   %USERPROFILE%\.gemini\tmp\*\chats
#   Antigravity  %USERPROFILE%\.gemini\antigravity*\brain
# Your Claude plan limits come live from Claude Code's own /usage command (no model call, no tokens), from the
# copy it keeps in %USERPROFILE%\.claude.json (only the percentages and reset times are read from it), or from
# claude-limits.ps1 if you set that up.
# Prints one JSON line whenever the numbers change. Only counts, model names, times and the names of the
# folders you worked in leave this script: never prompts, replies or file contents. This script itself
# sends nothing over the network; for live limits, Claude Code asks Anthropic as it does when you type /usage.
#   -Once       print the current totals and exit
#   -DataDir    where to keep the saved totals (so the next start is quick) and to look for plan limits
param([switch]$Once, [string]$DataDir = '')
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Web.Extensions

$parser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$parser.MaxJsonLength = [int]::MaxValue
$parser.RecursionLimit = 200
$invariant = [Globalization.CultureInfo]::InvariantCulture

$userHome = $env:USERPROFILE
$claudeRoot = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $userHome '.claude' }) 'projects'
$codexRoot = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $userHome '.codex' }) 'sessions'
$geminiRoot = Join-Path $userHome '.gemini\tmp'
$antigravityRoots = @('antigravity', 'antigravity-ide', 'antigravity-backup' | ForEach-Object { Join-Path $userHome ".gemini\$_\brain" })
$claudeConfig = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { $userHome }) '.claude.json'
$cacheFile = if ($DataDir) { Join-Path $DataDir 'ai-cache.tsv' } else { '' }
$limitsFile = if ($DataDir) { Join-Path $DataDir 'claude-limits.json' } else { '' }
$liveOffFile = if ($DataDir) { Join-Path $DataDir 'claude-live.off' } else { '' }
$liveBlockedFile = if ($DataDir) { Join-Path $DataDir 'claude-live.blocked' } else { '' }
$script:claudeLast = [DateTime]::MinValue
$CACHE_HEADER = "island-ai`t2" # change the number whenever the saved shape or the prices change

$providers = @(
    @{ id = 'claude'; name = 'Claude Code'; roots = @($claudeRoot); filter = '*.jsonl'; must = @('"usage"') }
    @{ id = 'codex'; name = 'Codex CLI'; roots = @($codexRoot); filter = '*.jsonl'; must = @('"token_count"', '"turn_context"', '"session_meta"') }
    @{ id = 'gemini'; name = 'Gemini CLI'; roots = @($geminiRoot); filter = 'session-*.json*'; must = @('"tokens"') }
    @{ id = 'antigravity'; name = 'Antigravity'; roots = $antigravityRoots; filter = '*.jsonl'; within = '\.system_generated\logs\'; must = @('"output_tokens"') }
)

# Anthropic API prices in US dollars per million tokens, from platform.claude.com/docs/en/about-claude/pricing
# on 3 December 2026: input, output, cache read, 5-minute cache write, 1-hour cache write.
# Only used for the "what would this cost at API prices" estimate. Models not listed here are left out of it.
$prices = @{
    'claude-fable-5-2'  = @(8, 40, 0.20, 10, 16)
    'claude-mythos-5-2' = @(8, 40, 0.20, 10, 16)
    'claude-fable-5-1'  = @(10, 50, 0.25, 12.5, 20)
    'claude-mythos-5-1' = @(10, 50, 0.25, 12.5, 20)
    'claude-fable-5'    = @(10, 50, 1, 12.5, 20)
    'claude-mythos-5'   = @(10, 50, 1, 12.5, 20)
    'claude-opus-5-5'   = @(4, 20, 0.20, 5, 8)
    'claude-opus-5'     = @(5, 25, 0.50, 6.25, 10)
    'claude-opus-4-8'   = @(5, 25, 0.50, 6.25, 10)
    'claude-opus-4-7'   = @(5, 25, 0.50, 6.25, 10)
    'claude-opus-4-6'   = @(5, 25, 0.50, 6.25, 10)
    'claude-opus-4-5'   = @(5, 25, 0.50, 6.25, 10)
    'claude-opus-4-1'   = @(15, 75, 1.50, 18.75, 30)
    'claude-opus-4'     = @(15, 75, 1.50, 18.75, 30)
    'claude-sonnet-5-5' = @(2, 10, 0.10, 2.5, 4)
    'claude-sonnet-5'   = @(2, 10, 0.20, 2.5, 4)
    'claude-sonnet-4-6' = @(3, 15, 0.30, 3.75, 6)
    'claude-sonnet-4-5' = @(3, 15, 0.30, 3.75, 6)
    'claude-sonnet-4'   = @(3, 15, 0.30, 3.75, 6)
    'claude-haiku-5-5'  = @(0.10, 0.50, 0.01, 0.125, 0.20)
    'claude-haiku-4-5'  = @(1, 5, 0.10, 1.25, 2)
}
$HAIKU_LONG = @(0.50, 2.50, 0.05, 0.625, 1) # Haiku 5.5 requests with prompts over 100,000 tokens
$priceFor = @{}

function Find-Price([string]$model) {
    if ($priceFor.ContainsKey($model)) { return $priceFor[$model] }
    $found = $null
    foreach ($name in $prices.Keys) {
        # The whole name, optionally followed by a release date or a [tag].
        if ($model -match ('^' + [regex]::Escape($name) + '(-\d{8})?(\[.*)?$')) { $found = @{ name = $name; rate = $prices[$name] }; break }
    }
    $priceFor[$model] = $found
    $found
}

# What one Claude reply would cost at API prices, or -1 when the model's price isn't known.
function Get-ClaudeCost([string]$model, $usage) {
    $price = Find-Price $model
    if (-not $price) { return [double]-1 }
    $in = [long]$usage['input_tokens']
    $out = [long]$usage['output_tokens']
    $read = [long]$usage['cache_read_input_tokens']
    $write = [long]$usage['cache_creation_input_tokens']
    $hour = [long]0
    $split = $usage['cache_creation']
    if ($split) { $hour = [Math]::Min($write, [long]$split['ephemeral_1h_input_tokens']) }
    $rate = $price.rate
    if ($price.name -eq 'claude-haiku-5-5' -and ($in + $read + $write) -gt 100000) { $rate = $HAIKU_LONG }
    $cost = ($in * $rate[0] + $out * $rate[1] + $read * $rate[2] + ($write - $hour) * $rate[3] + $hour * $rate[4]) / 1000000.0
    if ($usage['speed'] -eq 'fast') { $cost *= 2 }
    if ($usage['inference_geo'] -eq 'us') { $cost *= 1.1 }
    $tools = $usage['server_tool_use']
    if ($tools) { $cost += [long]$tools['web_search_requests'] * 0.01 }
    [double]$cost
}

$records = @{}   # one per AI reply, keyed so that a reply logged twice is only counted once
$files = @{}     # how far each log has been read
$sessions = @{}  # newest main-conversation reply per provider, for the context size
$limits = @{}    # plan limits the logs themselves mention (Codex)
$script:changed = $true
$script:unsaved = $false

function Add-Usage($provider, [string]$key, [DateTime]$time, [string]$model, [long]$in, [long]$out, [long]$read, [long]$write, [double]$cost, [string]$project) {
    $id = "$($provider.id)|$key"
    $old = $records[$id]
    # Resumed sessions copy earlier replies, sometimes with the counts zeroed, so the fullest copy wins.
    if ($old -and ($in + $out + $read + $write) -le ($old.input + $old.output + $old.cacheRead + $old.cacheWrite)) { return }
    $records[$id] = @{ provider = $provider.id; time = $time; model = $model; input = $in; output = $out; cacheRead = $read; cacheWrite = $write; cost = $cost; project = $project }
    $script:changed = $true
    $script:unsaved = $true
}

function Set-Context($provider, [DateTime]$time, [string]$model, [long]$tokens) {
    $current = $sessions[$provider.id]
    if (-not $current -or $time -ge $current.time) { $sessions[$provider.id] = @{ time = $time; model = $model; tokens = $tokens } }
}

function ConvertTo-LocalTime($value) {
    [DateTimeOffset]::Parse([string]$value, $invariant).LocalDateTime
}

# A short name for the folder a session was started in: "portfolio", or "island/web" where the last part
# alone would say too little.
function Get-ProjectName([string]$path) {
    $path = ($path -replace '[\\/]\.claude[\\/]worktrees[\\/].*$', '').TrimEnd('\', '/')
    if (-not $path) { return '' }
    if ($path -ieq $userHome) { return 'Home folder' }
    $parts = @($path -split '[\\/]+' | Where-Object { $_ })
    $name = $parts[-1]
    if ($parts.Count -ge 2 -and @('web', 'app', 'src', 'frontend', 'backend', 'client', 'server', 'desktop', 'api', 'site') -contains $name) {
        $name = "$($parts[-2])/$name"
    }
    $name -replace '[\t\r\n]', ' '
}

function Read-ClaudeEntry($provider, $entry, $state) {
    if (-not $state.project -and $entry['cwd']) { $state.project = Get-ProjectName ([string]$entry['cwd']) }
    if ($entry['type'] -ne 'assistant') { return }
    $message = $entry['message']
    if (-not $message) { return }
    $usage = $message['usage']
    if (-not $usage -or $message['model'] -eq '<synthetic>') { return }
    $time = ConvertTo-LocalTime $entry['timestamp']
    $model = [string]$message['model']
    $in = [long]$usage['input_tokens']
    $read = [long]$usage['cache_read_input_tokens']
    $write = [long]$usage['cache_creation_input_tokens']
    # A reply is written to the log once per content block; the last copy has the final numbers.
    $key = "$($message['id'])|$($entry['requestId'])"
    Add-Usage $provider $key $time $model $in ([long]$usage['output_tokens']) $read $write (Get-ClaudeCost $model $usage) $state.project
    if (-not $entry['isSidechain']) { Set-Context $provider $time $model ($in + $read + $write) }
}

# Codex writes how much of the plan is used next to its token counts.
function Set-CodexLimits($entry, $payload) {
    $rate = $payload['rate_limits']
    if (-not $rate) { return }
    $time = ConvertTo-LocalTime $entry['timestamp']
    foreach ($slot in 'primary', 'secondary') {
        $window = $rate[$slot]
        if (-not $window -or $null -eq $window['used_percent']) { continue }
        $current = $limits["codex|$slot"]
        if ($current -and $current.seen -gt $time) { continue }
        $resets = if ($window['resets_at']) { [DateTimeOffset]::FromUnixTimeSeconds([long]$window['resets_at']).LocalDateTime }
        elseif ($window['resets_in_seconds']) { $time.AddSeconds([double]$window['resets_in_seconds']) }
        else { continue }
        $minutes = [long]$window['window_minutes']
        $label = if ($minutes -ge 1440) { "$([Math]::Round($minutes / 1440))-day limit" } elseif ($minutes -ge 60) { "$([Math]::Round($minutes / 60))-hour limit" } else { 'Plan limit' }
        $limits["codex|$slot"] = @{ provider = 'codex'; label = $label; used = [double]$window['used_percent']; resets = $resets; seen = $time }
        $script:changed = $true
        $script:unsaved = $true
    }
}

function Read-CodexEntry($provider, $entry, $state) {
    $payload = $entry['payload']
    if (-not $payload) { return }
    if ($entry['type'] -eq 'session_meta' -or $entry['type'] -eq 'turn_context') {
        if (-not $state.project -and $payload['cwd']) { $state.project = Get-ProjectName ([string]$payload['cwd']) }
        if ($payload['model']) { $state.model = [string]$payload['model'] }
        return
    }
    if ($payload['type'] -ne 'token_count') { return }
    Set-CodexLimits $entry $payload
    if (-not $payload['info']) { return }
    $total = $payload['info']['total_token_usage']
    if (-not $total) { return }
    # Codex logs a running total (and repeats it), so count only what was added since the last line.
    $now = @{ in = [long]$total['input_tokens']; cached = [long]$total['cached_input_tokens']; out = [long]$total['output_tokens'] }
    $before = $state.total
    if (-not $before -or $now.in -lt $before.in) { $before = @{ in = 0; cached = 0; out = 0 } }
    $state.total = $now
    $in = $now.in - $before.in
    $cached = $now.cached - $before.cached
    $out = $now.out - $before.out
    if ($in -le 0 -and $out -le 0) { return }
    $time = ConvertTo-LocalTime $entry['timestamp']
    $model = if ($state.model) { $state.model } else { 'codex' }
    Add-Usage $provider "$($state.path)|$($now.in)|$($now.out)" $time $model ([Math]::Max(0, $in - $cached)) $out $cached 0 -1 $state.project
    $last = $payload['info']['last_token_usage']
    if ($last) { Set-Context $provider $time $model ([long]$last['input_tokens']) }
}

function Read-GeminiEntry($provider, $entry, $state) {
    $tokens = $entry['tokens']
    if (-not $tokens -or -not $entry['timestamp']) { return }
    $time = ConvertTo-LocalTime $entry['timestamp']
    $prompt = [long]$tokens['input']
    $cached = [long]$tokens['cached']
    $in = [Math]::Max(0, $prompt - $cached) + [long]$tokens['tool']
    $out = [long]$tokens['output'] + [long]$tokens['thoughts']
    $model = if ($entry['model']) { [string]$entry['model'] } else { 'gemini' }
    Add-Usage $provider "$($entry['id'])" $time $model $in $out $cached 0 -1 ''
    Set-Context $provider $time $model $prompt
}

# Antigravity writes each model reply into several copies of a conversation's log (and its backup folder),
# so a reply is known by its conversation, step and time. Input here already leaves out what came from cache.
function Read-AntigravityEntry($provider, $entry, $state) {
    if ($entry['source'] -ne 'MODEL' -or $null -eq $entry['output_tokens'] -or -not $entry['created_at']) { return }
    if ($state.path -notmatch '\\brain\\([^\\]+)\\') { return }
    $conversation = $Matches[1]
    $time = ConvertTo-LocalTime $entry['created_at']
    $in = [long]$entry['input_tokens']
    $read = [long]$entry['cache_read_tokens']
    $model = if ($entry['model']) { [string]$entry['model'] } else { 'antigravity' }
    Add-Usage $provider "$conversation|$($entry['step_index'])|$($entry['created_at'])" $time $model $in ([long]$entry['output_tokens']) $read 0 -1 ''
    Set-Context $provider $time $model ($in + $read)
}

function Read-Line($provider, [string]$line, $state) {
    try {
        $entry = $parser.DeserializeObject($line)
        switch ($provider.id) {
            'claude' { Read-ClaudeEntry $provider $entry $state }
            'codex' { Read-CodexEntry $provider $entry $state }
            'gemini' { Read-GeminiEntry $provider $entry $state }
            'antigravity' { Read-AntigravityEntry $provider $entry $state }
        }
    }
    catch { } # a half-written or unfamiliar line
}

# Most lines carry no token counts; a plain text search skips them without parsing.
function Read-Lines($provider, [string]$text, $state) {
    foreach ($line in $text.Split([char]10)) {
        foreach ($marker in $provider.must) {
            if ($line.IndexOf($marker, [StringComparison]::Ordinal) -ge 0) { Read-Line $provider $line $state; break }
        }
    }
}

function New-FileState([string]$path) {
    @{ path = $path; offset = [long]0; model = $null; total = $null; stamp = $null; project = '' }
}

# Reads only what was added to a log since last time.
function Read-Log($provider, $file) {
    $state = $files[$file.FullName]
    if (-not $state) { $state = New-FileState $file.FullName; $files[$file.FullName] = $state }
    $stamp = "$($file.Length)|$($file.LastWriteTimeUtc.Ticks)"
    if ($state.stamp -eq $stamp) { return }

    $stream = New-Object System.IO.FileStream($file.FullName, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        if ($file.Extension -eq '.json') {
            # Older Gemini logs: one document, rewritten each time.
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
            $document = $parser.DeserializeObject($reader.ReadToEnd())
            foreach ($message in $document['messages']) { Read-GeminiEntry $provider $message $state }
        }
        else {
            if ($stream.Length -lt $state.offset) { $state.offset = 0; $state.total = $null }
            $null = $stream.Seek($state.offset, 'Begin')
            $buffer = New-Object byte[] (1MB)
            $pending = New-Object System.IO.MemoryStream
            while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $cut = [Array]::LastIndexOf($buffer, [byte]10, $count - 1, $count)
                if ($cut -lt 0) { $pending.Write($buffer, 0, $count); continue }
                $pending.Write($buffer, 0, $cut + 1)
                $state.offset += $pending.Length
                Read-Lines $provider ([System.Text.Encoding]::UTF8.GetString($pending.ToArray())) $state
                $pending.SetLength(0)
                $pending.Write($buffer, $cut + 1, $count - $cut - 1)
            }
        }
        $state.stamp = $stamp
        $script:unsaved = $true
    }
    finally { $stream.Dispose() }
}

# Newest logs first, so today's numbers show up early during the first (longest) read.
function Update-Records([switch]$Progress) {
    $since = [DateTime]::Today.AddDays(-6)
    $work = foreach ($provider in $providers) {
        foreach ($root in $provider.roots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Filter $provider.filter -ErrorAction SilentlyContinue)) {
                if ($provider.within -and $file.FullName.IndexOf($provider.within, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                if ($file.LastWriteTime -ge $since) { @{ provider = $provider; file = $file } }
            }
        }
    }
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    foreach ($item in ($work | Sort-Object { $_.file.LastWriteTime } -Descending)) {
        try { Read-Log $item.provider $item.file } catch { }
        if ($Progress -and $clock.ElapsedMilliseconds -ge 1500) {
            try { Step-LiveLimits } catch { }
            Write-Report $true
            $clock.Restart()
        }
    }
}

# ---------- Saved totals: the last 7 days and how far each log was read ----------
function Save-Cache {
    if (-not $cacheFile) { return }
    try {
        $since = [DateTime]::Today.AddDays(-6)
        $out = New-Object System.Text.StringBuilder
        $null = $out.AppendLine($CACHE_HEADER)
        foreach ($state in $files.Values) {
            if (-not $state.stamp -or -not (Test-Path -LiteralPath $state.path)) { continue }
            $total = if ($state.total) { "$($state.total.in),$($state.total.cached),$($state.total.out)" } else { '' }
            $null = $out.AppendLine(('F', $state.path, $state.offset, $state.stamp, $state.model, $total, $state.project) -join "`t")
        }
        foreach ($pair in $records.GetEnumerator()) {
            $r = $pair.Value
            if ($r.time -lt $since) { continue }
            $null = $out.AppendLine(('R', $pair.Key, $r.provider, $r.time.Ticks, $r.model, $r.input, $r.output, $r.cacheRead, $r.cacheWrite, $r.cost.ToString('R', $invariant), $r.project) -join "`t")
        }
        foreach ($id in $sessions.Keys) {
            $c = $sessions[$id]
            $null = $out.AppendLine(('S', $id, $c.time.Ticks, $c.model, $c.tokens) -join "`t")
        }
        foreach ($key in $limits.Keys) {
            $l = $limits[$key]
            $null = $out.AppendLine(('L', $key, $l.provider, $l.label, $l.used.ToString('R', $invariant), $l.resets.Ticks, $l.seen.Ticks) -join "`t")
        }
        $temp = "$cacheFile.tmp"
        [IO.File]::WriteAllText($temp, $out.ToString(), [Text.Encoding]::UTF8)
        Move-Item -LiteralPath $temp -Destination $cacheFile -Force
        $script:unsaved = $false
    }
    catch { } # next time it simply reads the logs again
}

function Restore-Cache {
    if (-not $cacheFile -or -not (Test-Path -LiteralPath $cacheFile)) { return $false }
    try {
        $lines = [IO.File]::ReadAllLines($cacheFile, [Text.Encoding]::UTF8)
        if ($lines.Count -lt 1 -or $lines[0] -ne $CACHE_HEADER) { return $false }
        foreach ($line in $lines) {
            $f = $line.Split([char]9)
            switch ($f[0]) {
                'R' {
                    $records[$f[1]] = @{ provider = $f[2]; time = [DateTime]::new([long]$f[3]); model = $f[4]; input = [long]$f[5]; output = [long]$f[6]; cacheRead = [long]$f[7]; cacheWrite = [long]$f[8]; cost = [double]::Parse($f[9], $invariant); project = $f[10] }
                }
                'F' {
                    $state = New-FileState $f[1]
                    $state.offset = [long]$f[2]
                    $state.stamp = $f[3]
                    $state.model = if ($f[4]) { $f[4] } else { $null }
                    if ($f[5]) { $n = $f[5].Split(','); $state.total = @{ in = [long]$n[0]; cached = [long]$n[1]; out = [long]$n[2] } }
                    $state.project = $f[6]
                    $files[$f[1]] = $state
                }
                'S' { $sessions[$f[1]] = @{ time = [DateTime]::new([long]$f[2]); model = $f[3]; tokens = [long]$f[4] } }
                'L' { $limits[$f[1]] = @{ provider = $f[2]; label = $f[3]; used = [double]::Parse($f[4], $invariant); resets = [DateTime]::new([long]$f[5]); seen = [DateTime]::new([long]$f[6]) } }
            }
        }
        return ($records.Count -gt 0)
    }
    catch {
        $records.Clear(); $files.Clear(); $sessions.Clear(); $limits.Clear()
        return $false
    }
}

# ---------- Report ----------
function Get-Milliseconds([DateTime]$time) { ([DateTimeOffset]$time).ToUnixTimeMilliseconds() }

$LIMIT_SLOTS = @(@('five_hour', '5-hour limit'), @('seven_day', 'Weekly limit'))
$script:configLimits = @{ stamp = $null; list = @() }

# What Claude Code itself last fetched. It can be old, so each number carries the time it was read.
function Get-ConfigLimits {
    if (-not (Test-Path -LiteralPath $claudeConfig)) { return }
    try {
        $stamp = (Get-Item -LiteralPath $claudeConfig).LastWriteTimeUtc.Ticks
        if ($stamp -ne $script:configLimits.stamp) {
            $cached = $parser.DeserializeObject([IO.File]::ReadAllText($claudeConfig))['cachedUsageUtilization']
            $list = @(if ($cached -and $cached['utilization']) {
                    foreach ($slot in $LIMIT_SLOTS) {
                        $window = $cached['utilization'][$slot[0]]
                        if (-not $window -or $null -eq $window['utilization']) { continue }
                        # 0% with no reset time is a 5-hour window that hasn't started yet.
                        if (-not $window['resets_at'] -and [double]$window['utilization'] -gt 0) { continue }
                        @{ label = $slot[1]; used = [double]$window['utilization']; resets = $(if ($window['resets_at']) { ConvertTo-LocalTime $window['resets_at'] } else { $null }); seen = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$cached['fetchedAtMs']).LocalDateTime }
                    }
                })
            $script:configLimits = @{ stamp = $stamp; list = $list }
        }
    }
    catch { } # being rewritten right now
    $script:configLimits.list
}

# Claude Code also hands the limits to its status line; claude-limits.ps1 saves those here.
function Get-StatusLimits {
    if (-not $limitsFile -or -not (Test-Path -LiteralPath $limitsFile)) { return }
    try {
        $saved = $parser.DeserializeObject([IO.File]::ReadAllText($limitsFile))
        foreach ($slot in $LIMIT_SLOTS) {
            $window = $saved[$slot[0]]
            if (-not $window) { continue }
            @{ label = $slot[1]; used = [double]$window['used_percentage']; resets = [DateTimeOffset]::FromUnixTimeSeconds([long]$window['resets_at']).LocalDateTime; seen = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$saved['at']).LocalDateTime }
        }
    }
    catch { } # being rewritten right now
}

# ---------- Live Claude limits ----------
# Claude Code's own /usage command reports the plan limits as they are now. It runs locally in Claude Code
# with your sign-in (Island never touches it) and makes no model call, so it costs no tokens. Safe mode keeps
# plugins, hooks and MCP servers out of it. Switched off by the file claude-live.off.
$LIVE_ARGUMENTS = '-p /usage --safe-mode --strict-mcp-config --no-chrome --no-session-persistence --max-budget-usd 0.01 --output-format json'
$script:live = @{ process = $null; output = $null; errors = $null; started = [DateTime]::MinValue; program = $null; failures = 0; list = @(); problem = ''; at = [DateTime]::MinValue }

function Find-Claude {
    $found = @(
        foreach ($editor in '.vscode', '.vscode-insiders', '.cursor', '.windsurf', '.antigravity') {
            $extensions = Join-Path $userHome "$editor\extensions"
            if (Test-Path -LiteralPath $extensions) {
                Get-ChildItem -LiteralPath $extensions -Directory -Filter 'anthropic.claude-code-*' | ForEach-Object { Join-Path $_.FullName 'resources\native-binary\claude.exe' }
            }
        }
        Join-Path $userHome '.local\bin\claude.exe'
        if ($env:APPDATA) { Join-Path $env:APPDATA 'npm\node_modules\@anthropic-ai\claude-code\bin\claude.exe' }
    ) | Where-Object { Test-Path -LiteralPath $_ } | Get-Item | Sort-Object LastWriteTimeUtc -Descending
    if ($found) { @($found)[0] }
}

# "Dec 3, 7:09am", "Dec 4, 3pm" or "7:09am", in this PC's time.
function ConvertFrom-ResetText([string]$text) {
    $text = $text.Trim()
    $formats = [string[]]@('MMM d, h:mmtt', 'MMM d, htt', 'MMM d \a\t h:mmtt', 'MMM d \a\t htt', 'h:mmtt', 'htt')
    $parsed = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($text, $formats, $invariant, [Globalization.DateTimeStyles]::AllowWhiteSpaces, [ref]$parsed)) { return $null }
    $now = [DateTime]::Now
    if ($text -match '^\d') { if ($parsed -lt $now.AddMinutes(-2)) { $parsed = $parsed.AddDays(1) } }
    elseif ($parsed -lt $now.AddDays(-2)) { $parsed = $parsed.AddYears(1) }
    $parsed
}

function Read-LiveAnswer([string]$output) {
    try { $answer = $parser.DeserializeObject($output) } catch { return $false }
    if (-not $answer) { return $false }
    # Should a version ever hand /usage to a model, never run it again until Claude Code is updated.
    if ([double]$answer['total_cost_usd'] -gt 0 -or [int]$answer['num_turns'] -gt 0) {
        [IO.File]::WriteAllText($liveBlockedFile, $script:live.program)
        return $false
    }
    $text = [string]$answer['result']
    $list = @(
        foreach ($slot in @(@('Current session', '5-hour limit'), @('Current week \(all models\)', 'Weekly limit'))) {
            $match = [regex]::Match($text, '(?m)^' + $slot[0] + ':\s*([\d.]+)% used(?:[^\r\n]*?resets\s+([^(\r\n]+))?')
            if (-not $match.Success) { continue }
            $resets = if ($match.Groups[2].Success) { ConvertFrom-ResetText $match.Groups[2].Value } else { $null }
            if ($match.Groups[2].Success -and -not $resets) { continue }
            @{ label = $slot[1]; used = [double]::Parse($match.Groups[1].Value, $invariant); resets = $resets; seen = [DateTime]::Now }
        }
    )
    if (-not $list.Count) { return $false }
    $script:live.list = $list
    $true
}

function Step-LiveLimits {
    if (-not $DataDir) { return }
    $live = $script:live
    if ($live.process) {
        if ($live.process.HasExited -and $live.output.IsCompleted) {
            if (Read-LiveAnswer $live.output.Result) { $live.failures = 0; $live.problem = ''; $live.at = [DateTime]::Now }
            else { $live.failures++; $live.problem = 'failed' }
            $live.process = $null
            $script:changed = $true
        }
        elseif (([DateTime]::Now - $live.started).TotalSeconds -ge 60) {
            try { $live.process.Kill() } catch { }
            $live.process = $null; $live.failures++; $live.problem = 'failed'
            $script:changed = $true
        }
        return
    }
    if (Test-Path -LiteralPath $liveOffFile) {
        if ($live.list.Count -or $live.at -gt [DateTime]::MinValue) { $live.list = @(); $live.at = [DateTime]::MinValue; $script:changed = $true }
        $live.started = [DateTime]::MinValue; $live.failures = 0; $live.problem = ''
        return
    }
    # Often while Claude is working, now and then otherwise, and right after a limit starts over.
    $now = [DateTime]::Now
    $busy = $script:claudeLast -gt $now.AddMinutes(-10)
    # After a failure (often just no network yet) try again soon, backing off to a quarter of an hour.
    $minutes = if ($live.failures) { [Math]::Min(15, $live.failures) } elseif ($busy) { 2 } else { 5 }
    $reset = [bool]($live.list | Where-Object { $_.resets -and $_.resets -le $now -and $_.resets -gt $live.started })
    if (-not $reset -and ($now - $live.started).TotalMinutes -lt $minutes) { return }
    $live.started = $now
    try {
        $program = if (Test-Path -LiteralPath $claudeConfig) { Find-Claude } # no config: Claude Code was never used here
        if (-not $program) { Set-LiveProblem 'missing'; return }
        $live.program = '{0}|{1}' -f $program.FullName, $program.LastWriteTimeUtc.Ticks
        if ((Test-Path -LiteralPath $liveBlockedFile) -and [IO.File]::ReadAllText($liveBlockedFile) -eq $live.program) { Set-LiveProblem 'blocked'; return }
        $folder = Join-Path $DataDir 'claude-usage'
        $null = [IO.Directory]::CreateDirectory($folder)
        $info = New-Object System.Diagnostics.ProcessStartInfo $program.FullName
        $info.Arguments = $LIVE_ARGUMENTS
        $info.WorkingDirectory = $folder
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardInput = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $live.process = [System.Diagnostics.Process]::Start($info)
        $live.process.StandardInput.Close()
        $live.output = $live.process.StandardOutput.ReadToEndAsync()
        $live.errors = $live.process.StandardError.ReadToEndAsync()
    }
    catch { $live.process = $null; $live.failures++; Set-LiveProblem 'failed' }
}

function Set-LiveProblem([string]$problem) {
    if ($script:live.problem -ne $problem) { $script:live.problem = $problem; $script:changed = $true }
}

# What to tell the page about the live check.
function Get-LiveState {
    $state = if (-not $DataDir -or (Test-Path -LiteralPath $liveOffFile)) { 'off' }
    elseif ($script:live.problem) { $script:live.problem }
    elseif ($script:live.at -gt [DateTime]::MinValue) { 'ok' }
    else { 'checking' }
    @{ state = $state; at = if ($script:live.at -gt [DateTime]::MinValue) { Get-Milliseconds $script:live.at } else { 0 } }
}

# Claude Code reports a reset at 06:59:59.8 for what it shows as 3pm.
function Get-NearestMinute([DateTime]$time) {
    $time = $time.AddSeconds(30)
    $time.AddTicks(-($time.Ticks % [TimeSpan]::TicksPerMinute))
}

# Whichever source read each limit most recently.
function Get-ClaudeLimits {
    $newest = @{}
    foreach ($limit in @(Get-ConfigLimits) + @(Get-StatusLimits) + @($script:live.list)) {
        if ($limit -and (-not $newest[$limit.label] -or $limit.seen -gt $newest[$limit.label].seen)) { $newest[$limit.label] = $limit }
    }
    $newest.Values
}

function Get-Limits([string]$id) {
    $list = if ($id -eq 'claude') { @(Get-ClaudeLimits) } else { @($limits.Values | Where-Object { $_.provider -eq $id }) }
    $now = [DateTime]::Now
    # A limit whose window has since reset says nothing any more. No reset time means no window is running,
    # which stops being true once Claude has replied after the reading.
    $list | Where-Object { if ($_.resets) { $_.resets -gt $now } else { $id -ne 'claude' -or $script:claudeLast -le $_.seen.AddMinutes(10) } } | Sort-Object { $_.label } | ForEach-Object {
        @{
            id       = if ($_.label -like '5-hour*') { 'five' } elseif ($_.label -like 'Week*' -or $_.label -like '7-day*') { 'week' } else { '' }
            label    = $_.label
            used     = [Math]::Round($_.used, 1)
            resetsAt = if ($_.resets) { Get-Milliseconds (Get-NearestMinute $_.resets) } else { 0 }
            seenAt   = Get-Milliseconds $_.seen
        }
    }
}

function New-Total { @{ input = [long]0; output = [long]0; cacheRead = [long]0; cacheWrite = [long]0; total = [long]0; replies = 0; cost = [double]0; unpriced = [long]0 } }

function Add-To($sum, $record) {
    $tokens = $record.input + $record.output + $record.cacheRead + $record.cacheWrite
    $sum.input += $record.input
    $sum.output += $record.output
    $sum.cacheRead += $record.cacheRead
    $sum.cacheWrite += $record.cacheWrite
    $sum.total += $tokens
    $sum.replies++
    if ($record.cost -ge 0) { $sum.cost += $record.cost } else { $sum.unpriced += $tokens }
}

function Get-Report([bool]$scanning) {
    $today = [DateTime]::Today
    $window = [DateTime]::Now.AddHours(-5)
    $stale = New-Object System.Collections.ArrayList
    # Claude's 5-hour limit runs in fixed windows; when the current one is known, count that one.
    $session = @(Get-Limits 'claude') | Where-Object { $_.id -eq 'five' -and $_.resetsAt -gt 0 } | Select-Object -First 1
    $sessionFrom = if ($session) { [DateTimeOffset]::FromUnixTimeMilliseconds($session.resetsAt).LocalDateTime.AddHours(-5) } else { $null }
    $byProvider = @{}
    foreach ($provider in $providers) {
        $byProvider[$provider.id] = @{ today = New-Total; window = New-Total; week = New-Total; days = [long[]]::new(7); models = @{}; projects = @{}; last = [DateTime]::MinValue }
    }
    foreach ($pair in $records.GetEnumerator()) {
        $r = $pair.Value
        $age = ($today - $r.time.Date).Days
        if ($age -gt 6) { $null = $stale.Add($pair.Key); continue }
        $p = $byProvider[$r.provider]
        $sum = $r.input + $r.output + $r.cacheRead + $r.cacheWrite
        if ($age -ge 0) { $p.days[6 - $age] += $sum }
        if ($r.time -gt $p.last) { $p.last = $r.time }
        $from = if ($r.provider -eq 'claude' -and $sessionFrom) { $sessionFrom } else { $window }
        if ($r.time -ge $from) { Add-To $p.window $r }
        Add-To $p.week $r
        $project = $null
        if ($r.project) {
            $project = $p.projects[$r.project]
            if (-not $project) { $project = @{ today = [long]0; week = [long]0; todayCost = [double]0; weekCost = [double]0 }; $p.projects[$r.project] = $project }
            $project.week += $sum
            if ($r.cost -ge 0) { $project.weekCost += $r.cost }
        }
        if ($age -eq 0) {
            Add-To $p.today $r
            if (-not $p.models.ContainsKey($r.model)) { $p.models[$r.model] = New-Total }
            Add-To $p.models[$r.model] $r
            if ($project) {
                $project.today += $sum
                if ($r.cost -ge 0) { $project.todayCost += $r.cost }
            }
        }
    }
    foreach ($key in $stale) { $records.Remove($key) }
    $script:claudeLast = $byProvider['claude'].last

    $list = New-Object System.Collections.ArrayList
    foreach ($provider in $providers) {
        $p = $byProvider[$provider.id]
        $context = $sessions[$provider.id]
        $models = @($p.models.GetEnumerator() | Sort-Object { $_.Value.total } -Descending | ForEach-Object {
                @{ name = $_.Key; total = $_.Value.total; output = $_.Value.output; replies = $_.Value.replies; cost = $_.Value.cost }
            })
        $projects = @($p.projects.GetEnumerator() | Sort-Object { $_.Value.week } -Descending | Select-Object -First 20 | ForEach-Object {
                @{ name = $_.Key; today = $_.Value.today; week = $_.Value.week; todayCost = $_.Value.todayCost; weekCost = $_.Value.weekCost }
            })
        $null = $list.Add([ordered]@{
                id       = $provider.id
                name     = $provider.name
                found    = [bool]($provider.roots | Where-Object { Test-Path -LiteralPath $_ })
                today    = $p.today
                window   = $p.window
                windowFrom = if ($provider.id -eq 'claude' -and $sessionFrom) { Get-Milliseconds $sessionFrom } else { 0 }
                week     = $p.week
                days     = @($p.days)
                models   = $models
                projects = $projects
                limits   = @(Get-Limits $provider.id)
                lastAt   = if ($p.last -gt [DateTime]::MinValue) { Get-Milliseconds $p.last } else { 0 }
                context  = if ($context) { @{ tokens = $context.tokens; model = $context.model; at = Get-Milliseconds $context.time } } else { $null }
            })
    }
    ConvertTo-Json -InputObject @{ scanning = $scanning; sources = @($list); live = Get-LiveState } -Compress -Depth 6
}

function Write-Report([bool]$scanning) {
    try {
        [Console]::Out.WriteLine((Get-Report $scanning))
        [Console]::Out.Flush()
    }
    catch { exit 0 } # Island closed
}

if ($Once) {
    $null = Restore-Cache
    Update-Records
    Save-Cache
    Write-Report $false
    exit 0
}

$stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput())
$pending = $stdin.ReadLineAsync()
$lastSent = [DateTime]::MinValue
# The limits are asked for first, so they needn't wait for a long first read of the logs.
try { Step-LiveLimits } catch { }
# With saved totals the whole week shows at once; the logs then only add what is new.
if (Restore-Cache) { Write-Report $false; try { Update-Records } catch { } }
else { try { Update-Records -Progress } catch { } }
Save-Cache
$lastSaved = [DateTime]::Now
$limitsStamp = $null

while ($true) {
    try { Update-Records } catch { }
    try { Step-LiveLimits } catch { }
    if ($limitsFile -and (Test-Path -LiteralPath $limitsFile)) {
        $stamp = (Get-Item -LiteralPath $limitsFile).LastWriteTimeUtc.Ticks
        if ($stamp -ne $limitsStamp) { $limitsStamp = $stamp; $script:changed = $true }
    }
    # Also resend now and then, so "today" and the 5-hour window stay right while nothing happens.
    if ($script:changed -or ([DateTime]::Now - $lastSent).TotalSeconds -ge 30) {
        $script:changed = $false
        $lastSent = [DateTime]::Now
        Write-Report $false
    }
    if ($script:unsaved -and ([DateTime]::Now - $lastSaved).TotalSeconds -ge 60) {
        Save-Cache
        $lastSaved = [DateTime]::Now
    }
    for ($i = 0; $i -lt 30; $i++) {
        if ($pending.IsCompleted) {
            if ($null -eq $pending.Result) { exit 0 } # Island closed
            if ($pending.Result -eq 'refresh') {
                # You're looking at the numbers: check the limits again, unless that just happened.
                $lastSent = [DateTime]::MinValue
                if (-not $script:live.process -and ([DateTime]::Now - $script:live.started).TotalSeconds -ge 20) { $script:live.started = [DateTime]::MinValue }
            }
            $pending = $stdin.ReadLineAsync()
            break
        }
        Start-Sleep -Milliseconds 100
    }
}
