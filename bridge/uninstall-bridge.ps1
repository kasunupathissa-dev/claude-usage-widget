# Removes the bridge from Claude Code's status line (restores your previous status line if there was one).
$ErrorActionPreference = 'Stop'
$DataDir = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$settingsFile = Join-Path $env:USERPROFILE '.claude\settings.json'
$config = $null
if (Test-Path (Join-Path $DataDir 'config.json')) { $config = Get-Content (Join-Path $DataDir 'config.json') -Raw | ConvertFrom-Json }
if (Test-Path $settingsFile) {
    $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
    if ($config -and $config.chain_command) {
        $settings.statusLine = [pscustomobject]@{ type = 'command'; command = $config.chain_command }
    } elseif ($settings.PSObject.Properties['statusLine']) {
        $settings.PSObject.Properties.Remove('statusLine')
    }
    [System.IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 100), (New-Object System.Text.UTF8Encoding($false)))
}
Write-Host 'Status line removed. Your data is still in' $DataDir '(delete that folder to remove everything).'
