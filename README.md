<p align="center"><img src="docs/icon.png" width="128" alt="The Dogwatch app icon: the dashboard's gauge, a brass bezel with tick marks around a teal arc about three quarters full, on a dark navy rounded square"></p>

# Dogwatch

<p align="center"><a href="https://preacherxp.github.io/30-days-of-tools/"><img src="https://img.shields.io/badge/30_days_of_tools-day_17_of_30-e8492f" alt="Day 17 of 30 days of tools, a tool building challenge"></a></p>

<p align="center"><a href="https://buymeacoffee.com/michal.hachula"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" height="41"></a></p>

A macOS menu bar app that shows how much of your Codex, Claude, Antigravity and Grok allowance is left, and when it resets.

The menu bar shows each tool as its icon and the percentage left, such as a sailboat and `68%` for Codex next to an asterisk and `12%` for Claude. Click it and a panel opens with a gauge per tool: what is left, how much is used and over which window, and when it resets. The gauge shows the window that is closest to running out, and the others are bars under it. At 20% or less a number turns red and says **Running low**. Dogwatch follows the files these tools write on your Mac and asks the tools themselves every minute or two, so the numbers move while you work. It uses the sign-ins you already have: there is no account and no key to paste.

<p align="center"><img src="docs/hero.png" width="378" alt="The Dogwatch panel in its dark Nautical theme, with sample numbers. Four brass-ringed gauges: Codex on the Pro plan with 68% left of the week, Claude on the Max plan in red with 12% left of its five-hour session and the words Running low, Antigravity with 59% left of the Gemini five-hour window, and Grok with 96% left of the week and $12.05 prepaid. Each says when it resets. Below them a Codex tokens card shows 4.2M today, 1.24B in all, 12.5 credits and a line for the last seven days."></p>

<p align="center"><a href="https://blood-lang.org"><img src="docs/blood.svg" width="20" height="20" align="center" alt="The Blood logo: a red drop on a black rounded square"></a>&nbsp; Powered by <a href="https://blood-lang.org">Blood</a>, a fast language that compiles to native code</p>

## Requirements

