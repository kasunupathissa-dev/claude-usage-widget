# Feeds the bridge a fake Claude Code status line update, so you can check the widgets
# without waiting for Claude Code. Real numbers overwrite these on your next Claude Code reply.
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$fake = @{
    model = @{ display_name = 'Test' }
    rate_limits = @{
        five_hour = @{ used_percentage = 42; resets_at = $now + 2 * 3600 }
        seven_day = @{ used_percentage = 77; resets_at = $now + 3 * 86400 }
    }
} | ConvertTo-Json -Depth 5
$fake | powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'claude-usage-statusline.ps1')
Write-Host "Wrote $env:LOCALAPPDATA\ClaudeUsage\usage.json"
