import Foundation

enum LegacyMigration {
    private static let oldBundleID = "com.gustavo.noar"

    static func migrateIfNeeded() {
        migrateSupportDirectory()
        migrateDefaults()
    }

    private static func migrateSupportDirectory() {
        let fileManager = FileManager.default
        guard let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let oldDirectory = base.appendingPathComponent("NoAr", isDirectory: true)
        let newDirectory = base.appendingPathComponent("Gabiru", isDirectory: true)
        guard fileManager.fileExists(atPath: oldDirectory.path),
              !fileManager.fileExists(atPath: newDirectory.path) else { return }
        try? fileManager.moveItem(at: oldDirectory, to: newDirectory)
    }

    private static func migrateDefaults() {
        let defaults = UserDefaults.standard
        guard let legacy = UserDefaults(suiteName: oldBundleID) else { return }

        var pairs: [(String, String)] = [
            ("noar.camera.device", "gabiru.camera.device"),
            ("noar.mic.device", "gabiru.mic.device"),
            ("noar.stream.destination", "gabiru.stream.destination"),
            ("noar.stream.url", "gabiru.stream.url"),
            ("noar.stream.resolution", "gabiru.stream.resolution")
        ]
        for destination in StreamDestination.allCases {
            pairs.append((
                "noar.stream.url.\(destination.rawValue)",
                "gabiru.stream.url.\(destination.rawValue)"
            ))
            pairs.append((
                "noar.stream.resolution.\(destination.rawValue)",
                "gabiru.stream.resolution.\(destination.rawValue)"
            ))
        }

        for (oldKey, newKey) in pairs {
            guard defaults.object(forKey: newKey) == nil,
                  let value = legacy.object(forKey: oldKey) else { continue }
            defaults.set(value, forKey: newKey)
        }
    }
}
