import AVFoundation
import CoreImage

final class LatestFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var screens: [UUID: CVPixelBuffer] = [:]
    private var browsers: [UUID: CIImage] = [:]
    private var statics: [UUID: CIImage] = [:]
    private var camera: CVPixelBuffer?

    func setScreen(_ buffer: CVPixelBuffer, for id: UUID) {
        lock.lock()
        screens[id] = buffer
        lock.unlock()
    }

    func removeScreen(_ id: UUID) {
        lock.lock()
        screens.removeValue(forKey: id)
        lock.unlock()
    }

    func screenBuffer(for id: UUID) -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return screens[id]
    }

    func setCamera(_ buffer: CVPixelBuffer?) {
        lock.lock()
        camera = buffer
        lock.unlock()
    }

    func cameraBuffer() -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return camera
    }

    func setBrowserImage(_ image: CIImage, for id: UUID) {
        lock.lock()
        browsers[id] = image
        lock.unlock()
    }

    func removeBrowserImage(_ id: UUID) {
        lock.lock()
        browsers.removeValue(forKey: id)
        lock.unlock()
    }

    func browserImage(for id: UUID) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        return browsers[id]
    }

    func setStaticImage(_ image: CIImage, for id: UUID) {
        lock.lock()
        statics[id] = image
        lock.unlock()
    }

    func removeStaticImage(_ id: UUID) {
        lock.lock()
        statics.removeValue(forKey: id)
        lock.unlock()
    }

    func staticImage(for id: UUID) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        return statics[id]
    }
}

final class PreviewStore: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: CVPixelBuffer?

    func update(pixelBuffer: CVPixelBuffer) {
        lock.lock()
        buffer = pixelBuffer
        lock.unlock()
    }

    func latestBuffer() -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }
}
