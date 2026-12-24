import Foundation

/// The saved destination folders. The default one is used by a click on the menu bar icon.
final class DestinationStore: ObservableObject {
    private enum Key {
        static let defaultFolder = "destinationFolder"
        static let folders = "destinations"
    }

    @Published private(set) var folders: [String]
    @Published private(set) var defaultFolder: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Version 1.0 stored a single folder under `destinationFolder`.
        let savedDefault = defaults.string(forKey: Key.defaultFolder).flatMap { $0.isEmpty ? nil : $0 }
        var saved = defaults.stringArray(forKey: Key.folders) ?? []
        if let savedDefault, !saved.contains(savedDefault) { saved.insert(savedDefault, at: 0) }
        folders = saved
        defaultFolder = savedDefault ?? saved.first
    }

    func add(_ folder: String) {
        if !folders.contains(folder) { folders.append(folder) }
        if defaultFolder == nil { defaultFolder = folder }
        save()
    }

    func remove(_ folder: String) {
        folders.removeAll { $0 == folder }
        if defaultFolder == folder { defaultFolder = folders.first }
        save()
    }

    func makeDefault(_ folder: String) {
        guard folders.contains(folder) else { return }
        defaultFolder = folder
        save()
    }

    private func save() {
        defaults.set(folders, forKey: Key.folders)
        defaults.set(defaultFolder ?? "", forKey: Key.defaultFolder)
    }
}
