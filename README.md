# Claude Touchbar

**Claude Code on your MacBook's Touch Bar.** See what every session is doing while you're in another app, talk to Claude by holding a button, and open your usual tabs and projects with a tap.

Claude Touchbar is a Mac-focused fork of [Claude Buddy](https://github.com/SyedAliAsghar-512/claude-buddy) by [@SyedAliAsghar-512](https://github.com/SyedAliAsghar-512), which is built on [Touchbar Claude](https://github.com/nokzon/touchbar-claude) by [Janelle Tan](https://github.com/nokzon). The mascot, its animations, the session tracking and the stats are theirs. For Windows, or Macs without a Touch Bar, use Claude Buddy.

## What's on the bar

**Your sessions.** Each Claude Code session gets its own mascot, animated with what it's doing: running a command, reading, writing, searching.

- Each session has its own **color**, on the mascot and on its iTerm2 tab.
- **Tap** a mascot for the session's title, model, effort and time. Tap again to go back.
- **Hold** it to bring that session's app forward.
- When a session finishes it waves a flag. When they've all finished you get **confetti and an orange border**. Tap to dismiss.
- When Claude asks for permission, **✓ Yes** and **✕ No** appear.

**🔴 Hold to talk.** Holds Space for you, so it's Claude Code's own voice dictation. Turn it on once with `/voice hold`. To send when you let go, add this to `~/.claude/settings.json` (it also applies to holding Space on the keyboard, and needs three words or more):

```json
"voice": { "enabled": true, "mode": "hold", "autoSubmit": true }
```

**Say it or type it.** Some things Claude can't do for itself, so these are turned into the matching command:

| Say | What happens |
|---|---|
| "Change model to Opus" | `/model opus` |
| "Set effort to high" | `/effort high` |
| "Show usage" | `/usage` |
| "Init" | `/init` |
| "Open a new Claude session in my-project" | A new iTerm2 tab in that folder, running `claude` |

Only a short prompt that asks for nothing else is caught. Everything else goes to Claude as usual.

**Usage.** Your 5-hour and weekly plan limits, context, and today's tokens.

**➕ Shortcuts.** New iTerm2 and Chrome tabs, apps, project folders, and a ☕️ tab that keeps your Mac awake with `caffeinate`. Choose your own, by app bundle ID or folder:

```bash
defaults write com.touchbarclaude.app launcherApps -array com.googlecode.iterm2 com.google.Chrome caffeinate '~/my-project'
```

## Install

You need a MacBook Pro with a Touch Bar, the Xcode Command Line Tools (`xcode-select --install`), and [Claude Code](https://code.claude.com/docs). New tabs, folders and tab colors need [iTerm2](https://iterm2.com).

```bash
git clone https://github.com/seniorchoi/claude-touchbar.git
cd claude-touchbar
./install.sh --login
```

This builds the app, copies it to `/Applications`, adds its hooks to `~/.claude/settings.json` (with a backup next to it), and starts it now and at login. Leave off `--login` to start it yourself. It replaces Claude Buddy if you have it.

The first time a button needs to type, macOS asks for **Accessibility** access. Allow it in System Settings → Privacy & Security → Accessibility, then tap again.

- **Already have a status line?** Yours is left alone, so plan usage won't show. [Claude Buddy's README](https://github.com/SyedAliAsghar-512/claude-buddy#install-on-a-mac) explains how to have both.
- **Keep the folder.** Updates are pulled into it. The app checks GitHub once a day and asks before updating.
- **Uninstall:** `./install.sh --uninstall`

Tested on a 13-inch M1 MacBook Pro with macOS 26.

## Privacy

Everything runs on your Mac. The app reads the files its hooks write, your Claude Code transcripts and session list, and the Claude app's own files. It only goes online to check GitHub for updates, which you can switch off in its menu. Dictation is Claude Code's own.

## License

[MIT](LICENSE). Not affiliated with Anthropic or Apple.
