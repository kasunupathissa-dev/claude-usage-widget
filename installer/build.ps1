# Builds dist\ClaudeUsageWidgetSetup.exe: a single-file setup wizard for the Windows widget.
# Needs nothing but Windows (uses the .NET Framework C# compiler that ships with it).
#   powershell -ExecutionPolicy Bypass -File .\build.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root 'dist'
$obj  = Join-Path $PSScriptRoot 'obj'
New-Item -ItemType Directory -Force -Path $dist, $obj | Out-Null

# ---- app icon: a dark rounded tile with an orange usage gauge (PNG inside an .ico) ----
$icon = Join-Path $obj 'app.ico'
$bmp = New-Object System.Drawing.Bitmap 256, 256
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$r = 56; $s = 240; $o = 8
$path.AddArc($o, $o, $r, $r, 180, 90); $path.AddArc($o + $s - $r, $o, $r, $r, 270, 90)
$path.AddArc($o + $s - $r, $o + $s - $r, $r, $r, 0, 90); $path.AddArc($o, $o + $s - $r, $r, $r, 90, 90); $path.CloseFigure()
$g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0x1F, 0x1E, 0x1D))), $path)
$track = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(60, 255, 255, 255)), 26
$arc   = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(0xD9, 0x77, 0x57)), 26
$track.StartCap = $track.EndCap = $arc.StartCap = $arc.EndCap = 'Round'
$g.DrawArc($track, 52, 58, 152, 152, 150, 240)
$g.DrawArc($arc,   52, 58, 152, 152, 150, 160)
$g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0xF5, 0xF4, 0xEF))), 114, 120, 28, 28)
$g.Dispose()
$ms = New-Object System.IO.MemoryStream
$bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
$png = $ms.ToArray()
$bw = New-Object System.IO.BinaryWriter ([System.IO.File]::Create($icon))
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]1)                 # header: icon, 1 image
$bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([byte]0)   # 256x256, no palette
$bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$png.Length); $bw.Write([uint32]22)
$bw.Write($png); $bw.Close()

# ---- compile, embedding the scripts the wizard installs ----
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }

$resources = @(
    "$root\bridge\claude-usage-statusline.ps1",
    "$root\bridge\install-bridge.ps1",
    "$root\bridge\upload-gist.ps1",
    "$root\windows-widget\ClaudeUsageWidget.ps1",
    "$root\windows-widget\install-widget.ps1",
    "$PSScriptRoot\uninstall.ps1"
) | ForEach-Object { "/resource:`"$_`",$(Split-Path $_ -Leaf)" }

$out = Join-Path $dist 'ClaudeUsageWidgetSetup.exe'
& $csc /nologo /target:winexe /optimize+ /platform:anycpu "/out:$out" "/win32icon:$icon" `
    /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    @resources (Join-Path $PSScriptRoot 'Setup.cs')
if ($LASTEXITCODE -ne 0) { throw "Compile failed" }
Write-Host "Built $out" -ForegroundColor Green
