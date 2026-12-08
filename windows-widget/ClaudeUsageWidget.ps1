# Claude usage desktop widget for Windows (WPF, no build step).
# Reads %LOCALAPPDATA%\ClaudeUsage\usage.json, written by the Claude Code status line bridge.
# Drag to move. Right-click for options. Position is remembered.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$DataDir      = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$UsageFile    = Join-Path $DataDir 'usage.json'
$WidgetConfig = Join-Path $DataDir 'widget.json'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

# Only one copy at a time.
$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeUsageWidget')
if (-not $mutex.WaitOne(0)) { exit 0 }

$state = [ordered]@{ left = $null; top = $null; topmost = $true }
if (Test-Path $WidgetConfig) {
    try { (Get-Content $WidgetConfig -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $state[$_.Name] = $_.Value } } catch { }
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Claude usage" Width="260" SizeToContent="Height"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ShowInTaskbar="False" ResizeMode="NoResize" Topmost="True">
  <Border CornerRadius="14" Padding="16,14,16,12" Background="#E61F1E1D" BorderBrush="#33FFFFFF" BorderThickness="1">
    <StackPanel>
      <DockPanel Margin="0,0,0,10">
        <TextBlock Text="Claude usage" Foreground="#F5F4EF" FontSize="14" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
        <TextBlock x:Name="Updated" Text="" Foreground="#99F5F4EF" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center" FontFamily="Segoe UI"/>
      </DockPanel>

      <DockPanel>
        <TextBlock Text="Current session (5h)" Foreground="#CCF5F4EF" FontSize="12" FontFamily="Segoe UI"/>
        <TextBlock x:Name="FivePct" Text="--" Foreground="#F5F4EF" FontSize="12" FontWeight="SemiBold" HorizontalAlignment="Right" FontFamily="Segoe UI"/>
      </DockPanel>
      <Grid Height="8" Margin="0,5,0,3">
        <Border CornerRadius="4" Background="#26FFFFFF"/>
        <Border x:Name="FiveBar" CornerRadius="4" Background="#D97757" HorizontalAlignment="Left" Width="0"/>
      </Grid>
      <TextBlock x:Name="FiveReset" Text="" Foreground="#99F5F4EF" FontSize="11" Margin="0,0,0,10" FontFamily="Segoe UI"/>

      <DockPanel>
        <TextBlock Text="Weekly (7 days)" Foreground="#CCF5F4EF" FontSize="12" FontFamily="Segoe UI"/>
        <TextBlock x:Name="SevenPct" Text="--" Foreground="#F5F4EF" FontSize="12" FontWeight="SemiBold" HorizontalAlignment="Right" FontFamily="Segoe UI"/>
      </DockPanel>
      <Grid Height="8" Margin="0,5,0,3">
        <Border CornerRadius="4" Background="#26FFFFFF"/>
        <Border x:Name="SevenBar" CornerRadius="4" Background="#D97757" HorizontalAlignment="Left" Width="0"/>
      </Grid>
      <TextBlock x:Name="SevenReset" Text="" Foreground="#99F5F4EF" FontSize="11" FontFamily="Segoe UI"/>

      <TextBlock x:Name="Hint" Text="" Foreground="#E8B04B" FontSize="11" TextWrapping="Wrap" Margin="0,8,0,0" Visibility="Collapsed" FontFamily="Segoe UI"/>
    </StackPanel>
  </Border>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'Updated','FivePct','FiveBar','FiveReset','SevenPct','SevenBar','SevenReset','Hint') { $ui[$n] = $window.FindName($n) }
$BarWidth = 226  # window width minus padding and border

$window.Topmost = [bool]$state.topmost
if ($null -ne $state.left -and $null -ne $state.top) {
    $window.WindowStartupLocation = 'Manual'; $window.Left = [double]$state.left; $window.Top = [double]$state.top
} else {
    $area = [System.Windows.SystemParameters]::WorkArea
    $window.WindowStartupLocation = 'Manual'; $window.Left = $area.Right - 280; $window.Top = $area.Top + 20
}
# If the saved spot is off every screen (e.g. a second monitor was unplugged), go back to the top-right corner.
$vl = [System.Windows.SystemParameters]::VirtualScreenLeft; $vt = [System.Windows.SystemParameters]::VirtualScreenTop
$vw = [System.Windows.SystemParameters]::VirtualScreenWidth; $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
if ($window.Left -lt $vl -or $window.Top -lt $vt -or ($window.Left + 260) -gt ($vl + $vw) -or ($window.Top + 60) -gt ($vt + $vh)) {
    $area = [System.Windows.SystemParameters]::WorkArea
    $window.Left = $area.Right - 280; $window.Top = $area.Top + 20
}

