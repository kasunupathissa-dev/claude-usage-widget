# Claude usage bridge: a Claude Code status line script for Windows.
#
# Claude Code pipes session JSON to this script on stdin. For Pro / Max / Ultra
# plans that JSON includes `rate_limits.five_hour` and `rate_limits.seven_day`
# (documented at https://code.claude.com/docs/en/statusline). This script:
#   1. saves those numbers to %LOCALAPPDATA%\ClaudeUsage\usage.json (read by the Windows widget)
#   2. optionally pushes them to a private GitHub Gist (read by the iOS widget), at most every 2 minutes
#   3. prints a short status line for Claude Code (or the output of your previous status line command)
#
# It never reads or sends your Claude credentials.

$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$DataDir    = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$UsageFile  = Join-Path $DataDir 'usage.json'
$ConfigFile = Join-Path $DataDir 'config.json'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

$raw = [Console]::In.ReadToEnd()
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

$config = $null
if (Test-Path $ConfigFile) { $config = Get-Content $ConfigFile -Raw | ConvertFrom-Json }

$session = $null
try { $session = $raw | ConvertFrom-Json } catch { }

# ---- 1. merge the new numbers with what we saved last time ------------------------------
$prev = $null
if (Test-Path $UsageFile) { try { $prev = Get-Content $UsageFile -Raw | ConvertFrom-Json } catch { } }

function Get-Window($name) {
    $w = $null
    if ($session -and $session.rate_limits) { $w = $session.rate_limits.$name }
    if ($w -and $null -ne $w.used_percentage) {
        return [ordered]@{ used_percentage = [double]$w.used_percentage; resets_at = [long]$w.resets_at; seen_at = $now }
    }
    # Not in this update: keep the last value until its window resets.
    if ($prev -and $prev.$name -and $prev.$name.resets_at -gt $now) {
        return [ordered]@{ used_percentage = [double]$prev.$name.used_percentage; resets_at = [long]$prev.$name.resets_at; seen_at = [long]$prev.$name.seen_at }
    }
    return $null
}

$five  = Get-Window 'five_hour'
$seven = Get-Window 'seven_day'
$hasNew = $session -and $session.rate_limits

$snapshot = [ordered]@{
    schema     = 1
    source     = 'claude-code-statusline'
    updated_at = $(if ($hasNew) { $now } elseif ($prev) { [long]$prev.updated_at } else { $now })
    five_hour  = $five
    seven_day  = $seven
}
$json = $snapshot | ConvertTo-Json -Depth 5 -Compress

$prevComparable = if ($prev) { ($prev.five_hour.used_percentage, $prev.seven_day.used_percentage, $prev.five_hour.resets_at, $prev.seven_day.resets_at) -join '|' } else { '' }
$newComparable  = ($five.used_percentage, $seven.used_percentage, $five.resets_at, $seven.resets_at) -join '|'
$changed = $prevComparable -ne $newComparable

if ($hasNew -or -not (Test-Path $UsageFile)) {
    $tmp = "$UsageFile.tmp"
    [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -Force $tmp $UsageFile
}

# ---- 2. push to the Gist for the iPhone widget (in the background, throttled) -----------
if ($hasNew -and $config -and $config.gist_id) {
    $stamp = Join-Path $DataDir 'last-upload.txt'
    $last = 0
    if (Test-Path $stamp) { [long]::TryParse((Get-Content $stamp -Raw).Trim(), [ref]$last) | Out-Null }
    $due = ($now - $last) -ge 120 -and ($changed -or ($now - $last) -ge 900)
    if ($due) {
        Set-Content -Path $stamp -Value $now -NoNewline
        $uploader = Join-Path $PSScriptRoot 'upload-gist.ps1'
        Start-Process -WindowStyle Hidden -FilePath 'powershell.exe' `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$uploader`"") | Out-Null
    }
}

# ---- 3. print the status line -------------------------------------------------------------
if ($config -and $config.chain_command) {
    # You had a status line before installing this; keep showing it.
    # Claude Code on Windows runs status lines through Git Bash, so use it too when it's there.
    $gitBash = @("$env:ProgramFiles\Git\bin\bash.exe", "${env:ProgramFiles(x86)}\Git\bin\bash.exe", "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($env:CLAUDE_CODE_GIT_BASH_PATH -and (Test-Path $env:CLAUDE_CODE_GIT_BASH_PATH)) { $gitBash = $env:CLAUDE_CODE_GIT_BASH_PATH }
    if ($gitBash) { $raw | & $gitBash -c $config.chain_command }
    else          { $raw | & cmd.exe /d /c $config.chain_command }
    exit 0
}

function Format-Left($resetsAt) {
    if (-not $resetsAt) { return '' }
    $s = [long]$resetsAt - $now
    if ($s -le 0) { return '' }
    $h = [math]::Floor($s / 3600); $m = [math]::Floor(($s % 3600) / 60)
    if ($h -ge 24) { return " ({0}d {1}h)" -f [math]::Floor($h / 24), ($h % 24) }
    return " ({0}h {1}m)" -f $h, $m
}

$parts = @()
if ($session -and $session.model -and $session.model.display_name) { $parts += "[$($session.model.display_name)]" }
if ($five)  { $parts += ("5h {0:N0}%{1}" -f $five.used_percentage,  (Format-Left $five.resets_at)) }
if ($seven) { $parts += ("7d {0:N0}%{1}" -f $seven.used_percentage, (Format-Left $seven.resets_at)) }
if (-not $five -and -not $seven) { $parts += 'usage: waiting for first reply' }
Write-Output ($parts -join ' | ')
