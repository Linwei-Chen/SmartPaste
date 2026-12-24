// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Shared application state: settings, storage and loaded custom transforms.
final class AppModel {
    static let shared = AppModel()

    let settings: SettingsStore
    let storage: Storage
    private(set) var customTransforms: [CustomTransform] = []
    private static let quickButtonsKey = "quickButtonsByKind"

    private init() {
        self.settings = Self.makeSettings()
        self.storage = Self.openStorage()
        Localization.configure(settings.string(.language))
        reloadCustomTransforms()
    }

    private static func openStorage() -> Storage {
        let directory = storageDirectory()
        do {
            let opened = try Storage.open(directory: directory)
            if let quarantined = opened.quarantined {
                NSLog("ClipCat: unreadable database moved to %@", quarantined.lastPathComponent)
            }
            return opened.storage
        } catch {
            // Never brick the app on a broken or read-only data directory. Use a unique,
            // owner-only temporary store instead of a predictable shared path.
            NSLog("ClipCat: failed to open storage: %@", String(describing: error))
            let fallback = FileManager.default.temporaryDirectory
                .appendingPathComponent("ClipCat-fallback-\(UUID().uuidString)", isDirectory: true)
            do {
                return try Storage(directory: fallback)
            } catch {
                fatalError("ClipCat: unable to open temporary storage: \(error)")
            }
        }
    }

    /// Test isolation hooks: CLIPCAT_DATA_DIR / CLIPCAT_DEFAULTS_SUITE override the real locations.
    private static func makeSettings() -> SettingsStore {
        let env = ProcessInfo.processInfo.environment
        if let suite = env["CLIPCAT_DEFAULTS_SUITE"], !suite.isEmpty, let defaults = UserDefaults(suiteName: suite) {
            return SettingsStore(defaults: defaults)
        }
        return SettingsStore()
    }

    private static func storageDirectory() -> URL {
        if let dir = ProcessInfo.processInfo.environment["CLIPCAT_DATA_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        }
        return Storage.defaultDirectory()
    }

    func reloadCustomTransforms() {
        customTransforms = (try? storage.customTransforms()) ?? []
    }

    func saveCustomTransform(_ transform: CustomTransform) {
        try? storage.saveCustomTransform(transform)
        reloadCustomTransforms()
        NotificationCenter.default.post(name: .clipcatDataChanged, object: nil)
    }

    func deleteCustomTransform(id: String) {
        try? storage.deleteCustomTransform(id: id)
        reloadCustomTransforms()
        NotificationCenter.default.post(name: .clipcatDataChanged, object: nil)
    }

    // MARK: - Quick buttons per content kind

    private var quickButtonOverrides: [String: [String]] {
        get {
            guard let data = settings.defaults.data(forKey: AppModel.quickButtonsKey),
                  let map = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
            return map
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                settings.defaults.set(data, forKey: AppModel.quickButtonsKey)
            }
        }
    }

    func quickButtons(for kind: ContentKind) -> [String] {
        quickButtonOverrides[kind.rawValue] ?? BuiltinTransforms.defaultQuickButtons(for: kind)
    }

    func setQuickButtons(_ ids: [String], for kind: ContentKind) {
        var map = quickButtonOverrides
        map[kind.rawValue] = ids
        quickButtonOverrides = map
    }

    func resetQuickButtons(for kind: ContentKind) {
        var map = quickButtonOverrides
        map.removeValue(forKey: kind.rawValue)
        quickButtonOverrides = map
    }

    func chips(for kind: ContentKind) -> [TransformChip] {
        TransformEngine.chips(for: kind, quickButtons: quickButtons(for: kind), custom: customTransforms)
    }

    func notifyDataChanged() {
        NotificationCenter.default.post(name: .clipcatDataChanged, object: nil)
    }

    func applyLanguageSetting() {
        Localization.configure(settings.string(.language))
    }
}
