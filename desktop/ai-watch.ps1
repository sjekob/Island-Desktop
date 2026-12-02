# Counts the tokens your AI coding tools used, straight from the logs they already write on this PC:
#   Claude Code  %USERPROFILE%\.claude\projects      (or CLAUDE_CONFIG_DIR)
#   Codex CLI    %USERPROFILE%\.codex\sessions       (or CODEX_HOME)
#   Gemini CLI   %USERPROFILE%\.gemini\tmp\*\chats
# Prints one JSON line whenever the numbers change. Only counts, model names and times leave this script:
# never prompts, replies or file contents. Nothing is sent over the network.
#   -Once   print the current totals and exit
param([switch]$Once)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Web.Extensions

$parser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$parser.MaxJsonLength = [int]::MaxValue
$parser.RecursionLimit = 200

$userHome = $env:USERPROFILE
$claudeRoot = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $userHome '.claude' }) 'projects'
$codexRoot = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $userHome '.codex' }) 'sessions'
$geminiRoot = Join-Path $userHome '.gemini\tmp'

$providers = @(
    @{ id = 'claude'; name = 'Claude Code'; root = $claudeRoot; filter = '*.jsonl'; must = @('"usage"') }
    @{ id = 'codex'; name = 'Codex CLI'; root = $codexRoot; filter = '*.jsonl'; must = @('"token_count"', '"turn_context"') }
    @{ id = 'gemini'; name = 'Gemini CLI'; root = $geminiRoot; filter = 'session-*.json*'; must = @('"tokens"') }
)

$records = @{}   # one per AI reply, keyed so that a reply logged twice is only counted once
$files = @{}     # how far each log has been read
$sessions = @{}  # newest main-conversation reply per provider, for the context size
$script:changed = $true

function Add-Usage($provider, [string]$key, [DateTime]$time, [string]$model, [long]$in, [long]$out, [long]$read, [long]$write) {
    $id = "$($provider.id)|$key"
    $old = $records[$id]
    if ($old -and $old.input -eq $in -and $old.output -eq $out -and $old.cacheRead -eq $read -and $old.cacheWrite -eq $write) { return }
    $records[$id] = @{ provider = $provider.id; time = $time; model = $model; input = $in; output = $out; cacheRead = $read; cacheWrite = $write }
    $script:changed = $true
}

function Set-Context($provider, [DateTime]$time, [string]$model, [long]$tokens) {
    $current = $sessions[$provider.id]
    if (-not $current -or $time -ge $current.time) { $sessions[$provider.id] = @{ time = $time; model = $model; tokens = $tokens } }
}

function ConvertTo-LocalTime($value) {
    [DateTimeOffset]::Parse([string]$value, [Globalization.CultureInfo]::InvariantCulture).LocalDateTime
}

function Read-ClaudeEntry($provider, $entry, $state) {
    if ($entry['type'] -ne 'assistant') { return }
    $message = $entry['message']
    if (-not $message) { return }
    $usage = $message['usage']
    if (-not $usage -or $message['model'] -eq '<synthetic>') { return }
    $time = ConvertTo-LocalTime $entry['timestamp']
    $in = [long]$usage['input_tokens']
    $read = [long]$usage['cache_read_input_tokens']
    $write = [long]$usage['cache_creation_input_tokens']
    # A reply is written to the log once per content block; the last copy has the final numbers.
    $key = "$($message['id'])|$($entry['requestId'])"
    Add-Usage $provider $key $time ([string]$message['model']) $in ([long]$usage['output_tokens']) $read $write
    if (-not $entry['isSidechain']) { Set-Context $provider $time ([string]$message['model']) ($in + $read + $write) }
}

function Read-CodexEntry($provider, $entry, $state) {
    $payload = $entry['payload']
    if (-not $payload) { return }
    if ($entry['type'] -eq 'turn_context') { $state.model = [string]$payload['model']; return }
    if ($payload['type'] -ne 'token_count' -or -not $payload['info']) { return }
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
    Add-Usage $provider "$($state.path)|$($now.in)|$($now.out)" $time $model ([Math]::Max(0, $in - $cached)) $out $cached 0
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
    Add-Usage $provider "$($entry['id'])" $time $model $in $out $cached 0
    Set-Context $provider $time $model $prompt
}