function Save-State {
    $state.left = $window.Left; $state.top = $window.Top; $state.topmost = $window.Topmost
    $state | ConvertTo-Json | Set-Content $WidgetConfig
}

function Get-Brush($pct) {
    $hex = if ($pct -ge 90) { '#E5534B' } elseif ($pct -ge 70) { '#E8B04B' } else { '#D97757' }
    return [System.Windows.Media.BrushConverter]::new().ConvertFromString($hex)
}

function Format-Span([long]$seconds) {
    if ($seconds -lt 60) { return 'less than a minute' }
    $d = [math]::Floor($seconds / 86400); $h = [math]::Floor(($seconds % 86400) / 3600); $m = [math]::Floor(($seconds % 3600) / 60)
    if ($d -gt 0) { return "{0}d {1}h" -f $d, $h }
    if ($h -gt 0) { return "{0}h {1}m" -f $h, $m }
    return "{0}m" -f $m
}

function Show-Window($w, $pctBox, $bar, $resetBox, [long]$now) {
    if (-not $w -or ($w.resets_at -and [long]$w.resets_at -le $now)) {
        # No data, or the window has reset since we last heard: it's back to 0.
        $pctBox.Text = $(if ($w) { '0%' } else { '--' })
        $bar.Width = 0
        $resetBox.Text = $(if ($w) { 'Reset. Fresh window.' } else { 'No data yet' })
        return
    }
    $pct = [math]::Min(100, [math]::Max(0, [double]$w.used_percentage))
    $pctBox.Text = "{0:N0}%" -f $pct
    $bar.Width = $BarWidth * $pct / 100
    $bar.Background = Get-Brush $pct
    $resetAt = [DateTimeOffset]::FromUnixTimeSeconds([long]$w.resets_at).ToLocalTime()
    $fmt = if (([long]$w.resets_at - $now) -gt 86400) { 'ddd h:mm tt' } else { 'h:mm tt' }
    $resetBox.Text = "Resets in {0} ({1})" -f (Format-Span ([long]$w.resets_at - $now)), $resetAt.ToString($fmt)
}

function Update-View {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $data = $null
    if (Test-Path $UsageFile) { try { $data = Get-Content $UsageFile -Raw | ConvertFrom-Json } catch { } }

    Show-Window $data.five_hour  $ui.FivePct  $ui.FiveBar  $ui.FiveReset  $now
    Show-Window $data.seven_day  $ui.SevenPct $ui.SevenBar $ui.SevenReset $now

    if (-not $data) {
        $ui.Updated.Text = ''
        $ui.Hint.Text = 'Install the bridge, then send a message in Claude Code to load your usage.'
        $ui.Hint.Visibility = 'Visible'
        return
    }
    $age = $now - [long]$data.updated_at
    $ui.Updated.Text = if ($age -lt 60) { 'just now' } else { (Format-Span $age) + ' ago' }
    if ($age -gt 3600) {
        $ui.Hint.Text = 'Numbers update when Claude Code replies. Chat use on claude.ai counts too, but only shows here after your next Claude Code message.'
        $ui.Hint.Visibility = 'Visible'
    } else {
        $ui.Hint.Visibility = 'Collapsed'
    }
}

# Drag to move.
$window.Add_MouseLeftButtonDown({ try { $window.DragMove(); Save-State } catch { } })

# Right-click menu.
$menu = New-Object System.Windows.Controls.ContextMenu
function Add-Item($header, $action) { $i = New-Object System.Windows.Controls.MenuItem; $i.Header = $header; $i.Add_Click($action); [void]$menu.Items.Add($i); return $i }
$topItem = Add-Item 'Always on top' { $window.Topmost = -not $window.Topmost; $topItem.IsChecked = $window.Topmost; Save-State }
$topItem.IsCheckable = $true; $topItem.IsChecked = $window.Topmost
Add-Item 'Refresh now' { Update-View } | Out-Null
Add-Item 'Open usage page on claude.ai' { Start-Process 'https://claude.ai/settings/usage' } | Out-Null
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
Add-Item 'Close widget' { Save-State; $window.Close() } | Out-Null
$window.ContextMenu = $menu

# Refresh on file change and on a timer (also keeps "resets in" countdowns ticking).
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(15)
$timer.Add_Tick({ Update-View })
$timer.Start()

Update-View
[void]$window.ShowDialog()
$mutex.ReleaseMutex()
