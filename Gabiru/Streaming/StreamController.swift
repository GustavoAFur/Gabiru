import AVFoundation
import Combine
import HaishinKit
import RTMPHaishinKit
import VideoToolbox

enum StreamResolution: String, CaseIterable, Identifiable, Sendable {
    case p1080
    case p720

    var id: String { rawValue }

    var title: String {
        switch self {
        case .p1080: return "1080p"
        case .p720: return "720p"
        }
    }

    var detail: String {
        switch self {
        case .p1080: return "1920 × 1080 · 6 Mbps"
        case .p720: return "1280 × 720 · 4 Mbps"
        }
    }

    var size: CGSize {
        switch self {
        case .p1080: return CGSize(width: 1920, height: 1080)
        case .p720: return CGSize(width: 1280, height: 720)
        }
    }

    var bitRate: Int {
        switch self {
        case .p1080: return 6_000_000
        case .p720: return 4_000_000
        }
    }
}

enum StreamDestination: String, CaseIterable, Identifiable, Sendable {
    case youtube
    case twitch
    case kick
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .youtube: return "YouTube"
        case .twitch: return "Twitch"
        case .kick: return "Kick"
        case .custom: return "Outro"
        }
    }

    var defaultURL: String? {
        switch self {
        case .youtube: return "rtmps://a.rtmps.youtube.com/live2"
        case .twitch: return "rtmps://live.twitch.tv:443/app"
        case .kick: return "rtmps://fa723fc1b171.global-contribute.live-video.net:443/app"
        case .custom: return nil
        }
    }

    var hint: String {
        switch self {
        case .youtube:
            return "No YouTube Studio, abra Transmitir, copie a URL RTMPS (a que aparece com o cadeado) e a chave em Configurações de transmissão. Você também pode colar a URL completa com a chave e deixar o campo da chave vazio."
        case .twitch:
            return "No Twitch, abra Configurações › Transmissão › Chave de transmissão principal e copie a chave. A URL padrão do Twitch já vem preenchida; se o painel mostrar outra, use a que aparece lá."
        case .kick:
            return "No Streamer Dashboard do Kick, copie a Stream URL e a Stream Key. A URL padrão do Kick já vem preenchida; se o painel mostrar outra, use a que aparece lá."
        case .custom:
            return "Informe a URL RTMP/RTMPS e a chave fornecidas pelo serviço. Se preferir, cole a URL completa com a chave e deixe o campo da chave vazio."
        }
    }

    static func infer(from url: String) -> StreamDestination {
        let lower = url.lowercased()
        if lower.contains("youtube.com") { return .youtube }
        if lower.contains("twitch.tv") { return .twitch }
        if lower.contains("fa723fc1b171.global-contribute") || lower.contains("kick.com") { return .kick }
        return .custom
    }
}

struct StreamSettings: Equatable, Sendable {
    static let defaultURL = "rtmps://a.rtmps.youtube.com/live2"

    var url: String
    var key: String
    var resolution: StreamResolution

    static let `default` = StreamSettings(url: defaultURL, key: "", resolution: .p1080)
}

struct RTMPEndpoint: Equatable, Sendable {
    let command: String
    let streamName: String

    enum ParseError: LocalizedError {
        case invalidURL
        case missingKey

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "URL inválida. Use um endereço rtmp:// ou rtmps://, como rtmps://a.rtmps.youtube.com/live2."
            case .missingKey:
                return "Informe a chave da transmissão ou cole a URL completa com a chave."
            }
        }
    }

    static func parse(urlText: String, keyText: String) throws -> RTMPEndpoint {
        let trimmedURL = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = keyText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard var components = URLComponents(string: trimmedURL),
              let scheme = components.scheme?.lowercased(),
              scheme == "rtmp" || scheme == "rtmps",
              let host = components.host, !host.isEmpty else {
            throw ParseError.invalidURL
        }
        components.query = nil
        components.fragment = nil
        let segments = components.path.split(separator: "/").map(String.init)

        if !trimmedKey.isEmpty {
            if segments.count > 1 {
                components.path = "/" + segments[0]
            } else {
                var path = components.path
                while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
                if path == "/" { path = "" }
                components.path = path
            }
            guard let command = components.string else { throw ParseError.invalidURL }
            return RTMPEndpoint(command: command, streamName: trimmedKey)
        }

        guard segments.count >= 2 else { throw ParseError.missingKey }
        let streamName = segments.dropFirst().joined(separator: "/")
        components.path = "/" + segments[0]
        guard let command = components.string else { throw ParseError.invalidURL }
        return RTMPEndpoint(command: command, streamName: streamName)
    }
}

