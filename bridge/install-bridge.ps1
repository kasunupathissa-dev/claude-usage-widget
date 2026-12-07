# Installs the Claude usage bridge as your Claude Code status line.
# Run from this folder:  powershell -ExecutionPolicy Bypass -File .\install-bridge.ps1
$ErrorActionPreference = 'Stop'

$DataDir    = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$BridgeDir  = Join-Path $DataDir 'bridge'
$ConfigFile = Join-Path $DataDir 'config.json'
New-Item -ItemType Directory -Force -Path $BridgeDir | Out-Null
Copy-Item -Force (Join-Path $PSScriptRoot '*.ps1') $BridgeDir

# Claude Code cannot always see %LOCALAPPDATA% when it runs the status line, so the script
# it runs lives under ~/.claude, which it can always read. The data file stays in $DataDir.
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$RunDir    = Join-Path $claudeDir 'claude-usage'
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
foreach ($f in 'claude-usage-statusline.ps1', 'upload-gist.ps1') {
    if (Test-Path (Join-Path $PSScriptRoot $f)) { Copy-Item -Force (Join-Path $PSScriptRoot $f) $RunDir }
}
# Claude Code runs this through Git Bash, which expands $HOME.
$command = 'powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude/claude-usage/claude-usage-statusline.ps1"'

$settingsFile = Join-Path $claudeDir 'settings.json'
New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
$settings = [pscustomobject]@{}
if (Test-Path $settingsFile) {
    Copy-Item $settingsFile "$settingsFile.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
    $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
}

$config = [ordered]@{}
if (Test-Path $ConfigFile) { (Get-Content $ConfigFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $config[$_.Name] = $_.Value } }

# Keep an existing status line working by chaining to it.
$existing = $settings.statusLine
if ($existing -and $existing.command -and $existing.command -notlike '*claude-usage-statusline.ps1*') {
    $config['chain_command'] = $existing.command
    Write-Host "Your existing status line will keep showing: $($existing.command)"
}
$config | ConvertTo-Json | Set-Content $ConfigFile

$statusLine = [pscustomobject]@{ type = 'command'; command = $command; padding = 0 }
if ($settings.PSObject.Properties['statusLine']) { $settings.statusLine = $statusLine }
else { $settings | Add-Member -NotePropertyName statusLine -NotePropertyValue $statusLine }
[System.IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 100), (New-Object System.Text.UTF8Encoding($false)))

Write-Host ''
Write-Host 'Bridge installed. Start (or restart) Claude Code and send one message;' -ForegroundColor Green
Write-Host "usage will appear in the status line and in $DataDir\usage.json"
