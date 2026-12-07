# One-time setup for the iPhone widget: creates a private (secret) GitHub Gist that the
# status line script keeps updated with your usage percentages, and prints the URL to
# paste into the iPhone widget.
#
# You need a GitHub personal access token that can ONLY write gists:
#   github.com > Settings > Developer settings > Personal access tokens > Tokens (classic)
#   > Generate new token > tick just the "gist" scope.
# The token is stored encrypted for your Windows user (DPAPI) in %LOCALAPPDATA%\ClaudeUsage.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$DataDir    = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$ConfigFile = Join-Path $DataDir 'config.json'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

$secure = Read-Host -AsSecureString 'Paste your GitHub token (gist scope only)'
$token  = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
$secure | ConvertFrom-SecureString | Set-Content (Join-Path $DataDir 'github-token.dat')

$usage = '{"schema":1,"source":"claude-code-statusline","updated_at":0,"five_hour":null,"seven_day":null}'
if (Test-Path (Join-Path $DataDir 'usage.json')) { $usage = Get-Content (Join-Path $DataDir 'usage.json') -Raw }

$body = @{ description = 'Claude usage widget data'; public = $false; files = @{ 'claude-usage.json' = @{ content = $usage } } } | ConvertTo-Json -Depth 5
$headers = @{ Authorization = "Bearer $token"; Accept = 'application/vnd.github+json'; 'User-Agent' = 'claude-usage-widget' }
$gist = Invoke-RestMethod -Method Post -Uri 'https://api.github.com/gists' -Headers $headers `
    -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json'

$config = [ordered]@{}
if (Test-Path $ConfigFile) { (Get-Content $ConfigFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $config[$_.Name] = $_.Value } }
$config['gist_id'] = $gist.id
$config | ConvertTo-Json | Set-Content $ConfigFile

$url = "https://api.github.com/gists/$($gist.id)"
Write-Host ''
Write-Host 'Done. Paste this URL into the iPhone widget (long-press the widget > Edit Widget):' -ForegroundColor Green
Write-Host "  $url" -ForegroundColor Cyan
Set-Clipboard -Value $url
Write-Host '(It is also on your clipboard.)'
