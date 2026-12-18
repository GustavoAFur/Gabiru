import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMedia
import CoreVideo
import Metal

final class SceneCompositor: @unchecked Sendable {
    static let outputSize = CGSize(width: 1920, height: 1080)
    static let outputRect = CGRect(origin: .zero, size: outputSize)

    let preview = PreviewStore()

    private let frames: LatestFrames
    private let hub: StreamHub
    private let lock = NSLock()
    private var items: [RenderItem] = []
    private let renderQueue: DispatchQueue
    private let timer: DispatchSourceTimer
    private let ciContext: CIContext
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var pool: CVPixelBufferPool?

    private static let keyWhiteKernel: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 keyWhite(__sample s) {
        float m = min(min(s.r, s.g), s.b);
        return vec4(s.rgb - vec3(m), 1.0 - m);
    }
    """)

    private static let keyBlackKernel: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 keyBlack(__sample s) {
        float m = max(max(s.r, s.g), s.b);
        return vec4(s.rgb, m);
    }
    """)

    init(frames: LatestFrames, hub: StreamHub) {
        self.frames = frames
        self.hub = hub
        let queue = DispatchQueue(label: "gabiru.compositor.render", qos: .userInitiated)
        self.renderQueue = queue
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        } else {
            self.ciContext = CIContext(options: [.cacheIntermediates: false])
        }
        self.pool = Self.makePool()

        let timer = DispatchSource.makeTimerSource(queue: queue)
        self.timer = timer
        timer.schedule(deadline: .now() + .milliseconds(10), repeating: .milliseconds(33), leeway: .milliseconds(3))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
    }

    func update(items: [RenderItem]) {
        lock.lock()
        self.items = items
        lock.unlock()
    }

    private func tick() {
        lock.lock()
        let currentItems = items
        lock.unlock()

        let cameraBuffer = frames.cameraBuffer()
        var canvas = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: Self.outputRect)

        for item in currentItems {
            let source: CIImage?
            switch item.source {
            case .screen(let id):
                source = frames.screenBuffer(for: id).map { CIImage(cvPixelBuffer: $0) }
            case .camera:
                source = cameraBuffer.map { CIImage(cvPixelBuffer: $0) }
            case .browser(let id):
                source = frames.browserImage(for: id)
            case .overlay(let id):
                source = frames.staticImage(for: id)
            }
            guard var source else { continue }
            switch item.keyColor {
            case .none:
                break
            case .white:
                if let keyed = Self.keyWhiteKernel?.apply(extent: source.extent, arguments: [source]) {
                    source = keyed
                }
            case .black:
                if let keyed = Self.keyBlackKernel?.apply(extent: source.extent, arguments: [source]) {
                    source = keyed
                }
            }
            canvas = composite(source, item: item, over: canvas)
        }

        guard let pool, let pixelBuffer = Self.makePixelBuffer(from: pool) else { return }
        ciContext.render(canvas, to: pixelBuffer, bounds: Self.outputRect, colorSpace: colorSpace)
        preview.update(pixelBuffer: pixelBuffer)
        hub.sendVideo(pixelBuffer, at: CMClockGetTime(CMClockGetHostTimeClock()))
    }

    private func composite(_ source: CIImage, item: RenderItem, over canvas: CIImage) -> CIImage {
        let unit = Self.outputSize
        let f = item.frame
        let target = CGRect(
            x: f.x * unit.width,
            y: (1 - f.y - f.height) * unit.height,
            width: f.width * unit.width,
            height: f.height * unit.height
        ).intersection(Self.outputRect)
        guard target.width > 1, target.height > 1 else { return canvas }

        let extent = source.extent
        guard extent.width > 0, extent.height > 0, !extent.isInfinite, !extent.isNull else { return canvas }

        let scale: CGFloat
        switch item.contentMode {
        case .fill:
            scale = max(target.width / extent.width, target.height / extent.height)
        case .fit:
            scale = min(target.width / extent.width, target.height / extent.height)
        }
        let scaledWidth = extent.width * scale
        let scaledHeight = extent.height * scale

        var image = source
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(
                translationX: target.midX - scaledWidth / 2,
                y: target.midY - scaledHeight / 2
            ))
            .cropped(to: target)

        if item.opacity < 0.999 {
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(item.opacity)),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
        }

        let radius = min(max(item.cornerRadius, 0), min(target.width, target.height) / 2)
        if radius > 0.5 {
            let mask = CIFilter.roundedRectangleGenerator()
            mask.extent = target
            mask.radius = Float(radius)
            mask.color = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
            if let maskImage = mask.outputImage?.cropped(to: target) {
                let blend = CIFilter.blendWithMask()
                blend.inputImage = image
                blend.backgroundImage = canvas
                blend.maskImage = maskImage
                if let output = blend.outputImage?.cropped(to: Self.outputRect) {
                    return output
                }
            }
        }

        return image.composited(over: canvas).cropped(to: Self.outputRect)
    }

    private static func makePool() -> CVPixelBufferPool? {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outputSize.width),
            kCVPixelBufferHeightKey as String: Int(outputSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        return pool
    }

    private static func makePixelBuffer(from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess else {
            return nil
        }
        return buffer
    }
}
