# Installs the Claude usage desktop widget and starts it at sign-in.
# Run from this folder:  powershell -ExecutionPolicy Bypass -File .\install-widget.ps1
# -AutoRefresh turns on the unofficial auto-refresh (reads your Claude Code login to check usage every 5 minutes).
param([switch]$AutoRefresh)
$ErrorActionPreference = 'Stop'
$Dir = Join-Path $env:LOCALAPPDATA 'ClaudeUsage\widget'
$WidgetConfig = Join-Path $env:LOCALAPPDATA 'ClaudeUsage\widget.json'
if ($AutoRefresh) {
    $cfg = [ordered]@{}
    if (Test-Path $WidgetConfig) { try { (Get-Content $WidgetConfig -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } } catch { } }
    $cfg['auto_refresh'] = $true
    $cfg | ConvertTo-Json | Set-Content $WidgetConfig
}
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
Copy-Item -Force (Join-Path $PSScriptRoot 'ClaudeUsageWidget.ps1') $Dir

$target = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$psArgs  = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Dir\ClaudeUsageWidget.ps1`""

$shell = New-Object -ComObject WScript.Shell
foreach ($folder in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs'))) {
    $lnk = $shell.CreateShortcut((Join-Path $folder 'Claude Usage Widget.lnk'))
    $lnk.TargetPath = $target
    $lnk.Arguments = $psArgs
    $lnk.WorkingDirectory = $Dir
    $lnk.WindowStyle = 7   # minimized
    $lnk.Description = 'Claude usage desktop widget'
    $lnk.Save()
}

# Backup launcher: a per-user scheduled task at sign-in (no admin needed). The Startup-folder
# shortcut can be skipped or disabled by Windows; the widget only ever runs one copy.
try {
    $action   = New-ScheduledTaskAction -Execute $target -Argument $psArgs -WorkingDirectory $Dir
    $trigger  = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $trigger.Delay = 'PT15S'
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'Claude Usage Widget' -Action $action -Trigger $trigger -Settings $settings `
        -Principal $principal -Description 'Starts the Claude usage desktop widget at sign-in' -Force | Out-Null
} catch {
    Write-Host "Could not add the sign-in task ($($_.Exception.Message)); the Startup shortcut still starts the widget."
}

Start-Process -FilePath $target -ArgumentList $psArgs -WindowStyle Hidden
Write-Host 'Widget installed and started. It also starts when you sign in, and is in the Start menu as "Claude Usage Widget".' -ForegroundColor Green
