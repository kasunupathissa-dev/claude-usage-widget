# Removes the widget's startup and Start menu shortcuts and its files.
foreach ($folder in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs'))) {
    Remove-Item -ErrorAction SilentlyContinue (Join-Path $folder 'Claude Usage Widget.lnk')
}
Unregister-ScheduledTask -TaskName 'Claude Usage Widget' -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -Recurse -ErrorAction SilentlyContinue (Join-Path $env:LOCALAPPDATA 'ClaudeUsage\widget')
Write-Host 'Widget removed. Close it with right-click > Close widget if it is still on screen.'
