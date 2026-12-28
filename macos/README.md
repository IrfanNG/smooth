# Smooth for macOS (MacBook Edition)

A native macOS port of [Smooth](https://github.com/fursonek/smooth), built with **Swift + AppKit + SwiftUI** for macOS 14+ (Apple Silicon & Intel).

![Smooth for macOS Dark Mode — Quick Settings, Home Panel, AI Plan Limits, and Floating Glass Bar](docs/screenshots/macos-dark-overview.png)

![Smooth for macOS Light Mode — Weather, Home Panel, and Quick Settings](docs/screenshots/macos-light-overview.png)

![Smooth for macOS Clipboard Stash, Screenshot Pill, and Processor Widget](docs/screenshots/macos-clipboard.png)

> **Status: Phase 2 Complete (`v0.6.0-mac2`).** Floating glass islands bar (multi-display), Start & Search Launcher (apps, Spotlight files, calculator, commands & web shortcuts), Live Window Switcher (`ScreenCaptureKit`), Dynamic Pill, Home Panel, Clipboard Stash, AI Plan Limits, and Quick Settings — packaged as a native Universal `.app` / `.dmg` (`arm64` + `x86_64`).

## Features Included (Phase 1 + Phase 2)

- **Floating Glass Bar (Multi-Display)** — wallpaper-tinted frosted glass islands (`NSVisualEffectView` + Smooth's exact HSL/contrast palette & spring motion curves) floating on every connected display (or main display only), bottom or top.
- **Launcher & Search (`⌥ Space`)** — Smooth's unified Start & Search panel: Pinned apps grid, Recent files, All installed macOS apps, accent-blind fuzzy search (`vsc` → Visual Studio Code), instant **Calculator** (`2*(3+4)`, `15% of 80`, `sqrt(144)`), built-in commands (`timer 10`, `focus 25`, `dark`, `light`, `screenshot`, `color`), Spotlight file search (`mdfind`), macOS System Settings panes, direct URLs, and web shortcuts (`yt`, `gh`, `wiki`, `maps`, `so`, `crates`).
- **Live Window Switcher (`⌥ Tab`)** — Smooth's `Alt+Tab` grid for macOS: live window thumbnails via `ScreenCaptureKit` (with clean graceful fallback before Screen Recording is granted), type-to-filter, `1`–`9` instant jump, `Tab` / arrow cycling, and per-window Close via Accessibility.
- **Apps Island** — pinned & running macOS apps with hover spring magnification, active/running indicators, right-click Pin/Unpin/Show in Finder/Quit, and an optional **safe macOS Dock auto-hide** mode that backs up your previous Dock setting and restores it automatically on quit (or via `--restore-dock` / Menu Bar).
- **Dynamic Pill & Home Panel (`⌥ H`)** — live Now Playing (Spotify / Apple Music) with animated sound wave, running Timer & Focus 25 mode, detected OTP login codes, recent screenshots, Stash list, To-do list, and Week Calendar with natural-language quick add (`Dentist tomorrow 3pm`).
- **Clipboard Stash (`⌥ V`)** — searches and filters text, links, hex colours, files, and images/screenshots; respects password manager privacy markers (1Password, Bitwarden, Keychain); supports Keep/Pin, Copy, and Paste.
- **AI Plan Limits** — reads local quota files left by **Claude Desktop** (`~/Library/Application Support/Claude/plan-usage-history.json`), **Claude Code** (`~/Library/Application Support/Smooth/claude.json`), **Codex CLI** (`~/.codex/sessions/*.jsonl`), **T3 Code** (`~/.t3/caches/*.json`), plus custom JSON files or `https://` URLs.
- **Quick Settings (`⌥ A`)** — Wi-Fi, Bluetooth, Sound output, Battery status, Brightness & Volume pill sliders, Quiet/Focus/Dark Mode/Interactive Screenshot/Native Colour Picker tiles.
- **System & Weather Islands** — live CPU sparkline, Memory ring gauge, Storage free space, and Open-Meteo weather forecast.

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

## Planned Next Phases

- **Phase 2**: Native Spotlight-style App & File Launcher (`⌘ Space` / `⌥ K`) + Live Window Switcher (`⌥ Tab`) using Accessibility & ScreenCaptureKit.
- **Phase 3**: Multi-monitor bars, drag-to-reorder islands, T3 Code live agent notifications, and native auto-updater via GitHub Releases.
