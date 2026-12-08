# Claude usage desktop widget for Windows (WPF, no build step).
# Reads %LOCALAPPDATA%\ClaudeUsage\usage.json, written by the Claude Code status line bridge.
# Drag to move. Right-click for options. Position is remembered.
# Lives in the notification area (tray): "Hide" keeps it running there, "Exit" quits.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing

$DataDir      = Join-Path $env:LOCALAPPDATA 'ClaudeUsage'
$UsageFile    = Join-Path $DataDir 'usage.json'
$WidgetConfig = Join-Path $DataDir 'widget.json'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

# Only one copy at a time. Opening it again (Start menu, sign-in) asks the running copy to show itself.
$showSignal = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', 'Local\ClaudeUsageWidget.Show')
$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeUsageWidget')
$owned = $false
try { $owned = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) { [void]$showSignal.Set(); exit 0 }

$state = [ordered]@{ left = $null; top = $null; topmost = $true; auto_refresh = $false }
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
    $state.auto_refresh = [bool]$state.auto_refresh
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
    if (-not $w.resets_at) { $resetBox.Text = ''; return }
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
        $ui.Hint.Text = $(if ($script:autoHint) { $script:autoHint } else { 'Install the bridge, then send a message in Claude Code to load your usage.' })
        $ui.Hint.Visibility = 'Visible'
        return
    }
    $age = $now - [long]$data.updated_at
    $ui.Updated.Text = if ($age -lt 60) { 'just now' } else { (Format-Span $age) + ' ago' }
    if ($script:autoHint) {
        $ui.Hint.Text = $script:autoHint
        $ui.Hint.Visibility = 'Visible'
    } elseif ($state.auto_refresh) {
        $ui.Hint.Visibility = 'Collapsed'
    } elseif ($age -gt 3600) {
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
Add-Item 'Refresh now' { $script:nextFetch = 0; Update-View }  # auto-refresh still waits 5 minutes between requests | Out-Null
$autoItem = Add-Item 'Auto-refresh (unofficial)' {
    $state.auto_refresh = -not [bool]$state.auto_refresh
    $autoItem.IsChecked = [bool]$state.auto_refresh
    $script:autoHint = $null; $script:nextFetch = 0; $script:backoff = 300
    Save-State; Update-View
}
$autoItem.IsCheckable = $true; $autoItem.IsChecked = [bool]$state.auto_refresh
$autoItem.ToolTip = 'Unofficial: reads your Claude login on this PC to check your usage every 5 minutes. May stop working.'
Add-Item 'Open usage page on claude.ai' { Start-Process 'https://claude.ai/settings/usage' } | Out-Null
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
Add-Item 'Hide widget (click the tray icon to show it)' { Hide-Widget } | Out-Null
Add-Item 'Exit' { Exit-Widget } | Out-Null
$window.ContextMenu = $menu

function Show-Widget {
    $window.Show()
    if ($window.WindowState -eq 'Minimized') { $window.WindowState = 'Normal' }
    [void]$window.Activate()
    Update-View
}
function Hide-Widget { Save-State; $window.Hide() }
$script:exiting = $false
function Exit-Widget {
    $script:exiting = $true
    Save-State
    $tray.Visible = $false; $tray.Dispose()
    $window.Dispatcher.InvokeShutdown()
}

# Tray icon (notification area): click to show or hide; right-click for more.
$bmp = New-Object System.Drawing.Bitmap 32, 32
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0x1F, 0x1E, 0x1D))), 1, 1, 30, 30)
$pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(0xD9, 0x77, 0x57)), 5
$g.DrawArc($pen, 7, 7, 18, 18, 150, 200)
$g.Dispose()
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
$tray.Text = 'Claude usage'
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$trayMenu.Items.Add('Show widget', $null, { Show-Widget })
[void]$trayMenu.Items.Add('Hide widget', $null, { Hide-Widget })
[void]$trayMenu.Items.Add('Open usage page on claude.ai', $null, { Start-Process 'https://claude.ai/settings/usage' })
[void]$trayMenu.Items.Add('-')
[void]$trayMenu.Items.Add('Exit', $null, { Exit-Widget })
$tray.ContextMenuStrip = $trayMenu
$tray.Add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { if ($window.IsVisible) { Hide-Widget } else { Show-Widget } } })
$tray.Visible = $true

# Refresh on a timer (also keeps "resets in" countdowns ticking).
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(15)
$timer.Add_Tick({ Update-View })
$timer.Start()

# ---- Optional auto-refresh (unofficial) --------------------------------------------------
# When switched on, asks Claude's servers for your usage every 5 minutes (never more often),
# using the login Claude Code saved on this PC. Read-only: the token is read fresh from
# ~/.claude/.credentials.json for each request, is never refreshed, stored, logged or sent
# anywhere except that one request to api.anthropic.com. Errors back off up to 60 minutes.
Add-Type -AssemblyName System.Net.Http
$script:http = New-Object System.Net.Http.HttpClient
$script:http.Timeout = [TimeSpan]::FromSeconds(20)
$script:nextFetch = 0; $script:lastFetch = 0; $script:backoff = 300; $script:pending = $null; $script:reading = $null; $script:autoHint = $null
$CredFile = Join-Path $env:USERPROFILE '.claude\.credentials.json'

