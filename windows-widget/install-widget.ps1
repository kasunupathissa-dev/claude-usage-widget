# Installs the Claude usage desktop widget and starts it at sign-in.
# Run from this folder:  powershell -ExecutionPolicy Bypass -File .\install-widget.ps1
$ErrorActionPreference = 'Stop'
$Dir = Join-Path $env:LOCALAPPDATA 'ClaudeUsage\widget'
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

Start-Process -FilePath $target -ArgumentList $psArgs -WindowStyle Hidden
Write-Host 'Widget installed and started. It also starts when you sign in, and is in the Start menu as "Claude Usage Widget".' -ForegroundColor Green