function Read-Line($provider, [string]$line, $state) {
    try {
        $entry = $parser.DeserializeObject($line)
        switch ($provider.id) {
            'claude' { Read-ClaudeEntry $provider $entry $state }
            'codex' { Read-CodexEntry $provider $entry $state }
            'gemini' { Read-GeminiEntry $provider $entry $state }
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

# Reads only what was added to a log since last time.
function Read-Log($provider, $file) {
    $state = $files[$file.FullName]
    if (-not $state) { $state = @{ path = $file.FullName; offset = [long]0; model = $null; total = $null; stamp = $null }; $files[$file.FullName] = $state }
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
    }
    finally { $stream.Dispose() }
}

# Newest logs first, so today's numbers show up early during the first (longest) read.
function Update-Records([switch]$Progress) {
    $since = [DateTime]::Today.AddDays(-6)
    $work = foreach ($provider in $providers) {
        if (-not (Test-Path -LiteralPath $provider.root)) { continue }
        foreach ($file in (Get-ChildItem -LiteralPath $provider.root -Recurse -File -Filter $provider.filter -ErrorAction SilentlyContinue)) {
            if ($file.LastWriteTime -ge $since) { @{ provider = $provider; file = $file } }
        }
    }
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    foreach ($item in ($work | Sort-Object { $_.file.LastWriteTime } -Descending)) {
        try { Read-Log $item.provider $item.file } catch { }
        if ($Progress -and $clock.ElapsedMilliseconds -ge 1500) {
            Write-Report $true
            $clock.Restart()
        }
    }
}

function New-Total { @{ input = [long]0; output = [long]0; cacheRead = [long]0; cacheWrite = [long]0; total = [long]0; replies = 0 } }

function Add-To($sum, $record) {
    $sum.input += $record.input
    $sum.output += $record.output
    $sum.cacheRead += $record.cacheRead
    $sum.cacheWrite += $record.cacheWrite
    $sum.total += $record.input + $record.output + $record.cacheRead + $record.cacheWrite
    $sum.replies++
}

function Get-Milliseconds([DateTime]$time) { ([DateTimeOffset]$time).ToUnixTimeMilliseconds() }

function Get-Report([bool]$scanning) {
    $today = [DateTime]::Today
    $window = [DateTime]::Now.AddHours(-5)
    $stale = New-Object System.Collections.ArrayList
    $byProvider = @{}
    foreach ($provider in $providers) {
        $byProvider[$provider.id] = @{ today = New-Total; window = New-Total; days = [long[]]::new(7); models = @{}; last = [DateTime]::MinValue }
    }
    foreach ($pair in $records.GetEnumerator()) {
        $r = $pair.Value
        $age = ($today - $r.time.Date).Days
        if ($age -gt 6) { $null = $stale.Add($pair.Key); continue }
        $p = $byProvider[$r.provider]
        $sum = $r.input + $r.output + $r.cacheRead + $r.cacheWrite
        if ($age -ge 0) { $p.days[6 - $age] += $sum }
        if ($r.time -gt $p.last) { $p.last = $r.time }
        if ($r.time -ge $window) { Add-To $p.window $r }
        if ($age -eq 0) {
            Add-To $p.today $r
            if (-not $p.models.ContainsKey($r.model)) { $p.models[$r.model] = New-Total }
            Add-To $p.models[$r.model] $r
        }
    }
    foreach ($key in $stale) { $records.Remove($key) }

    $list = New-Object System.Collections.ArrayList
    foreach ($provider in $providers) {
        $p = $byProvider[$provider.id]
        $context = $sessions[$provider.id]
        $models = @($p.models.GetEnumerator() | Sort-Object { $_.Value.total } -Descending | ForEach-Object {
                @{ name = $_.Key; total = $_.Value.total; output = $_.Value.output; replies = $_.Value.replies }
            })
        $null = $list.Add([ordered]@{
                id      = $provider.id
                name    = $provider.name
                found   = [bool](Test-Path -LiteralPath $provider.root)
                today   = $p.today
                window  = $p.window
                days    = @($p.days)
                models  = $models
                lastAt  = if ($p.last -gt [DateTime]::MinValue) { Get-Milliseconds $p.last } else { 0 }
                context = if ($context) { @{ tokens = $context.tokens; model = $context.model; at = Get-Milliseconds $context.time } } else { $null }
            })
    }
    ConvertTo-Json -InputObject @{ scanning = $scanning; sources = @($list) } -Compress -Depth 6
}

function Write-Report([bool]$scanning) {
    try {
        [Console]::Out.WriteLine((Get-Report $scanning))
        [Console]::Out.Flush()
    }
    catch { exit 0 } # Island closed
}

if ($Once) {
    Update-Records
    Write-Report $false
    exit 0
}

$stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput())
$pending = $stdin.ReadLineAsync()
$lastSent = [DateTime]::MinValue
try { Update-Records -Progress } catch { }

while ($true) {
    try { Update-Records } catch { }
    # Also resend now and then, so "today" and the 5-hour window stay right while nothing happens.
    if ($script:changed -or ([DateTime]::Now - $lastSent).TotalSeconds -ge 30) {
        $script:changed = $false
        $lastSent = [DateTime]::Now
        Write-Report $false
    }
    for ($i = 0; $i -lt 30; $i++) {
        if ($pending.IsCompleted) {
            if ($null -eq $pending.Result) { exit 0 } # Island closed
            if ($pending.Result -eq 'refresh') { $lastSent = [DateTime]::MinValue }
            $pending = $stdin.ReadLineAsync()
            break
        }
        Start-Sleep -Milliseconds 100
    }
}
