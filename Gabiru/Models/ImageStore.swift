import CoreGraphics
import Foundation
import ImageIO

enum ImageStore {
    private static var directoryURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Gabiru", isDirectory: true).appendingPathComponent("images", isDirectory: true)
    }

    static func url(for file: String) -> URL? {
        guard !file.isEmpty, !file.contains("/"), !file.contains("..") else { return nil }
        return directoryURL?.appendingPathComponent(file)
    }

    static func importImage(from source: URL, id: UUID) -> String? {
        guard let directory = directoryURL else { return nil }
        let fileManager = FileManager.default
        do {
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            }
            var ext = source.pathExtension.lowercased().filter { $0.isLetter || $0.isNumber }
            if ext.isEmpty { ext = "img" }
            let name = "\(id.uuidString).\(ext)"
            let destination = directory.appendingPathComponent(name)
            let data = try Data(contentsOf: source)
            try data.write(to: destination, options: [.atomic])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            return name
        } catch {
            return nil
        }
    }

    static func delete(file: String) {
        guard let fileURL = url(for: file) else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func loadCGImage(file: String, maxPixelSize: Int = 4096) -> CGImage? {
        guard let fileURL = url(for: file), FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
