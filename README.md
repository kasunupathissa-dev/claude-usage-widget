# Claude usage widgets (Windows desktop + iPhone)

Two widgets that show your Claude plan limits: the **5-hour session limit** and the **weekly (7-day) limit**,
with how much you've used and when each one resets.

```
Claude Code (on your PC)
   │  status line JSON: rate_limits.five_hour / seven_day
   ▼
bridge/claude-usage-statusline.ps1 ──► %LOCALAPPDATA%\ClaudeUsage\usage.json ──► Windows desktop widget
   │
   └─(optional, every ≥2 min)──► your private GitHub Gist ──► iPhone widget (Home Screen + Lock Screen)
```

## Where the numbers come from (and why this way)

There's no public API for claude.ai plan limits. The one official, documented source is **Claude Code's status line**:
for Pro, Max and Ultra plans, Claude Code passes `rate_limits.five_hour` and `rate_limits.seven_day`
(percent used + reset time) to a status line script after each reply
([docs](https://code.claude.com/docs/en/statusline)). The bridge is that script.

By default this project does **not**:
- read your Claude login token or call the undocumented `api.anthropic.com/api/oauth/usage` endpoint
  (Anthropic's terms bar using subscription sign-in from third-party tools, and that endpoint rate-limits hard);
- scrape claude.ai.

### Optional: auto-refresh (unofficial, off by default)

If you want the Windows widget to stay current without using the terminal, you can turn on **Auto-refresh
(unofficial)** in its right-click menu (or tick it in the setup wizard). Read this first:

- It reads the login Claude Code saved on your PC (`%USERPROFILE%\.claude\.credentials.json`) and asks the
  undocumented `api.anthropic.com/api/oauth/usage` endpoint for your usage. **This is unofficial, may go against
  Anthropic's terms, and can stop working at any time.** You turn it on at your own risk.
- It asks at most once every 5 minutes. On errors or "slow down" replies it backs off, up to once an hour.
- The token is read fresh for each request and used only for that one request to api.anthropic.com. It is never
  refreshed, stored, logged or sent anywhere else. If it has expired, the widget asks you to run `claude` to renew it.
- Turn it off again from the same menu. The status line bridge keeps working either way.

What that means in practice:
- The 5-hour and weekly limits are shared between claude.ai, the desktop/mobile apps and Claude Code. So the
  numbers cover all of it, but they **only refresh when Claude Code replies**. Use only the claude.ai chat for a while and
  the widget shows the last Claude Code reading (with an "updated X ago" label). For an exact live number, open
  claude.ai > Settings > Usage (the Windows widget's right-click menu has a shortcut).
- When a window's reset time passes, both widgets show it as reset (0%) on their own.
- The Gist holds only two percentages and two timestamps. Nothing about your chats.

---

## 1. Windows: install the bridge (required for both widgets)

Needs the **Claude Code terminal program** (the `claude` command), signed in with a Pro / Max / Ultra plan.
Install it from <https://code.claude.com/docs>. The Claude desktop app and claude.ai do **not** run status line
scripts, so they can't update the widget by themselves (their usage still counts, and shows up after your next
reply in the terminal program).

**Easiest:** run the setup wizard `ClaudeUsageWidgetSetup.exe` (build it with `installer\build.ps1`, see
"Setup wizard" below). It does steps 1 and 2 for you.

1. Copy this folder to your PC.
2. Open PowerShell in `bridge\` and run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-bridge.ps1
   ```
   This copies the status line script to `%USERPROFILE%\.claude\claude-usage\` (Claude Code can't always see
   `%LOCALAPPDATA%` when it runs a status line, so the script lives under `.claude`; the data file stays in
   `%LOCALAPPDATA%\ClaudeUsage\`), backs up `%USERPROFILE%\.claude\settings.json`,
   and sets the bridge as your status line. If you already had a status line, it keeps showing yours.
3. Open a new terminal, run `claude` and send any message. The status line shows e.g. `[Opus] | 5h 23% (3h 12m) | 7d 41% (4d 2h)`.

To check without Claude Code: `powershell -ExecutionPolicy Bypass -File .\test-bridge.ps1` writes fake numbers.
To undo: `.\uninstall-bridge.ps1`.

## 2. Windows desktop widget

```powershell
cd ..\windows-widget
powershell -ExecutionPolicy Bypass -File .\install-widget.ps1
```

A small card appears in the top-right corner. It starts at sign-in and is in the Start menu as **Claude Usage Widget**.
- Drag it anywhere. Position is remembered.
- Right-click: always on top, refresh, open claude.ai usage page, close.
- Bars turn amber at 70% and red at 90%.
- No build step and nothing to install: it's PowerShell + WPF, which every Windows 10/11 PC has.

To remove: `.\uninstall-widget.ps1`.

## Setup wizard (one file to share)

`installer\` builds `dist\ClaudeUsageWidgetSetup.exe`, a click-through wizard (no admin rights) that installs the
bridge and the desktop widget and registers an uninstaller in Settings > Apps. Build it on any Windows PC, no
extra tools needed:

```powershell
powershell -ExecutionPolicy Bypass -File .\installer\build.ps1
```

The exe isn't code-signed, so Windows SmartScreen may warn the first time (More info > Run anyway).

## 3. iPhone widget

### 3a. Sync your usage to a private Gist (on the PC, once)

1. Create a GitHub token that can only touch gists: github.com > Settings > Developer settings >
   Personal access tokens > **Tokens (classic)** > Generate new token > tick only **gist**.
2. In `bridge\` run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup-iphone-sync.ps1
   ```
   Paste the token when asked. It creates a secret Gist and prints a URL like
   `https://api.github.com/gists/abc123…` (also copied to your clipboard). Send that URL to your phone (e.g. Notes or email).

The token is stored encrypted for your Windows account. From now on the status line updates the Gist in the background,
at most every 2 minutes, and only when the numbers change (or every 15 minutes while you're using Claude Code).

### 3b. Build and install the app (needs a Mac with Xcode 15 or newer)

Apple only lets you install iPhone apps you build yourself from Xcode on a Mac. If you don't have a Mac, a rented
cloud Mac (e.g. MacinCloud) works the same way.

1. Copy the `ios` folder to the Mac.
2. Open `ios/project.yml` and replace each `com.yourname` (3 places) with something unique, like `com.yourname123`.
3. In Terminal:
   ```bash
   brew install xcodegen
   cd ios
   xcodegen generate
   open ClaudeUsage.xcodeproj
   ```
4. In Xcode, select the **ClaudeUsage** target > Signing & Capabilities > Team: pick your Apple ID
   (Xcode > Settings > Accounts to add one). Do the same for **ClaudeUsageWidget**.
5. Plug in your iPhone, pick it as the run destination, press **Run** (⌘R).
   First time: on the iPhone go to Settings > General > VPN & Device Management and trust your developer certificate,
   and turn on Developer Mode (Settings > Privacy & Security) if asked.
6. In the app, paste the Gist URL and tap **Test URL**. You should see your numbers.
7. Add the widget: long-press the Home Screen > Edit > Add Widget > **Claude Usage** (small or medium), or on the Lock Screen
   (circle gauge for the 5-hour limit, rectangle, or inline). Then long-press the widget > **Edit Widget** > paste the URL.

With a free Apple ID the app stops opening after 7 days; reconnect the phone and press Run again. A paid Apple Developer
account ($99/yr) makes it last a year.

**No Mac?** Only this step needs one. The bridge and the Windows widget work without it, and the Gist keeps
updating, so you can build the iPhone app later.

iOS decides when widgets refresh, usually every 15–30 minutes. Opening the app and tapping Test URL forces a refresh.

---

## Files

| Path | What it is |
|---|---|
| `bridge/claude-usage-statusline.ps1` | Claude Code status line: saves usage, pushes to Gist, prints the line |
| `bridge/install-bridge.ps1` / `uninstall-bridge.ps1` | Adds / removes it in `~/.claude/settings.json` |
| `bridge/setup-iphone-sync.ps1`, `upload-gist.ps1` | Gist setup and background upload |
| `bridge/test-bridge.ps1` | Writes fake numbers to test the widgets |
| `windows-widget/ClaudeUsageWidget.ps1` | The desktop widget (WPF) |
| `windows-widget/install-widget.ps1` / `uninstall-widget.ps1` | Startup + Start menu shortcuts |
| `ios/project.yml` | XcodeGen project (app + widget extension, iOS 17+) |
| `ios/Shared/` | Data model, fetch, shared views |
| `ios/Widget/ClaudeUsageWidget.swift` | WidgetKit widget (Home + Lock Screen) |
| `ios/App/ClaudeUsageApp.swift` | Setup screen to test the URL |

Data files on Windows live in `%LOCALAPPDATA%\ClaudeUsage\` (`usage.json`, `config.json`, `widget.json`,
`last-upload-result.txt` for Gist errors).

## Troubleshooting

- **Widget says "No data yet"**: send a message in Claude Code first. `rate_limits` only appears after the first reply,
  and only on Pro, Max and Ultra plans (not when Claude Code uses an API key).
- **iPhone shows old numbers**: check `%LOCALAPPDATA%\ClaudeUsage\last-upload-result.txt` on the PC.
  An `error ... 401` means the GitHub token expired; run `setup-iphone-sync.ps1` again (it makes a new Gist URL).
- **"running scripts is disabled"**: always start the scripts with `powershell -ExecutionPolicy Bypass -File ...` as shown.
