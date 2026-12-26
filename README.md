<div align="center">

# OneHop

**Move your Finder selection to the right folder with one click.**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/progress-dark.png">
  <img src="docs/progress.png" width="380" alt="The OneHop progress window with a running move, a finished move and a move with one error">
</picture>

</div>

OneHop is a small macOS menu bar app. Select files in Finder, click the icon, and they go to the folder you chose. There is no second window to open and nothing to drag.

## Features

- **One click or one shortcut.** Click the menu bar icon, or turn on <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd>.
- **Several destinations.** Star a default folder and reach the others from the right-click menu.
- **Undo.** Send the last move back to where it came from.
- **Live progress.** Follow large copies between drives, and cancel them at any time.
- **Clear choices for conflicts.** Keep both, skip or replace, for one item or for all of them.
- **Stays out of the way.** The progress window never takes focus from Finder.

## Install

You need macOS 13 or later, on Apple silicon or Intel.

1. Download the DMG from the [latest release](https://github.com/rea-and/onehop/releases/latest).
2. Open it and drag **OneHop** to **Applications**.
3. Open OneHop. The app is not notarized by Apple, so macOS blocks it the first time. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

### Build from source

You need Xcode or its Command Line Tools.

```bash
git clone https://github.com/rea-and/onehop.git
cd onehop
./build.sh
mv OneHop.app /Applications/
open /Applications/OneHop.app
```

The first time you move something, macOS asks whether OneHop may control Finder. It needs this to read your selection. You can change it later in **System Settings > Privacy & Security > Automation**.

## Use

1. Click the **M** icon in the menu bar. The first click opens Settings, where you add a folder.
2. Select files or folders in Finder.
3. Click the icon again.

| Action | Result |
| --- | --- |
| Click | Move the selection to the starred folder |
| Right-click or Control-click | Choose another destination, undo, open Settings or quit |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd> | Same as a click, once turned on in Settings |

<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings.png" width="440" alt="OneHop Settings with three destinations, the keyboard shortcut and the login option">
</picture>
</div>

## How your files are protected

- **Between drives,** an item is copied under a temporary name and appears in the destination only when it is complete. The original is removed after that.
- **When you replace an item,** the old one goes to the Trash once the new one is in place. On a drive without a Trash it is deleted, and the prompt says so.
- **If a copy fails or is cancelled,** the original and any existing item stay as they were.
- **Symlinks** are moved as links. The files they point to are not touched.
- **Dates, permissions, tags and access control lists** are kept where the destination drive supports them.

Undo covers the most recent move and is forgotten when you quit. If macOS doesn't let OneHop take a replaced item back out of the Trash, OneHop tells you and leaves it there.

## Development

```bash
swift test       # run the tests
./build.sh       # build OneHop.app
open Package.swift   # open the project in Xcode
```

The tests need Xcode. Some of them mount small temporary disk images to check moves between real volumes.

| File | Purpose |
| --- | --- |
| `OneHopApp.swift` | Menu bar icon, menu and app lifecycle |
| `FinderIntegrator.swift` | Reads the Finder selection |
| `MoveOperation.swift` | Runs one move or undo, including conflicts and errors |
| `FileMover.swift` | Moves a single item safely |
| `OperationsManager.swift` | State of the running and finished moves |
| `ProgressWindow.swift`, `SettingsView.swift`, `Alerts.swift` | User interface |
| `DestinationStore.swift`, `HotKey.swift` | Saved folders and the keyboard shortcut |

### Distribution

`build.sh` signs the app for local use. To share a build, sign it with your own Developer ID certificate and then notarize it with Apple:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
```

`./make-dmg.sh` builds a universal app and packs it into `build/OneHop-<version>.dmg`. It accepts the same `SIGN_IDENTITY`.

## License

[MIT](LICENSE)
