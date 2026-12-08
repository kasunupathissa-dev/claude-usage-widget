// Claude Usage Widget setup wizard.
// A small WinForms wizard that unpacks the bridge and widget scripts and runs their installers.
// Build with build.ps1 (uses the C# compiler that ships with Windows, no extra tools needed).
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Claude Usage Widget Setup")]
[assembly: AssemblyProduct("Claude Usage Widget")]
[assembly: AssemblyVersion("1.0.6.0")]
[assembly: AssemblyFileVersion("1.0.6.0")]

static class Program
{
    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new Wizard());
    }
}

class Wizard : Form
{
    const string Version = "1.0.6";
    const string DocsUrl = "https://code.claude.com/docs";
    static readonly Color Accent = Color.FromArgb(0xD9, 0x77, 0x57);
    const string NL = "\r\n";

    // Embedded resource name -> path inside the temp folder (same layout as the source repo).
    static readonly string[,] Payload = {
        { "claude-usage-statusline.ps1", @"bridge\claude-usage-statusline.ps1" },
        { "install-bridge.ps1",          @"bridge\install-bridge.ps1" },
        { "upload-gist.ps1",             @"bridge\upload-gist.ps1" },
        { "ClaudeUsageWidget.ps1",       @"windows-widget\ClaudeUsageWidget.ps1" },
        { "install-widget.ps1",          @"windows-widget\install-widget.ps1" },
        { "uninstall.ps1",               @"uninstall.ps1" },
    };

    Panel[] pages;
    int page;
    Label title, subtitle;
    Button back, next, cancel;
    CheckBox startup, launch, autoRefresh;
    ProgressBar progress;
    TextBox log;
    Label finishText;
    bool installed, failed;

    public Wizard()
    {
        Text = "Claude Usage Widget Setup";
        ClientSize = new Size(560, 470);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        Font = new Font("Segoe UI", 9.5f);
        BackColor = Color.White;
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        // Header
        var header = new Panel { Dock = DockStyle.Top, Height = 72, BackColor = Color.FromArgb(0x1F, 0x1E, 0x1D) };
        var stripe = new Panel { Dock = DockStyle.Bottom, Height = 3, BackColor = Accent };
        title = new Label { Left = 24, Top = 14, AutoSize = true, ForeColor = Color.FromArgb(0xF5, 0xF4, 0xEF), Font = new Font("Segoe UI Semibold", 13f) };
        subtitle = new Label { Left = 25, Top = 42, AutoSize = true, ForeColor = Color.FromArgb(0xB0, 0xAE, 0xA8) };
        header.Controls.AddRange(new Control[] { title, subtitle, stripe });

        // Footer
        var footer = new Panel { Dock = DockStyle.Bottom, Height = 56, BackColor = Color.FromArgb(0xF4, 0xF3, 0xEE) };
        back = new Button { Text = "< Back", Size = new Size(88, 30), Location = new Point(262, 13) };
        next = new Button { Text = "Next >", Size = new Size(88, 30), Location = new Point(356, 13) };
        cancel = new Button { Text = "Cancel", Size = new Size(88, 30), Location = new Point(456, 13) };
        back.Click += delegate { GoTo(page - 1); };
        next.Click += delegate { OnNext(); };
        cancel.Click += delegate { Close(); };
        footer.Controls.AddRange(new Control[] { back, next, cancel });
        AcceptButton = next;

        pages = new[] { WelcomePage(), OptionsPage(), ClaudePage(), InstallPage(), FinishPage() };
        foreach (var p in pages) { p.Dock = DockStyle.Fill; p.Visible = false; Controls.Add(p); }
        Controls.Add(footer);
        Controls.Add(header);
        GoTo(0);
    }

    // Is the Claude Code terminal program (the `claude` command) installed?
    static bool HasClaudeCli() { return FindClaudeCli() != null; }

