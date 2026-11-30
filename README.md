<p align="center"><img src="docs/icon.png" width="128" alt="Clawdping icon"></p>

<h1 align="center">Clawdping</h1>

<p align="center"><b>Clawd pings you when Claude Code is done.</b><br>
A tiny native macOS menu-bar app, so you can stop checking back every five minutes.</p>

<p align="center">
  <a href="https://github.com/Akfavo/clawdping/releases/latest/download/Clawdping.dmg"><b>Download for macOS</b></a> ·
  <a href="https://clawdping.orbite.dev">Website</a> ·
  <a href="README.fr.md">Français</a>
</p>

---

## What it does

| Menu bar | Meaning |
|---|---|
| Clawd walking + `Thinking · 12m` / `Bash · 3m` | Claude is working |
| Red `!` badge + `Needs you` | Claude is waiting for a permission or an answer |
| Green `1` badge + `Done` | A task finished and you haven't looked yet |
| Faded Clawd | Nothing running |

- **Notifications with an 8-bit sound** when a task finishes, fails or needs you. Nothing if you're already looking at Claude.
- **Left click** opens the right session in the Claude app (or brings your terminal forward). **Right click** for the menu.
- **Every session, every project**: Claude desktop app and terminal, in parallel.
- **Light**: about 14 MB of RAM, 0 % CPU when idle (no polling, the app watches a folder with kqueue).
- **Private**: no network access at all. Everything stays on your Mac.
- English and French, Apple Silicon and Intel, macOS 13+.

## Install

1. [Download Clawdping.dmg](https://github.com/Akfavo/clawdping/releases/latest/download/Clawdping.dmg), open it and drag **Clawdping** into **Applications**.
2. Open Clawdping. macOS will warn that it can't verify the developer: the app is free and isn't signed with a paid Apple developer certificate.
   - Click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Clawdping.
   - Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/Clawdping.app`
3. Clawdping asks to install its Claude Code hooks. Click **Install**. Restart Claude Code sessions that were already open.

That's it. Clawd now sits in your menu bar.

### From source

```bash
git clone https://github.com/Akfavo/clawdping && cd clawdping
./install.sh
```

Needs the Xcode command-line tools (`xcode-select --install`). No Xcode project, no dependencies.

## How it works

- **Hook** (`Sources/Hook`): a small Swift binary (~6 ms per call) registered in `~/.claude/settings.json` for
  `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`, `StopFailure`, `SessionEnd`…
  It writes each session's state to `~/.clawdping/sessions/<session>.json`. It never blocks Claude Code: always exits 0, prints nothing.
- **App** (`Sources/App`): watches that folder with kqueue. No timer at rest; a 1 fps timer only while Claude works.
- Pressing Esc in Claude Code doesn't fire `Stop`, so the app spots `Request interrupted by user` at the end of the transcript.
- Installing the hooks backs up your settings first: `~/.claude/settings.json.bak-clawdping`.

## Uninstall

Right click Clawd → **Uninstall hooks…**, then quit the app and move `Clawdping.app` to the Trash.

## Limits

- Tracks local sessions only (Claude desktop app and terminal), not cloud or SSH sessions.
- Opening a precise session uses the Claude app's `claude://` link, which isn't documented and could change.
- "Already looking at it" is detected per app, not per session tab.

## License

MIT. Independent project, not affiliated with or endorsed by Anthropic. Claude and Clawd belong to Anthropic.
