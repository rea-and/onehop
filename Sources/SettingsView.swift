import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var store: DestinationStore
    /// Returns false when the shortcut couldn't be registered.
    let setHotKeyEnabled: (Bool) -> Bool

    @AppStorage(HotKey.enabledKey) private var hotKeyEnabled = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Destinations")
                .font(.headline)

            VStack(spacing: 0) {
                if store.folders.isEmpty {
                    Text("Add a folder to start moving files.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(16)
                }
                ForEach(store.folders, id: \.self) { folder in
                    DestinationRow(
                        folder: folder,
                        isDefault: folder == store.defaultFolder,
                        onMakeDefault: { store.makeDefault(folder) },
                        onRemove: { store.remove(folder) }
                    )
                }
            }
            .background(Color.gray.opacity(0.1))
            .cornerRadius(6)

            HStack {
                Text("Clicking the menu bar icon moves to the starred folder.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Add Folder…") {
                    if let folder = FolderPicker.pick() { store.add(folder.path) }
                }
            }

            Divider()

            Toggle("Move the selection with \(HotKey.label)", isOn: Binding(get: { hotKeyEnabled }, set: changeHotKey))
            Toggle("Open OneHop at login", isOn: Binding(get: { launchAtLogin }, set: changeLaunchAtLogin))

            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func changeHotKey(_ enabled: Bool) {
        let succeeded = setHotKeyEnabled(enabled)
        hotKeyEnabled = enabled && succeeded
        problem = succeeded ? nil : "\(HotKey.label) couldn't be registered. Another app may be using it."
    }

    private func changeLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = SMAppService.mainApp.status == .requiresApproval
                ? "Allow OneHop in System Settings > General > Login Items."
                : nil
        } catch {
            problem = "The login setting couldn't be changed: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct DestinationRow: View {
    let folder: String
    let isDefault: Bool
    let onMakeDefault: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack {
            Button(action: onMakeDefault) {
                Image(systemName: isDefault ? "star.fill" : "star")
                    .foregroundColor(isDefault ? .yellow : .secondary)
            }
            .help("Use as default")
            .accessibilityLabel(isDefault ? "Default destination" : "Use as default")

            Text((folder as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folder)
            Spacer()
            Button(action: onRemove) { Image(systemName: "minus.circle") }
                .help("Remove from the list")
                .accessibilityLabel("Remove from the list")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }
}

enum FolderPicker {
    static func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