function Fail-Fetch($hint) {
    $script:backoff = [math]::Min(3600, $script:backoff * 2)
    $script:nextFetch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $script:backoff
    $script:autoHint = $hint
    Update-View
}

function Save-Fetched($json) {
    $r = $json | ConvertFrom-Json
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    function To-Window($w) {
        if (-not $w -or $null -eq $w.utilization) { return $null }
        $reset = 0
        if ($w.resets_at) { $reset = [DateTimeOffset]::Parse([string]$w.resets_at, [Globalization.CultureInfo]::InvariantCulture).ToUnixTimeSeconds() }
        return [ordered]@{ used_percentage = [double]$w.utilization; resets_at = [long]$reset; seen_at = $now }
    }
    $snapshot = [ordered]@{ schema = 1; source = 'oauth'; updated_at = $now; five_hour = (To-Window $r.five_hour); seven_day = (To-Window $r.seven_day) }
    $tmp = "$UsageFile.tmp"
    [System.IO.File]::WriteAllText($tmp, ($snapshot | ConvertTo-Json -Depth 5 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -Force $tmp $UsageFile
}

function Step-AutoRefresh {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($script:reading) {
        if (-not $script:reading.IsCompleted) { return }
        $t = $script:reading; $script:reading = $null
        try { Save-Fetched $t.Result; $script:backoff = 300; $script:nextFetch = $now + 300; $script:autoHint = $null; Update-View }
        catch { Fail-Fetch 'Auto-refresh: could not read the reply. Trying again later.' }
        return
    }
    if ($script:pending) {
        if (-not $script:pending.IsCompleted) { return }
        $t = $script:pending; $script:pending = $null
        if ($t.IsFaulted -or $t.IsCanceled) { Fail-Fetch 'Auto-refresh: no connection. Showing the last numbers.'; return }
        $resp = $t.Result
        $code = [int]$resp.StatusCode
        if ($code -eq 200) { $script:reading = $resp.Content.ReadAsStringAsync(); return }
        $resp.Dispose()
        if ($code -eq 401 -or $code -eq 403) { Fail-Fetch 'Auto-refresh: sign in again by running claude in a terminal.' }
        elseif ($code -eq 429) { Fail-Fetch 'Auto-refresh: Claude asked us to slow down. Trying again later.' }
        else { Fail-Fetch "Auto-refresh stopped working (error $code). Showing the last numbers." }
        return
    }
    if (-not $state.auto_refresh -or $now -lt $script:nextFetch -or ($now - $script:lastFetch) -lt 300) { return }
    $script:nextFetch = $now + 300; $script:lastFetch = $now
    $cred = $null
    try { $cred = (Get-Content $CredFile -Raw | ConvertFrom-Json).claudeAiOauth } catch { }
    if (-not $cred -or -not $cred.accessToken) { Fail-Fetch 'Auto-refresh: no Claude Code login found. Run claude in a terminal and sign in.'; return }
    if ($cred.expiresAt -and [long]$cred.expiresAt -le ($now * 1000)) { $script:autoHint = 'Auto-refresh: login expired. Run claude in a terminal to renew it.'; Update-View; return }
    $req = New-Object System.Net.Http.HttpRequestMessage ([System.Net.Http.HttpMethod]::Get), 'https://api.anthropic.com/api/oauth/usage'
    $req.Headers.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue 'Bearer', $cred.accessToken
    [void]$req.Headers.TryAddWithoutValidation('anthropic-beta', 'oauth-2025-04-20')
    [void]$req.Headers.TryAddWithoutValidation('User-Agent', 'claude-usage-widget')
    $cred = $null
    $script:pending = $script:http.SendAsync($req)
}

$autoTimer = New-Object System.Windows.Threading.DispatcherTimer
$autoTimer.Interval = [TimeSpan]::FromSeconds(2)
$autoTimer.Add_Tick({ try { Step-AutoRefresh } catch { Fail-Fetch 'Auto-refresh hit an error. Trying again later.' } })
$autoTimer.Start()

# Another launch asked us to show ourselves.
$signalTimer = New-Object System.Windows.Threading.DispatcherTimer
$signalTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$signalTimer.Add_Tick({ if ($showSignal.WaitOne(0)) { Show-Widget } })
$signalTimer.Start()

# Alt+F4 hides instead of quitting; use Exit to quit.
$window.Add_Closing({ param($s, $e) if (-not $script:exiting) { $e.Cancel = $true; Hide-Widget } })

Update-View
$window.Show()
[System.Windows.Threading.Dispatcher]::Run()
try { $mutex.ReleaseMutex() } catch { }
