# cc-limit-bar

[🇯🇵 日本語版 README はこちら](README.ja.md)

A lightweight native macOS menu bar app that displays your Claude Code rate limits (5-hour session & 7-day weekly) at a glance.

> **Note:** Unofficial community tool. Not affiliated with or endorsed by Anthropic.

<p align="center">
  <img src="docs/screenshot_en.jpg" alt="cc-limit-bar screenshot" width="240">
</p>

## Features

- **Offline & Zero Network Calls** — Makes no external API or server requests. It only reads the local JSON emitted by Claude Code's built-in `statusLine` feature.
- **No Keychain Access** — Does not read or touch your OAuth tokens or credentials.
- **Dual Gauges & Stacked Percentages** — View both 5h (inner pie) and 7d (outer ring) limits simultaneously in the menu bar. Gauges are green, turning orange at 80% usage and red at 90%.
- **Coexists with Existing `statusLine`** — One-command setup works whether you have no `statusLine` configured or already use tools like `ccusage` or custom scripts.
- **English & Japanese UI** — Switch language, menu bar color (`Auto` / `Light` / `Dark`), icon style (`Pie Chart` / `Sparkle` / `Hidden`), and `Launch at Login` right from the popover.

## Requirements

- macOS 14.0 (Sonoma) or later (tested on macOS Golden Gate)
- Xcode Command Line Tools (`swiftc`, `python3`)
- Claude Code CLI

## Quick Start

```bash
git clone https://github.com/natsumisaito/cc-limit-bar.git
cd cc-limit-bar

# 1. Configure statusLine hook (automatically wraps any existing command)
./scripts/setup-statusline.sh

# 2. Build, install to /Applications, and launch
./scripts/build.sh --install --open
```

After setup, send one message in Claude Code to populate the menu bar data.

> If you want to test without copying to `/Applications`, run `./scripts/build.sh --open` instead.

## How `statusLine` Integration Works (Manual Setup)

`./scripts/setup-statusline.sh` backs up `~/.claude/settings.json` to `settings.json.bak` and configures one of the following automatically:

### Case A: No existing `statusLine`

Adds the hook command directly to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/scripts/cc-limit-bar-hook.sh"
  }
}
```

### Case B: You already have a custom `statusLine` (e.g., `ccusage` or custom script)

Prepends `cc-limit-bar-hook.sh` as a transparent wrapper. Your terminal status line output remains unchanged while `~/.claude/menubar_limits.json` is updated in the background:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/scripts/cc-limit-bar-hook.sh <your-existing-command>"
  }
}
```

## Uninstall

```bash
# 1. Restore original statusLine setting
./scripts/setup-statusline.sh --uninstall

# 2. Quit and remove the app & local JSON
killall cc-limit-bar 2>/dev/null || true
rm -rf /Applications/cc-limit-bar.app ~/.claude/menubar_limits.json
```

## Acknowledgements

- The menu bar dual-gauge aesthetic and popover layout were inspired by [s-age/ccmeter](https://github.com/s-age/ccmeter). Built from scratch with a local-only `statusLine` JSON architecture that requires no Keychain access or external API calls.

## License

[MIT License](LICENSE)
