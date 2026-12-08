# Removes everything the Claude Usage Widget setup installed.
# Run from "Installed apps" in Windows Settings, or:  powershell -ExecutionPolicy Bypass -File uninstall.ps1
$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms

$answer = [System.Windows.Forms.MessageBox]::Show(
    'Remove the Claude Usage Widget and its Claude Code status line?',
    'Uninstall Claude Usage Widget', 'YesNo', 'Question')
if ($answer -ne 'Yes') { exit 0 }

$DataDir = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'

# 1. Close the widget if it is running.
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*-File*ClaudeUsageWidget.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# 2. Put the Claude Code status line back the way it was.
$settingsFile = Join-Path $env:USERPROFILE '.claude\settings.json'
$config = $null
if (Test-Path (Join-Path $DataDir 'config.json')) { $config = Get-Content (Join-Path $DataDir 'config.json') -Raw | ConvertFrom-Json }
if (Test-Path $settingsFile) {
    $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
    if ($settings -and $settings.statusLine -and $settings.statusLine.command -like '*claude-usage-statusline.ps1*') {
        if ($config -and $config.chain_command) {
            $settings.statusLine = [pscustomobject]@{ type = 'command'; command = $config.chain_command }
        } else {
            $settings.PSObject.Properties.Remove('statusLine')
        }
        [System.IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 100), (New-Object System.Text.UTF8Encoding($false)))
    }
}

# 3. Shortcuts, "Installed apps" entry and files.
foreach ($folder in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs'))) {
    Remove-Item (Join-Path $folder 'Claude Usage Widget.lnk')
}
Unregister-ScheduledTask -TaskName 'Claude Usage Widget' -Confirm:$false
Remove-Item -Recurse -Force 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ClaudeUsageWidget'
Start-Sleep -Milliseconds 500
Remove-Item -Recurse -Force $DataDir
Remove-Item -Recurse -Force (Join-Path $env:USERPROFILE '.claude\claude-usage')

[System.Windows.Forms.MessageBox]::Show('Claude Usage Widget was removed.', 'Uninstall Claude Usage Widget', 'OK', 'Information') | Out-Null
