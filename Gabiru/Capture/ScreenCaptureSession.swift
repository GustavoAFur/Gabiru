import AVFoundation
@preconcurrency import ScreenCaptureKit

final class ScreenStreamOutput: NSObject, SCStreamOutput {
    let layerID: UUID
    let frames: LatestFrames
    let onAudio: (@Sendable (AVAudioPCMBuffer) -> Void)?

    init(layerID: UUID, frames: LatestFrames, onAudio: (@Sendable (AVAudioPCMBuffer) -> Void)?) {
        self.layerID = layerID
        self.frames = frames
        self.onAudio = onAudio
        super.init()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        switch type {
        case .screen:
            guard sampleBuffer.isValid,
                  let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let rawStatus = attachments.first?[.status] as? Int,
                  rawStatus == SCFrameStatus.complete.rawValue,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                return
            }
            frames.setScreen(pixelBuffer, for: layerID)
        case .audio:
            handleAudio(sampleBuffer)
        default:
            break
        }
    }

    private func handleAudio(_ sampleBuffer: CMSampleBuffer) {
        guard onAudio != nil,
              sampleBuffer.isValid,
              let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        let frameCount = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frameCount > 0, format.sampleRate > 0, format.channelCount > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        pcm.frameLength = frameCount
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frameCount),
            into: pcm.mutableAudioBufferList
        )
        guard status == noErr else { return }
        onAudio?(pcm)
    }
}

@MainActor
final class ScreenCaptureSession: NSObject, SCStreamDelegate {
    let layerID: UUID
    var onError: (@MainActor (String) -> Void)?
    var onSystemAudio: (@Sendable (AVAudioPCMBuffer) -> Void)?

    private let frames: LatestFrames
    private let queue: DispatchQueue
    private var stream: SCStream?
    private var output: ScreenStreamOutput?
    private var currentFilter: SCContentFilter?
    private var isStopped = false
    private var desiredActive = true
    private var starting = false

    init(layerID: UUID, frames: LatestFrames) {
        self.layerID = layerID
        self.frames = frames
        self.queue = DispatchQueue(label: "gabiru.screen.\(layerID.uuidString)", qos: .userInitiated)
        super.init()
    }

    func start(filter: SCContentFilter) async throws {
        guard !isStopped, stream == nil else { return }
        currentFilter = filter
        desiredActive = true
        try await startStream(filter: filter)
        if isStopped || !desiredActive {
            await suspendIfNeeded()
        }
    }

    func setActive(_ active: Bool) async {
        guard !isStopped else { return }
        desiredActive = active
        if active {
            await resumeIfNeeded()
        } else {
            await suspendIfNeeded()
        }
    }

    func stop() async {
        guard !isStopped else { return }
        isStopped = true
        desiredActive = false
        currentFilter = nil
        await suspendIfNeeded()
    }

    private func resumeIfNeeded() async {
        guard desiredActive, !isStopped, stream == nil, !starting, let filter = currentFilter else { return }
        starting = true
        defer { starting = false }
        do {
            try await startStream(filter: filter)
        } catch {
            if !isStopped, desiredActive {
                await suspendIfNeeded()
                onError?(Self.friendlyMessage(for: error))
            }
            return
        }
        if isStopped || !desiredActive {
            await suspendIfNeeded()
        }
    }

    private func suspendIfNeeded() async {
        let current = stream
        stream = nil
        output = nil
        frames.removeScreen(layerID)
        if let current {
            try? await current.stopCapture()
        }
    }

    private func startStream(filter: SCContentFilter) async throws {
        let contentRect = filter.contentRect
        let aspect = contentRect.height > 0 ? contentRect.width / contentRect.height : 16.0 / 9.0
        var width = 1920.0
        var height = 1920.0 / aspect
        if height > 1080 {
            height = 1080
            width = 1080 * aspect
        }
        let captureWidth = max(2, Int(width.rounded()) & ~1)
        let captureHeight = max(2, Int(height.rounded()) & ~1)

        let configuration = SCStreamConfiguration()
        configuration.width = captureWidth
        configuration.height = captureHeight
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.queueDepth = 5
        configuration.showsCursor = true
        configuration.capturesAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.excludesCurrentProcessAudio = false
        if #available(macOS 15.0, *) {
            configuration.captureMicrophone = false
        }
        configuration.scalesToFit = true

        let output = ScreenStreamOutput(layerID: layerID, frames: frames, onAudio: onSystemAudio)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
        try? stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: queue)
        self.output = output
        self.stream = stream

        do {
            try await stream.startCapture()
        } catch {
            if self.stream === stream {
                self.stream = nil
                self.output = nil
            }
            throw error
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.stream = nil
            self.output = nil
            self.frames.removeScreen(self.layerID)
            self.onError?(Self.friendlyMessage(for: error))
        }
    }

    nonisolated static func friendlyMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain, nsError.code == -3801 {
            return "Gravação de tela bloqueada. Ative o Gabiru em Ajustes do Sistema › Privacidade e Segurança › Gravação do Áudio do Sistema e da Tela e reinicie o app."
        }
        return "Não foi possível capturar esse conteúdo. \(error.localizedDescription)"
    }
}
