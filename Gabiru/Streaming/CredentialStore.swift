import Foundation

enum CredentialStore {
    private static var directoryURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Gabiru", isDirectory: true)
    }

    private static var legacyFileURL: URL? {
        directoryURL?.appendingPathComponent("stream-key")
    }

    private static func fileURL(for destination: StreamDestination) -> URL? {
        directoryURL?.appendingPathComponent("stream-key-\(destination.rawValue)")
    }

    @discardableResult
    static func saveStreamKey(_ key: String, destination: StreamDestination) -> Bool {
        guard let directory = directoryURL, let file = fileURL(for: destination) else { return false }
        let fileManager = FileManager.default
        do {
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            }
            if key.isEmpty {
                if fileManager.fileExists(atPath: file.path) {
                    try? fileManager.removeItem(at: file)
                }
                return true
            }
            guard let data = key.data(using: .utf8) else { return false }
            try data.write(to: file, options: [.atomic])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch {
            return false
        }
    }

    static func readStreamKey(for destination: StreamDestination) -> String? {
        guard let file = fileURL(for: destination),
              let data = try? Data(contentsOf: file) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func migrateLegacyStreamKey(to destination: StreamDestination) {
        let fileManager = FileManager.default
        guard let legacy = legacyFileURL, let destinationFile = fileURL(for: destination) else { return }
        guard fileManager.fileExists(atPath: legacy.path) else { return }
        defer { try? fileManager.removeItem(at: legacy) }
        guard !fileManager.fileExists(atPath: destinationFile.path) else { return }
        guard let data = try? Data(contentsOf: legacy),
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return }
        _ = saveStreamKey(key, destination: destination)
    }
}
