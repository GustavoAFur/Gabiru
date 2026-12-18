import Foundation

struct WorkspaceFile: Codable {
    var version = 1
    var scenes: [StudioScene]
    var activeSceneID: UUID
    var selectedID: UUID?
    var systemAudioVolume: Double = 0.8
    var systemAudioMuted = false
    var micVolume: Double = 0.9
    var micMuted = false
}

enum WorkspaceStore {
    private static var directoryURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Gabiru", isDirectory: true)
    }

    private static var fileURL: URL? {
        directoryURL?.appendingPathComponent("workspace.json")
    }

    static func load() -> WorkspaceFile? {
        guard let file = fileURL, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WorkspaceFile.self, from: data)
    }

    static func save(_ workspace: WorkspaceFile) {
        guard let file = fileURL, let directory = directoryURL else { return }
        let fileManager = FileManager.default
        do {
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(workspace)
            try data.write(to: file, options: [.atomic])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            // Falha ao salvar o workspace; a sessão continua sem persistência.
        }
    }
}
