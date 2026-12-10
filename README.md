# MacSweep

A fast, native macOS disk cleaner and app uninstaller built with Swift & SwiftUI.

## Features

- **Smart Scan Dashboard** — Real-time disk usage overview and one-click scan across all cleanup categories.
- **System Monitor & Live Menu Bar Panel** — Real-time CPU, GPU, RAM, and SSD load & temperatures (`°C`/`°F`), 60-second sparkline graphs, SSD SMART health & wear level, and Battery cycle count & health directly in the app and menu bar popover.
- **System & App Caches** — Safely clears user application caches in `~/Library/Caches` while protecting critical macOS system paths.
- **Adobe Cache & Temp** — Cleans Adobe Media Cache, Peak Files, Camera Raw, and temp files with automatic prompts to close running Adobe apps first.
- **User Logs & Crash Reports** — Cleans `~/Library/Logs` and diagnostic reports.
- **Developer Junk** — Reclaims gigabytes from Xcode DerivedData, Archives, CoreSimulator caches, Homebrew, CocoaPods, npm, pip, and Gradle caches.
- **Browser Caches** — Clears Chrome, Safari, Firefox, Arc, Brave, and Edge caches without touching bookmarks, history, cookies, or passwords.
- **Trash & Old Installers** — Inspects `~/.Trash` and old `.dmg`/`.pkg` installers in `~/Downloads` (unchecked by default for safety).
- **Large & Old Files** — Finds files 100 MB or larger in your home directory, sortable by size or modification date.
- **App Uninstaller** — Lists installed apps and automatically discovers their leftover files in `~/Library` (`Application Support`, `Caches`, `Preferences`, `Logs`, `Containers`, `Saved Application State`).
- **Safety First** — Built-in **Dry-Run Mode**, strict `SafetyGuard` path protection, per-item checkboxes, **Reveal in Finder**, and safe **Move to Trash** by default.

## Requirements

- macOS 13.0 (Ventura) or later
- Apple Silicon (`arm64`) or Intel (`x86_64`) — shipped as a Universal Binary

## Building Locally on macOS

```bash
swift test
./scripts/package_app.sh
```

The packaged universal app (`MacSweep.app`), `.zip`, and `.dmg` will be written to `dist/`.
