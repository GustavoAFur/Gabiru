import AVFoundation
import CoreMedia

final class StreamHub: @unchecked Sendable {
    private let lock = NSLock()
    private var videoSink: ((CVPixelBuffer, CMTime) -> Void)?
    private var audioSink: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?

    func set(
        video: ((CVPixelBuffer, CMTime) -> Void)?,
        audio: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?
    ) {
        lock.lock()
        videoSink = video
        audioSink = audio
        lock.unlock()
    }

    func sendVideo(_ pixelBuffer: CVPixelBuffer, at time: CMTime) {
        lock.lock()
        let sink = videoSink
        lock.unlock()
        sink?(pixelBuffer, time)
    }

    func sendAudio(_ buffer: AVAudioPCMBuffer, when time: AVAudioTime) {
        lock.lock()
        let sink = audioSink
        lock.unlock()
        sink?(buffer, time)
    }
}