- macOS 15 or later. It has only been run on Apple silicon.
- At least one of the tools, signed in on the same Mac: Codex, Claude Code, the Antigravity CLI (`agy`) or the Grok CLI
- To build it: [Blood](https://blood-lang.org) 0.0.24 and the Xcode Command Line Tools

## Install

```sh
git clone https://github.com/preacherxp/dogwatch.git
cd dogwatch
blood/build-app.sh
cp -R blood/out/Dogwatch.app /Applications/
open /Applications/Dogwatch.app
```

The app has no Dock icon; look for the tool icons and percentages in the menu bar. To start it at login, turn on **Start at login** in settings. macOS may ask you to approve it in **System Settings** > **General** > **Login Items**.

The app is signed ad hoc, not with a Developer ID, and it isn't notarised. A copy you build yourself opens normally; macOS blocks a copy downloaded from somewhere else until you allow it under **System Settings** > **Privacy & Security**.

To update, quit Dogwatch, delete the app from Applications, `git pull` and run the last three commands again. To uninstall, turn off **Start at login**, quit Dogwatch, and remove the app and what it keeps:

```sh
rm -rf /Applications/Dogwatch.app
rm -rf ~/Library/Application\ Support/Dogwatch   # config.json and usage history
```

### Troubleshooting

- **Nothing appears in the menu bar.** Check that **Dogwatch** is on under **System Settings** > **Menu Bar**. Start the app from Finder or with `open`: macOS files a menu bar item under the app that launched it, so running the binary inside the bundle from a terminal can hide it.
- **"Open Claude Code to sign in again" or "Open Codex once so it can renew its sign-in".** The sign-in that tool stored has expired or is about to. Open the tool once, then press the refresh button. Dogwatch never renews another tool's sign-in.

## Usage

Click the menu bar item to open the panel. Click anywhere else or press `Esc` to close it. A dash in the menu bar means there is no number yet.

<p align="center"><img src="docs/menu-bar.png" width="180" alt="The Dogwatch menu bar item on a dark menu bar: a sailboat and 11% for Codex, an asterisk and 22% for Claude, and a lightning bolt and 96% for Grok"></p>

| Control | Action |
| --- | --- |
| Arrow button | Ask every tool again now |
| Chart button | Open the history: allowance or tokens, over 7, 30 or 90 days |
| Gear button | Open settings |
| Right-click the menu bar item | **Quit Dogwatch** (also in settings) |

- **Tools.** In settings, switch each tool on or off, move it up, and choose whether it shows in the menu bar. Nothing is asked of a tool that is off.
- **Look.** Three dark themes: **Nautical**, **Ledger** and **Night City**. **Percentage** shows what is **Left** or **Used**, and **Menu bar** shows **All** tools or only the **Lowest**.
- **Tokens.** Codex also reports its token counts and credits, which get their own card. The other tools report percentages only.
- **Errors.** When a tool can't be asked, its last numbers stay and the panel says why.

### What it reads and where it goes

| Tool | Read at once, when it changes | Asked directly |
| --- | --- | --- |
| Codex | The session logs in `~/.codex/sessions` | Every 60 seconds: `codex app-server --stdio`, for limits, tokens and credits |
| Claude | The [status line file](#optional-instant-claude-numbers), if you set it up | Every 2 minutes: `GET https://api.anthropic.com/api/oauth/usage`, with Claude Code's sign-in from your Keychain |
| Antigravity | A change in `~/.gemini/antigravity-cli/conversations` makes it ask sooner | Every 2 minutes, or every 10 seconds while you use it: `agy usage --json` |
| Grok | `~/.grok/logs/unified.jsonl`, or the same file under `$GROK_HOME` | Never |

After a failure Dogwatch waits longer each time, up to 5 minutes for Codex and 15 for Claude. It also asks when you open the panel, change a setting or wake the Mac, but not within 15 seconds of the last answer.

The only request Dogwatch makes itself is the one to `api.anthropic.com`, over HTTPS, without a cache or cookies, and refusing redirects. Codex and `agy` make their own. The Claude token is never saved or logged. Usage history stays on your Mac in `~/Library/Application Support/Dogwatch/usage-history.sqlite3`: one row per tool, reading and day, kept for 400 days.

### Optional: instant Claude numbers

Claude Code gives its limits to your [status line](https://code.claude.com/docs/en/statusline) script after each answer. Have the script save them and Dogwatch shows them at once, also when the usage endpoint doesn't answer. This one needs [`jq`](https://jqlang.org/):

```sh
#!/bin/sh
input=$(cat)
limits=$(printf '%s' "$input" | jq -c '.rate_limits // empty')
[ -n "$limits" ] && printf '%s\n' "$limits" > "$HOME/Library/Application Support/Dogwatch/claude-rate-limits.json"
printf '%s' "$input" | jq -r '.model.display_name'
```

Claude Code includes `rate_limits` only for claude.ai subscribers, after the first answer in a session. Dogwatch also reads `~/Library/Application Support/Fathom/rate-limits.json` if you have it.

## Configuration

Settings live in `~/Library/Application Support/Dogwatch/config.json`. The settings page writes it, and Dogwatch picks up your own edits as soon as you save them.

```json
{
  "version": 1,
  "theme": "nautical",
  "percentage": "left",
  "menuBar": { "show": "all" },
  "providers": [
    { "id": "codex", "enabled": true, "menuBar": true, "warnAt": 20 },
    { "id": "claude", "enabled": true, "menuBar": true, "warnAt": 20 },
    { "id": "antigravity", "enabled": true, "menuBar": true, "warnAt": 20 },
    { "id": "grok", "enabled": true, "menuBar": true, "warnAt": 20 }
  ]
}
```

| Key | Meaning |
| --- | --- |
| `theme` | `nautical`, `ledger` or `cyber` (Night City) |
| `percentage` | `left` or `used` |
| `menuBar.show` | `all` tools, or only the `lowest` |
| `providers` | The tools in display order. One that isn't listed is off. |
| `providers[].menuBar` | Whether the tool shows in the menu bar |
| `providers[].warnAt` | The percentage left at which it turns red. Only the file can change this one. |

Without a file, all four tools are on. If the file isn't valid JSON, Dogwatch uses the defaults and never writes over it. Keys it doesn't know are kept, so a file from version 0.1 still works.

## Limits

- Only these four tools. Version 0.1 also had API balances, pasted keys and custom providers; they are gone.
- None of the sources is a documented public API. An update to one of the tools can break its numbers until Dogwatch is updated.
- Grok's numbers change only when you run `/usage` in the Grok CLI, because only then does it write them down. The panel says how old they are.
- Codex is asked only while its stored sign-in is good for at least 30 more minutes, because two programs renewing it at once can sign you out. Its session logs are followed either way.
- `agy` may renew its own sign-in when Dogwatch runs it, as it does whenever you use it.
- Usage on another device shows up at the next direct question, not at once.

## Architecture

```mermaid
flowchart LR
    subgraph App["Dogwatch.app"]
        Main["app/main.blood<br/>one worker per tool"]
        Sources["app/sources.blood<br/>reads and asks the tools"]
        Core["core/<br/>parsing, pace, settings"]
        Panel["app/panel.blood<br/>gauges, history, settings"]
        Native["native/<br/>menu bar, HTTPS, SQLite, login item"]
    end
    Files[("the tools' files")]
    Tools(["codex, agy"])
    Claude(["api.anthropic.com"])
    DB[("usage-history.sqlite3")]
    Files -- "changes" --> Main
    Main --> Sources
    Sources -- "run" --> Tools
    Sources -- "text" --> Core
    Sources --> Native
    Main -- "numbers" --> Panel
    Main -- "menu bar text, readings" --> Native
    Native -- "GET" --> Claude
    Native -- "one row a day" --> DB
```

Everything is under `blood/`:

- **`core/`** is the part with no side effects: it turns each tool's answer into readings, decides when to ask again, and edits `config.json` without touching the rest of it. The tests are here.
- **`app/main.blood`** runs one worker that follows files and one per tool that asks it, so a slow tool never delays another.
- **`app/sources.blood`** is the only file that reads the tools' files and starts their programs.
- **`app/panel.blood`**, `cards.blood`, `log.blood` and `options.blood` draw the panel. Its interface exists only while the panel is open, and in between the app waits in AppKit, because Blood's own window loop uses CPU even without a window.
- **`native/`** is a small Objective-C and C layer for what macOS does best: the menu bar item, HTTPS, start at login, and SQLite for the history.

Dogwatch changes nothing outside its own folder, apart from the login item you switch on. It starts `codex`, `agy` and `/usr/bin/security`, and stops them when they have answered.

## Development

Run these in `blood/`:

```sh
blood test dogwatch --all-errors      # the tests
blood check --all-errors              # types and capabilities
blood lint                            # advice
./build-app.sh                        # release build to out/Dogwatch.app
out/dogwatch --picture /tmp/pictures  # draw every page in every theme, press every setting
../scripts/make-icon.sh               # rebuild the icon from its SVGs, with headless Chrome
```

`--picture` uses made-up numbers and writes only to that folder, which must exist. It exits with 1 when a page doesn't fit or a button doesn't work. `docs/hero.png` is its `nautical.png`. To see what the running app shows, start it with `open -n --stderr /tmp/dogwatch.log out/Dogwatch.app --args --trace`.

The version lives in `Support/Info.plist` and in the greeting to Codex in `app/sources.blood`.

## License

[MIT](LICENSE)

<sub>If it saves you from finding out mid-task that your allowance ran out, you can [buy me a coffee](https://buymeacoffee.com/michal.hachula).</sub>
