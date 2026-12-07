# Pushes %LOCALAPPDATA%\ClaudeUsage\usage.json to your private Gist so the iPhone widget can read it.
# Started in the background by claude-usage-statusline.ps1. Safe to run by hand to test.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$DataDir   = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$config    = Get-Content (Join-Path $DataDir 'config.json') -Raw | ConvertFrom-Json
$usage     = Get-Content (Join-Path $DataDir 'usage.json') -Raw
$secure    = Get-Content (Join-Path $DataDir 'github-token.dat') -Raw | ConvertTo-SecureString
$token     = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))

$body = @{ files = @{ 'claude-usage.json' = @{ content = $usage } } } | ConvertTo-Json -Depth 5
$headers = @{ Authorization = "Bearer $token"; Accept = 'application/vnd.github+json'; 'User-Agent' = 'claude-usage-widget' }
try {
    Invoke-RestMethod -Method Patch -Uri "https://api.github.com/gists/$($config.gist_id)" -Headers $headers `
        -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' | Out-Null
    Set-Content -Path (Join-Path $DataDir 'last-upload-result.txt') -Value "ok $(Get-Date -Format o)"
} catch {
    Set-Content -Path (Join-Path $DataDir 'last-upload-result.txt') -Value "error $(Get-Date -Format o): $($_.Exception.Message)"
    exit 1
}
