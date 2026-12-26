# GhostLockMac

Native macOS SwiftUI controller for the GhostLock TV project.

## Screenshot

![GhostLockMac application](Screenshot/Screenshot%202026-12-26%20at%2004.26.18.png)

## Features

- Automatically discovers USB and network ADB devices every few seconds
- Passes the selected ADB serial/IP directly to `../root.sh`
- Runs root automation and streams output in the terminal pane
- Provides a floating, focusable terminal command capsule over the output
- Opens and maintains a persistent interactive ADB shell
- Stops the active root process or shell
- Sideloads APK files with `adb install -r`
- Runs arbitrary ADB shell commands
- Applies common developer settings
- Includes an on-screen Fire TV remote with D-pad, Back, Home, Menu, playback, volume, and voice controls

## Run

Open this folder in VS Code or Terminal:

```sh
cd /Users/noah/Downloads/GhostLock-tv/GhostLockMac
swift run
```

## Requirements

- macOS 13 or newer
- Xcode Command Line Tools or full Xcode
- ADB Platform Tools, or the bundled macOS `adb`
- GhostLock `root.sh` and binaries in the parent project

## Bundled-resource behavior

The app resolves its parent project automatically from source layout. For a packaged app, place the GhostLock distribution inside the parent folder and update `ADBService` to point to copied resources inside the app bundle.

## Credits

- **CyberMeowfia / NebuSec** — original IonStack exploit and CVE-2026-43499 work
- **nxahjs** — GhostLockMac macOS application
- [r0rt1z2/GhostLock](https://github.com/r0rt1z2/ghostlock) — GhostLock project contribution