    static string FindClaudeCli()
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        string native = Path.Combine(home, @".local\bin\claude.exe");
        if (File.Exists(native)) return native;
        string npm = Path.Combine(appData, @"npm\claude.cmd");
        if (File.Exists(npm)) return npm;
        foreach (string dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';'))
        {
            try
            {
                string d = dir.Trim();
                if (d.Length == 0) continue;
                foreach (string n in new[] { "claude.exe", "claude.cmd" })
                    if (File.Exists(Path.Combine(d, n))) return Path.Combine(d, n);
            }
            catch { }
        }
        return null;
    }

    // Signed in = Claude Code saved a claude.ai login. Only checks that it exists; never reads the token.
    static bool IsSignedIn()
    {
        try
        {
            string f = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @".claude\.credentials.json");
            return File.Exists(f) && File.ReadAllText(f).Contains("\"claudeAiOauth\"");
        }
        catch { return false; }
    }

    static void RunVisiblePowerShell(string script)
    {
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        string encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
        Process.Start(new ProcessStartInfo(ps, "-NoProfile -NoExit -ExecutionPolicy Bypass -EncodedCommand " + encoded) { UseShellExecute = true });
    }

    const string InstallCommand = "irm https://claude.ai/install.ps1 | iex";
    const string AddToPath =
        "$b = Join-Path $env:USERPROFILE '.local\\bin'; $p = [Environment]::GetEnvironmentVariable('Path', 'User'); " +
        "if (($p -split ';') -notcontains $b) { [Environment]::SetEnvironmentVariable('Path', ($p.TrimEnd(';') + ';' + $b), 'User'); " +
        "Write-Host 'Added Claude Code to your PATH.' }";

    Label claudeStatus;
    Button installCli, signIn, checkAgain;

    Panel ClaudePage()
    {
        var p = NewPage();
        claudeStatus = Para("", 16, 44);
        claudeStatus.Font = new Font("Segoe UI Semibold", 10f);
        p.Controls.Add(claudeStatus);

        installCli = new Button { Text = "Install Claude Code", Left = 28, Top = 66, Width = 180, Height = 30 };
        installCli.Click += delegate
        {
            var ok = MessageBox.Show(this,
                "This opens a PowerShell window and runs Claude Code's official installer:" + NL + NL +
                "    " + InstallCommand + NL + NL +
                "Then it adds Claude Code's folder (%USERPROFILE%\\.local\\bin) to your PATH if it is missing." + NL + NL +
                "Continue?", "Install Claude Code", MessageBoxButtons.OKCancel, MessageBoxIcon.Question);
            if (ok != DialogResult.OK) return;
            RunVisiblePowerShell(InstallCommand + "; " + AddToPath + "; Write-Host ''; Write-Host 'Done. Close this window and click Check again in the setup.'");
        };
        p.Controls.Add(installCli);

        signIn = new Button { Text = "Sign in to Claude", Left = 216, Top = 66, Width = 160, Height = 30 };
        signIn.Click += delegate
        {
            string cli = FindClaudeCli();
            if (cli == null) { RefreshClaudeStatus(); return; }
            RunVisiblePowerShell("Write-Host 'Sign in with your Claude account when Claude Code asks (a browser window opens).'; " +
                "Write-Host 'Then send hi, wait for the reply, and type /exit.'; Write-Host ''; & '" + cli.Replace("'", "''") + "'");
        };
        p.Controls.Add(signIn);

        checkAgain = new Button { Text = "Check again", Left = 384, Top = 66, Width = 120, Height = 30 };
        checkAgain.Click += delegate { RefreshClaudeStatus(); };
        p.Controls.Add(checkAgain);

        p.Controls.Add(Para(
            "The widget gets its numbers from Claude Code, so it needs Claude Code installed and signed in to your Claude account." + NL + NL +
            "Sign in to Claude opens a terminal running claude. Sign in there with your Claude account (Claude Code opens your " +
            "browser for this), send \"hi\", wait for the reply, then type /exit and come back here and click Check again." + NL + NL +
            "Setup never sees your password or login. You can also skip this and do it later.",
            110, 130));
        return p;
    }

    void RefreshClaudeStatus()
    {
        bool cli = HasClaudeCli(), signedIn = IsSignedIn();
        installCli.Visible = !cli;
        signIn.Enabled = cli;
        if (cli && signedIn)
        {
            claudeStatus.Text = "\u2714  Claude Code is installed and signed in.";
            claudeStatus.ForeColor = Color.FromArgb(0x2E, 0x7D, 0x32);
        }
        else if (cli)
        {
            claudeStatus.Text = "Claude Code is installed but not signed in yet.";
            claudeStatus.ForeColor = Color.FromArgb(0xB2, 0x6A, 0x00);
        }
        else
        {
            claudeStatus.Text = "Claude Code is not installed yet.";
            claudeStatus.ForeColor = Color.FromArgb(0xB2, 0x6A, 0x00);
        }
        if (page == 2) next.Text = (cli && signedIn) ? "Install" : "Skip and install";
    }


    Panel NewPage() { return new Panel { Padding = new Padding(28, 20, 28, 10) }; }

    Label Para(string text, int top, int height)
    {
        return new Label { Text = text, Left = 28, Top = top, Width = 504, Height = height };
    }

    Panel WelcomePage()
    {
        var p = NewPage();
        p.Controls.Add(Para(
            "This installs a small desktop widget that shows how much of your Claude usage limit " +
            "you have used: the current session (5 hours), the weekly limit, and when each one resets." + NL + NL +
            "Where the numbers come from: the Claude Code terminal program (the \"claude\" command). " +
            "Each time it replies, it reports your usage and the widget updates. The Claude desktop app " +
            "and claude.ai do not send numbers to the widget, but what you use there is included the " +
            "next time the terminal program replies." + NL + NL +
            "It only reads your Claude login if you turn on the optional auto-refresh on the next page.",
            16, 200));

        var note = Para("Unofficial community tool. Not made by Anthropic.", 240, 22);
        note.ForeColor = Color.Gray;
        p.Controls.Add(note);
        return p;
    }

    Panel OptionsPage()
    {
        var p = NewPage();
        bool hasCli = HasClaudeCli();
        var req = Para(hasCli
            ? "\u2714  The Claude Code terminal program (claude) was found on this PC."
            : "\u26A0  The Claude Code terminal program (claude) was not found on this PC. The widget " +
              "needs it for its numbers. You can install the widget now and install Claude Code afterwards from:",
            16, hasCli ? 24 : 54);
        req.ForeColor = hasCli ? Color.FromArgb(0x2E, 0x7D, 0x32) : Color.FromArgb(0xB2, 0x6A, 0x00);
        p.Controls.Add(req);

        int y = hasCli ? 50 : 72;
        if (!hasCli)
        {
            var link = new LinkLabel { Text = DocsUrl, Left = 28, Top = y, AutoSize = true };
            link.LinkClicked += delegate { try { Process.Start(DocsUrl); } catch { } };
            p.Controls.Add(link);
            y += 30;
        }
        startup = new CheckBox { Text = "Start the widget automatically when I sign in to Windows", Left = 30, Top = y, Width = 500, Checked = true };
        launch = new CheckBox { Text = "Open the widget when setup finishes", Left = 30, Top = y + 28, Width = 500, Checked = true };
        autoRefresh = new CheckBox { Text = "Auto-refresh my usage every 5 minutes (unofficial)", Left = 30, Top = y + 56, Width = 500, Checked = false };
        p.Controls.Add(autoRefresh);
        var warn = new Label { Text = "Unofficial: reads your Claude login on this PC to check usage every 5 minutes; may stop working. " +
            "Without it, numbers update only when the claude terminal program replies.", Left = 48, Top = y + 80, Width = 484, Height = 34, ForeColor = Color.Gray };
        p.Controls.Add(warn);
        p.Controls.Add(startup);
        p.Controls.Add(launch);
        p.Controls.Add(Para(
            "No administrator rights needed. Installs for your Windows account only, to:" + NL + "    " +
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ClaudeUsage") + NL +
            "Adds a status line to Claude Code's settings (backed up first; an existing status line keeps working).",
            y + 124, 80));
        return p;
    }

    Panel InstallPage()
    {
        var p = NewPage();
        progress = new ProgressBar { Left = 28, Top = 20, Width = 504, Height = 20, Style = ProgressBarStyle.Continuous, Maximum = 6 };
        log = new TextBox { Left = 28, Top = 52, Width = 504, Height = 200, Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, BackColor = Color.FromArgb(0xFA, 0xFA, 0xF8), Font = new Font("Consolas", 8.5f) };
        p.Controls.Add(progress);
        p.Controls.Add(log);
        return p;
    }

    Panel FinishPage()
    {
        var p = NewPage();
        finishText = Para("", 16, 250);
        p.Controls.Add(finishText);
        return p;
    }

    void GoTo(int index)
    {
        if (index < 0 || index >= pages.Length) return;
        page = index;
        for (int i = 0; i < pages.Length; i++) pages[i].Visible = i == index;
        string[] titles = { "Welcome", "Options", "Claude Code", "Installing", failed ? "Setup did not finish" : "All set" };
        string[] subs = {
            "Claude Usage Widget " + Version + " for Windows",
            "Startup and install location",
            "Install and sign in",
            "Please wait while the widget is installed...",
            failed ? "Something went wrong. Details are below." : "The widget is installed."
        };
        title.Text = titles[index];
        subtitle.Text = subs[index];
        back.Enabled = index == 1 || index == 2;
        next.Text = index == 4 ? "Finish" : "Next >";
        next.Enabled = index != 3;
        cancel.Enabled = index < 3;
        if (index == 2) RefreshClaudeStatus();
        if (index == 3) BeginInstall();
    }

    void OnNext()
    {
        if (page == 4) { Close(); return; }
        GoTo(page + 1);
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (page == 3 && !installed && !failed) e.Cancel = true; // don't close mid-install
        base.OnFormClosing(e);
    }

    void Log(string s)
    {
        if (InvokeRequired) { BeginInvoke(new Action<string>(Log), s); return; }
        log.AppendText(s + NL);
    }

    void Step()
    {
        if (InvokeRequired) { BeginInvoke(new Action(Step)); return; }
        if (progress.Value < progress.Maximum) progress.Value++;
    }

    void BeginInstall()
    {
        bool atStartup = startup.Checked, openNow = launch.Checked, auto = autoRefresh.Checked;
        var t = new Thread(() =>
        {
            string tmp = Path.Combine(Path.GetTempPath(), "ClaudeUsageSetup-" + Guid.NewGuid().ToString("N"));
            try
            {
                Install(tmp, atStartup, openNow, auto);
                installed = true;
            }
            catch (Exception ex)
            {
                failed = true;
                Log("ERROR: " + ex.Message);
            }
            finally
            {
                try { Directory.Delete(tmp, true); } catch { }
            }
            BeginInvoke(new Action(Finished));
        });
        t.IsBackground = true;
        t.Start();
    }

    const string StopWidget = "-Command \"Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*-File*ClaudeUsageWidget.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }\"";

    void Install(string tmp, bool atStartup, bool openNow, bool auto)
    {
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string dataDir = Path.Combine(local, "ClaudeUsage");

        Log("Unpacking files...");
        var asm = Assembly.GetExecutingAssembly();
        for (int i = 0; i < Payload.GetLength(0); i++)
        {
            string dest = Path.Combine(tmp, Payload[i, 1]);
            Directory.CreateDirectory(Path.GetDirectoryName(dest));
            using (var s = asm.GetManifestResourceStream(Payload[i, 0]))
            using (var f = File.Create(dest))
            {
                if (s == null) throw new Exception("Missing embedded file " + Payload[i, 0]);
                s.CopyTo(f);
            }
        }
        Step();

        Log("Closing the widget if it is already running...");
        RunPs(StopWidget, false);
        Step();

        Log("Adding the usage bridge to Claude Code's status line...");
        RunPs("-File \"" + Path.Combine(tmp, @"bridge\install-bridge.ps1") + "\"", true);
        Step();

        Log("Installing the desktop widget...");
        RunPs("-File \"" + Path.Combine(tmp, @"windows-widget\install-widget.ps1") + "\"" + (auto ? " -AutoRefresh" : ""), true);
        if (auto) Log("Auto-refresh is on (unofficial).");
        string startupLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "Claude Usage Widget.lnk");
        if (!atStartup)
        {
            if (File.Exists(startupLnk)) File.Delete(startupLnk);
            RunPs("-Command \"Unregister-ScheduledTask -TaskName 'Claude Usage Widget' -Confirm:$false -ErrorAction SilentlyContinue\"", false);
            Log("Not starting at sign-in (as chosen).");
        }
        Step();

        if (!openNow)
        {
            Thread.Sleep(1500);
            RunPs(StopWidget, false);
        }

        Log("Registering uninstaller in Windows Settings > Apps...");
        string uninstaller = Path.Combine(dataDir, "uninstall.ps1");
        File.Copy(Path.Combine(tmp, "uninstall.ps1"), uninstaller, true);
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        using (var key = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\ClaudeUsageWidget"))
        {
            key.SetValue("DisplayName", "Claude Usage Widget");
            key.SetValue("DisplayVersion", Version);
            key.SetValue("Publisher", "Community (unofficial)");
            key.SetValue("InstallLocation", dataDir);
            key.SetValue("DisplayIcon", ps);
            key.SetValue("UninstallString", "\"" + ps + "\" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + uninstaller + "\"");
            key.SetValue("NoModify", 1, RegistryValueKind.DWord);
            key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            key.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"));
        }
        Step();
        Log("Done.");
        Step();
    }

    void RunPs(string args, bool mustSucceed)
    {
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        var psi = new ProcessStartInfo(ps, "-NoProfile -ExecutionPolicy Bypass " + args)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
        };
        using (var p = Process.Start(psi))
        {
            p.OutputDataReceived += (s, e) => { if (!string.IsNullOrWhiteSpace(e.Data)) Log("  " + e.Data); };
            p.ErrorDataReceived += (s, e) => { if (!string.IsNullOrWhiteSpace(e.Data)) Log("  ! " + e.Data); };
            p.BeginOutputReadLine();
            p.BeginErrorReadLine();
            p.WaitForExit();
            if (mustSucceed && p.ExitCode != 0) throw new Exception("A setup step failed (exit code " + p.ExitCode + ").");
        }
    }

    void Finished()
    {
        if (failed)
        {
            finishText.Text = "Setup could not finish. Here is what happened:" + NL + NL + log.Text;
            finishText.Font = new Font("Consolas", 8.5f);
        }
        else
        {
            finishText.Text =
                "The widget is installed. It shows \"No data yet\" until its first update." + NL + NL +
                "To get your numbers:" + NL +
                "    1.  Open a terminal (Windows Terminal or PowerShell)." + NL +
                "    2.  Type  claude  and press Enter. Sign in the first time." + NL +
                "    3.  Send it one message. The widget updates when it replies." + NL +
                (HasClaudeCli() ? "" : "    Claude Code is not installed yet. Get it from " + DocsUrl + NL) +
                "Using the Claude desktop app or claude.ai does not update the widget by itself." + NL + NL +
                "Drag the widget to move it. Right-click it for options. Hiding it keeps it in the" + NL + "notification area (click its tray icon to show it); Start menu: \"Claude Usage Widget\"." + NL +
                "To remove it: Settings > Apps > Installed apps > Claude Usage Widget > Uninstall.";
        }
        GoTo(4);
    }
}
