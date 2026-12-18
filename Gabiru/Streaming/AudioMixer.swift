import AVFoundation
import Darwin

final class AudioMixer: @unchecked Sendable {
    static let sampleRate: Double = 48_000

    private static let maxFifoFrames = 12_000
    private static let maxChunkFrames = 4_096
    private static let maxCatchUpFramesPerTick = 24_000
    private static let maxTickGap: TimeInterval = 5
    private static let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: sampleRate,
        channels: 2,
        interleaved: false
    )!

    private let lock = NSLock()
    private var micFifo = StereoFifo()
    private var systemFifo = StereoFifo()
    private var micResampler = Resampler()
    private var systemResampler = Resampler()
    private var systemGain: Float = 0.8
    private var systemMuted = false
    private var emittedFrames: AVAudioFramePosition = 0
    private var lastTickHostTime: UInt64
    private var pendingFrames: Double = 0
    private let timer: DispatchSourceTimer
    private let onMixed: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void

    init(onMixed: @escaping @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void) {
        self.onMixed = onMixed
        self.lastTickHostTime = mach_absolute_time()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "gabiru.audio.mixer", qos: .userInitiated))
        self.timer = timer
        timer.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
    }

    func ingestMic(_ buffer: AVAudioPCMBuffer) {
        ingest(buffer, system: false)
    }

    func ingestSystem(_ buffer: AVAudioPCMBuffer) {
        ingest(buffer, system: true)
    }

    func setSystemGain(volume: Double, muted: Bool) {
        lock.lock()
        systemGain = Float(min(max(volume, 0), 1))
        systemMuted = muted
        lock.unlock()
    }

    private func ingest(_ buffer: AVAudioPCMBuffer, system: Bool) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0, buffer.format.channelCount > 0 else { return }
        lock.lock()
        defer { lock.unlock() }

        let converted: AVAudioPCMBuffer?
        if system {
            converted = systemResampler.convert(buffer)
        } else {
            converted = micResampler.convert(buffer)
        }
        guard let pcm = converted, pcm.frameLength > 0, let channels = pcm.floatChannelData else { return }

        let frames = Int(pcm.frameLength)
        let channelCount = Int(pcm.format.channelCount)
        var left = [Float](repeating: 0, count: frames)
        var right = left
        if channelCount == 1 {
            let mono = channels[0]
            for index in 0..<frames {
                left[index] = mono[index]
                right[index] = mono[index]
            }
        } else {
            let leftSource = channels[0]
            let rightSource = channels[1]
            for index in 0..<frames {
                left[index] = leftSource[index]
                right[index] = rightSource[index]
            }
        }

        if system {
            systemFifo.append(left: left, right: right, maxFrames: Self.maxFifoFrames)
        } else {
            micFifo.append(left: left, right: right, maxFrames: Self.maxFifoFrames)
        }
    }

    private func tick() {
        let hostTime = mach_absolute_time()
        let elapsed = AVAudioTime.seconds(forHostTime: hostTime) - AVAudioTime.seconds(forHostTime: lastTickHostTime)
        lastTickHostTime = hostTime
        guard elapsed > 0, elapsed <= Self.maxTickGap else {
            pendingFrames = 0
            return
        }
        pendingFrames += elapsed * Self.sampleRate

        var remaining = min(Int(pendingFrames), Self.maxCatchUpFramesPerTick)
        guard remaining > 0 else { return }
        pendingFrames -= Double(remaining)

        while remaining > 0 {
            let frames = min(remaining, Self.maxChunkFrames)
            emit(frames: frames, hostTime: hostTime)
            remaining -= frames
        }
    }

    private func emit(frames: Int, hostTime: UInt64) {
        var micLeft = [Float](repeating: 0, count: frames)
        var micRight = [Float](repeating: 0, count: frames)
        var systemLeft = [Float](repeating: 0, count: frames)
        var systemRight = [Float](repeating: 0, count: frames)

        lock.lock()
        micFifo.pop(into: &micLeft, right: &micRight, maxFrames: frames)
        systemFifo.pop(into: &systemLeft, right: &systemRight, maxFrames: frames)
        let gain: Float = systemMuted ? 0 : systemGain
        let sampleTime = emittedFrames
        emittedFrames += AVAudioFramePosition(frames)
        lock.unlock()

        guard let buffer = AVAudioPCMBuffer(pcmFormat: Self.outputFormat, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard let output = buffer.floatChannelData else { return }
        let left = output[0]
        let right = output[1]
        for index in 0..<frames {
            left[index] = max(-1, min(1, micLeft[index] + systemLeft[index] * gain))
            right[index] = max(-1, min(1, micRight[index] + systemRight[index] * gain))
        }

        let time = AVAudioTime(hostTime: hostTime, sampleTime: sampleTime, atRate: Self.sampleRate)
        onMixed(buffer, time)
    }
}

private struct StereoFifo {
    private var left: [Float] = []
    private var right: [Float] = []

    mutating func append(left newLeft: [Float], right newRight: [Float], maxFrames: Int) {
        left.append(contentsOf: newLeft)
        right.append(contentsOf: newRight)
        if left.count > maxFrames {
            let drop = left.count - maxFrames
            left.removeFirst(drop)
            right.removeFirst(drop)
        }
    }

    mutating func pop(into outLeft: inout [Float], right outRight: inout [Float], maxFrames: Int) {
        let count = min(left.count, maxFrames)
        guard count > 0 else { return }
        for index in 0..<count {
            outLeft[index] = left[index]
            outRight[index] = right[index]
        }
        left.removeFirst(count)
        right.removeFirst(count)
    }
}

private struct Resampler {
    private static let targetSampleRate: Double = 48_000

    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private var outputFormat: AVAudioFormat?

    mutating func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let format = buffer.format
        if format.sampleRate == Self.targetSampleRate,
           format.commonFormat == .pcmFormatFloat32,
           !format.isInterleaved {
            return buffer
        }

        if converter == nil || !Self.matches(inputFormat, format) {
            let output = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Self.targetSampleRate,
                channels: format.channelCount,
                interleaved: false
            )!
            guard let newConverter = AVAudioConverter(from: format, to: output) else { return nil }
            converter = newConverter
            inputFormat = format
            outputFormat = output
        }
        guard let converter, let outputFormat else { return nil }

        let ratio = Self.targetSampleRate / format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if status == .error || output.frameLength == 0 {
            reset()
            return nil
        }
        if conversionError != nil, output.frameLength == 0 {
            reset()
            return nil
        }
        return output
    }

    private mutating func reset() {
        converter = nil
        inputFormat = nil
        outputFormat = nil
    }

    private static func matches(_ lhs: AVAudioFormat?, _ rhs: AVAudioFormat) -> Bool {
        guard let lhs else { return false }
        return lhs.sampleRate == rhs.sampleRate
            && lhs.channelCount == rhs.channelCount
            && lhs.commonFormat == rhs.commonFormat
            && lhs.isInterleaved == rhs.isInterleaved
    }
}
