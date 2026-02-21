# OneHop

OneHop is a lightweight macOS utility designed to streamline file organization. It allows you to move selected files and folders from Finder to a pre-defined destination with a single click from your menu bar.

## Features

- **Menu Bar Integration**: Quick, unobtrusive access to your move operations.
- **Finder Integration**: Automatically detects your current selection in Finder using AppleScript.
- **Progress Tracking**: A floating, resizable window shows real-time progress of file operations.
- **Customizable**: Set your preferred destination folder via the Settings menu.
- **Clean Transitions**: Operations run in the background, keeping your workflow smooth.

## Getting Started

### Prerequisites

- macOS 12.0 or later.
- Native AppleScript permissions for Finder control (requested on first use).

### Setup

1. **Set Destination**: Right-click the OneHop icon (m-circle) in the menu bar and select **Settings...**.
2. **Choose Folder**: Click "Select..." to pick your default destination folder.
3. **Save**: Click "Done".

### Usage

1. **Select**: Highlight one or more files or folders in any Finder window.
2. **Move**: Left-click the OneHop icon in the menu bar.
3. **Monitor**: The "OneHop Operations" window will appear, showing progress and completion status.

## Project Structure

- `Sources/OneHopApp.swift`: Main application entry point and menu bar lifecycle management.
- `Sources/FinderIntegrator.swift`: Handles communication with macOS Finder via AppleScript to retrieve user selection.
- `Sources/OperationsManager.swift`: Manages the state and execution of asynchronous move tasks.
- `Sources/ProgressWindow.swift`: SwiftUI-based floating window for progress feedback.
- `Sources/SettingsView.swift`: User interface for application configuration.

## Development

### Building from Source

You can build the project using the included build script:

```bash
chmod +x build.sh
./build.sh
```

Alternatively, open the project in Xcode to build and run.

## License

MIT