@MainActor
final class StreamController: ObservableObject {
    enum State: Equatable {
        case idle
        case connecting
        case live
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var startedAt: Date?

    var isLive: Bool { state == .live }

    private let hub: StreamHub
    private var connection: RTMPConnection?
    private var stream: RTMPStream?
    private var videoContinuation: AsyncStream<CMSampleBuffer>.Continuation?
    private var audioContinuation: AsyncStream<(AVAudioPCMBuffer, AVAudioTime)>.Continuation?
    private var videoTask: Task<Void, Never>?
    private var audioTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var runID = UUID()
    private var isTearingDown = false

    init(hub: StreamHub) {
        self.hub = hub
    }

    func start(settings: StreamSettings) async {
        guard state != .connecting, state != .live, !isTearingDown else { return }

        let endpoint: RTMPEndpoint
        do {
            endpoint = try RTMPEndpoint.parse(urlText: settings.url, keyText: settings.key)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }

        let run = UUID()
        runID = run
        state = .connecting
        startedAt = nil

        let connection = RTMPConnection()
        let stream = RTMPStream(connection: connection)
        self.connection = connection
        self.stream = stream

        do {
            try await stream.setVideoSettings(Self.videoSettings(for: settings.resolution))
            try await stream.setAudioSettings(AudioCodecSettings(bitRate: 128_000, sampleRate: 48_000, format: .aac))
            _ = try await connection.connect(endpoint.command)
            _ = try await stream.publish(endpoint.streamName)
        } catch {
            guard runID == run else { return }
            await teardown(connection: connection, stream: stream)
            state = .failed(Self.message(for: error))
            return
        }

        guard runID == run else {
            await teardown(connection: connection, stream: stream)
            return
        }

        startPumps(stream: stream)
        watchStatus(connection: connection, run: run)
        state = .live
        startedAt = Date()
    }

    func stop() async {
        guard state == .live else { return }
        runID = UUID()
        let connection = self.connection
        let stream = self.stream
        state = .idle
        startedAt = nil
        await teardown(connection: connection, stream: stream)
    }

    func clearError() {
        if case .failed = state {
            state = .idle
        }
    }

    private func teardown(connection: RTMPConnection?, stream: RTMPStream?) async {
        isTearingDown = true
        hub.set(video: nil, audio: nil)
        videoContinuation?.finish()
        videoContinuation = nil
        audioContinuation?.finish()
        audioContinuation = nil
        videoTask?.cancel()
        videoTask = nil
        audioTask?.cancel()
        audioTask = nil
        statusTask?.cancel()
        statusTask = nil
        if let stream {
            _ = try? await stream.close()
        }
        if let connection {
            _ = try? await connection.close()
        }
        self.stream = nil
        self.connection = nil
        isTearingDown = false
    }

    private func startPumps(stream: RTMPStream) {
        var videoCont: AsyncStream<CMSampleBuffer>.Continuation!
        let videoStream = AsyncStream<CMSampleBuffer>(bufferingPolicy: .bufferingNewest(2)) { videoCont = $0 }
        videoContinuation = videoCont

        var audioCont: AsyncStream<(AVAudioPCMBuffer, AVAudioTime)>.Continuation!
        let audioStream = AsyncStream<(AVAudioPCMBuffer, AVAudioTime)>(bufferingPolicy: .bufferingNewest(16)) { audioCont = $0 }
        audioContinuation = audioCont

        hub.set(
            video: { pixelBuffer, pts in
                guard let sample = CMSampleBuffer.gabiruVideo(pixelBuffer: pixelBuffer, presentationTimeStamp: pts) else { return }
                videoCont.yield(sample)
            },
            audio: { buffer, when in
                audioCont.yield((buffer, when))
            }
        )

        videoTask = Task {
            for await sample in videoStream {
                guard !Task.isCancelled else { break }
                await stream.append(sample)
            }
        }
        audioTask = Task {
            for await pair in audioStream {
                guard !Task.isCancelled else { break }
                await stream.append(pair.0, when: pair.1)
            }
        }
    }

