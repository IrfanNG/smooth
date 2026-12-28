# Smooth for macOS (MacBook Edition)

A native macOS port of [Smooth](https://github.com/fursonek/smooth), built with **Swift + AppKit + SwiftUI** for macOS 14+ (Apple Silicon & Intel).

![Smooth for macOS Dark Mode — Quick Settings, Home Panel, AI Plan Limits, and Floating Glass Bar](docs/screenshots/macos-dark-overview.png)

![Smooth for macOS Light Mode — Weather, Home Panel, and Quick Settings](docs/screenshots/macos-light-overview.png)

![Smooth for macOS Clipboard Stash, Screenshot Pill, and Processor Widget](docs/screenshots/macos-clipboard.png)

> **Status: Phase 3 Complete (`v0.6.0-mac3`).** Floating glass islands bar (multi-display, drag-to-reorder & smart auto-hide), **Antigravity (Google AI Pro)** + Claude + Codex AI Plan Limits, **Rex Terminal** live agent notifications, Start & Search Launcher, Live Window Switcher (`ScreenCaptureKit`), Dynamic Pill, Home Panel, Clipboard Stash, Quick Settings, and GitHub Releases Update Checker — packaged as a native Universal `.app` / `.dmg` (`arm64` + `x86_64`).

## Features Included (Phase 1 + Phase 2 + Phase 3)

- **Floating Glass Bar (Multi-Display, Drag-to-Reorder & Smart Auto-Hide)** — wallpaper-tinted frosted glass islands (`NSVisualEffectView` + Smooth's exact HSL/contrast palette & spring motion curves) on every connected display; drag any island onto another to reorder them, and set Auto-Hide to `Never`, `Covered` (auto-hides when a window overlaps the bar), or `Always` (reveals at screen edge).
- **AI Plan Limits (Antigravity Google AI Pro, Claude, Codex & Custom)** — tracks **Antigravity (Google AI Pro)** (5h rolling + weekly from `~/.gemini/antigravity*` or `~/Library/Application Support/Smooth/antigravity.json`, plus quick UI sync & CLI `Smooth --set-antigravity-quota <5h%> [7d%]`), **Claude Desktop** (`~/Library/Application Support/Claude/plan-usage-history.json`), **Claude Code** (`~/Library/Application Support/Smooth/claude.json`), **Codex CLI** (`~/.codex/sessions/*.jsonl`), plus custom JSON files or `https://` URLs — with one-shot Dynamic Pill alerts when a limit hits ≥ 90% or resets.
- **Rex Terminal Live Agents** — replaces T3 Code with native **Rex Terminal** integration: reads live OSC 7501 program states via `rex ls --json` when Rex is running AND supports instant Lua push hooks (`~/.config/rex/init.lua` → `~/Library/Application Support/Smooth/rex-agents.json`, one-click copy in Settings/Rex panel). Surfaces *Working*, *Needs input*, *Done*, and *Failed* agents directly on the Dynamic Pill; click to jump straight to that Rex pane (`rex focus <block_id>`).
- **Launcher & Search (`⌥ Space`)** — Smooth's unified Start & Search panel: Pinned apps grid, Recent files, All installed macOS apps, accent-blind fuzzy search (`vsc` → Visual Studio Code), instant **Calculator** (`2*(3+4)`, `15% of 80`, `sqrt(144)`), built-in commands (`timer 10`, `focus 25`, `dark`, `light`, `screenshot`, `color`), Spotlight file search (`mdfind`), macOS System Settings panes, direct URLs, and web shortcuts (`yt`, `gh`, `wiki`, `maps`, `so`, `crates`).
- **Live Window Switcher (`⌥ Tab`)** — Smooth's `Alt+Tab` grid for macOS: live window thumbnails via `ScreenCaptureKit` (with clean graceful fallback before Screen Recording is granted), type-to-filter, `1`–`9` instant jump, `Tab` / arrow cycling, and per-window Close via Accessibility.
- **Apps Island** — pinned & running macOS apps with hover spring magnification, active/running indicators, right-click Pin/Unpin/Show in Finder/Quit, and an optional **safe macOS Dock auto-hide** mode that backs up your previous Dock setting and restores it automatically on quit (or via `--restore-dock` / Menu Bar).
- **Dynamic Pill & Home Panel (`⌥ H`)** — live Now Playing (Spotify / Apple Music) with animated sound wave, running Timer & Focus 25 mode, detected OTP login codes, recent screenshots, AI quota / Rex agent / update alerts, Stash list, To-do list, and Week Calendar with natural-language quick add (`Dentist tomorrow 3pm`).
- **Clipboard Stash (`⌥ V`)** — searches and filters text, links, hex colours, files, and images/screenshots; respects password manager privacy markers (1Password, Bitwarden, Keychain); supports Keep/Pin, Copy, and Paste.
- **Quick Settings (`⌥ A`)** — Wi-Fi, Bluetooth, Sound output, Battery status, Brightness & Volume pill sliders, Quiet/Focus/Dark Mode/Interactive Screenshot/Native Colour Picker tiles.
- **System, Weather & Update Checker** — live CPU sparkline, Memory ring gauge, Storage free space, Open-Meteo weather forecast, and non-intrusive GitHub Releases update checker (never auto-installs without clicking).

## Building on a MacBook

Requires macOS 14+ and Xcode Command Line Tools (`xcode-select --install`):

```bash
cd macos
swift test
./scripts/bundle.sh release
open dist/Smooth.app
```

The bundle script outputs:
- `macos/dist/Smooth.app`
- `macos/dist/Smooth-macOS.dmg`

Or download a prebuilt artifact directly from the **macOS Build & Test** workflow in GitHub Actions.

## Safety & Recovery

If you enabled *Auto-hide macOS Dock while Smooth runs* and ever want to reset your Dock manually:

```bash
./dist/Smooth.app/Contents/MacOS/Smooth --restore-dock
```

You can also click **Restore macOS Dock** from the Smooth menu bar icon at any time.

## Antigravity (Google AI Pro) & Rex Terminal Setup

### Antigravity (Google AI Pro)
Smooth automatically estimates your rolling 5-hour & 7-day Google AI Pro usage from local `~/.gemini/antigravity*` history. To sync exact `/quota` percentages at any time:
- Type your 5h `%` right inside **AI Plan Limits → Sync**, OR
- Run from terminal / script:
  ```bash
  /Applications/Smooth.app/Contents/MacOS/Smooth --set-antigravity-quota 35 18
  ```

### Rex Terminal Live Agents
While Rex Terminal is running, Smooth reads live OSC 7501 pane states automatically via `rex ls --json`. For instant push alerts into the Dynamic Pill, click **Copy init.lua Hook** in **Smooth → Rex Terminal Agents** (or Settings) and paste it into `~/.config/rex/init.lua`.