    private func watchStatus(connection: RTMPConnection, run: UUID) {
        statusTask = Task { [weak self] in
            let statuses = await connection.status
            for await status in statuses {
                guard !Task.isCancelled else { break }
                let code = status.code
                let isFailure = status.level == "error"
                    || code == "NetConnection.Connect.Closed"
                    || code == "NetConnection.Connect.Failed"
                    || code == "NetConnection.Connect.Rejected"
                    || code == "NetConnection.Connect.InvalidApp"
                    || code == "NetStream.Publish.BadName"
                    || code == "NetStream.Publish.Rejected"
                    || code == "NetStream.Publish.Failed"
                if isFailure {
                    await self?.handleRemoteFailure(status: status, run: run)
                    break
                }
            }
        }
    }

    private func handleRemoteFailure(status: RTMPStatus, run: UUID) async {
        guard runID == run, state == .live else { return }
        runID = UUID()
        let connection = self.connection
        let stream = self.stream
        await teardown(connection: connection, stream: stream)
        startedAt = nil
        state = .failed(Self.message(forStatus: status))
    }

    private static func videoSettings(for resolution: StreamResolution) -> VideoCodecSettings {
        VideoCodecSettings(
            videoSize: resolution.size,
            bitRate: resolution.bitRate,
            profileLevel: kVTProfileLevel_H264_High_AutoLevel as String,
            scalingMode: .letterbox,
            maxKeyFrameIntervalDuration: 2,
            isHardwareAcceleratedEnabled: true,
            expectedFrameRate: 30
        )
    }

    private static func message(for error: Error) -> String {
        if let connectionError = error as? RTMPConnection.Error {
            switch connectionError {
            case .connectionTimedOut:
                return "A conexão com o servidor expirou. Verifique sua internet e tente de novo."
            case .socketErrorOccurred(let underlying):
                if let underlying {
                    return "Não foi possível conectar ao servidor. \(underlying.localizedDescription)"
                }
                return "Não foi possível conectar ao servidor. Verifique a URL e sua internet."
            case .requestTimedOut:
                return "O servidor não respondeu a tempo. Tente de novo."
            case .requestFailed(let response):
                return message(forStatus: response.status)
            case .unsupportedCommand:
                return "A URL de transmissão não é válida."
            case .invalidState:
                return "Não foi possível conectar. Tente de novo."
            @unknown default:
                return "Não foi possível conectar. Tente de novo."
            }
        }
        if let streamError = error as? RTMPStream.Error {
            switch streamError {
            case .requestFailed(let response):
                return message(forStatus: response.status)
            case .requestTimedOut:
                return "O servidor não respondeu a tempo. Tente de novo."
            case .invalidState:
                return "Não foi possível iniciar a transmissão. Tente de novo."
            case .unsupportedCodec:
                return "O servidor recusou o formato de vídeo ou áudio."
            @unknown default:
                return "Não foi possível iniciar a transmissão. Tente de novo."
            }
        }
        if let parseError = error as? RTMPEndpoint.ParseError, let description = parseError.errorDescription {
            return description
        }
        return "Não foi possível iniciar a transmissão. \(error.localizedDescription)"
    }

    private static func message(forStatus status: RTMPStatus?) -> String {
        guard let status else {
            return "O servidor recusou a transmissão. Confira a URL e a chave."
        }
        switch status.code {
        case "NetStream.Publish.BadName", "NetStream.Publish.Rejected", "NetStream.Publish.Failed":
            return "Transmissão recusada. Confira a chave e se já não há uma transmissão ativa no canal."
        case "NetConnection.Connect.Rejected", "NetConnection.Connect.InvalidApp":
            return "O servidor recusou a conexão. Confira a URL RTMP."
        case "NetConnection.Connect.Closed", "NetStream.Connect.Closed":
            return "A conexão com o servidor foi encerrada."
        default:
            let description = status.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if !description.isEmpty {
                return "A transmissão foi interrompida. \(description) (\(status.code))"
            }
            return "A transmissão foi interrompida pelo servidor (\(status.code))."
        }
    }
}

extension CMSampleBuffer {
    static func gabiruVideo(pixelBuffer: CVPixelBuffer, presentationTimeStamp: CMTime) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        ) == noErr, let formatDescription else {
            return nil
        }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTimeStamp,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        ) == noErr else {
            return nil
        }
        return sampleBuffer
    }
}
