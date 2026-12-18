import AudioToolbox
import AVFoundation
import Combine
import CoreAudio
import QuartzCore

struct MicrophoneOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let deviceID: AudioDeviceID
}

final class MicProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var muted = false
    private var gain: Float = 0.9
    private var smoothedLevel: Double = 0
    private var lastLevelPush: CFTimeInterval = 0

    var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?
    var onLevel: ((Double) -> Void)?

    func setGain(muted: Bool, volume: Double) {
        lock.lock()
        self.muted = muted
        self.gain = Float(min(max(volume, 0), 1))
        lock.unlock()
    }

    func resetLevel() {
        lock.lock()
        smoothedLevel = 0
        lastLevelPush = 0
        lock.unlock()
        onLevel?(0)
    }

    func process(_ buffer: AVAudioPCMBuffer, when: AVAudioTime) {
        lock.lock()
        let isMuted = muted
        let currentGain = isMuted ? 0 : gain
        lock.unlock()

        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return }
        copy.frameLength = buffer.frameLength

        let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for index in source.indices {
            guard index < destination.count,
                  let from = source[index].mData,
                  let to = destination[index].mData else { continue }
            memcpy(to, from, Int(source[index].mDataByteSize))
        }

        var peak: Float = 0
        if let channels = copy.floatChannelData {
            let channelCount = Int(copy.format.channelCount)
            let frameCount = Int(copy.frameLength)
            for channel in 0..<channelCount {
                let samples = channels[channel]
                if currentGain != 1 {
                    for frame in 0..<frameCount {
                        samples[frame] *= currentGain
                    }
                }
                if channel == 0 {
                    for frame in 0..<frameCount {
                        let value = abs(samples[frame])
                        if value > peak { peak = value }
                    }
                }
            }
        }

        let now = CACurrentMediaTime()
        let mapped = pow(Double(min(1, peak)), 0.5)

        lock.lock()
        smoothedLevel = max(mapped, smoothedLevel * 0.84)
        var levelToPush: Double?
        if now - lastLevelPush > 0.05 {
            lastLevelPush = now
            levelToPush = isMuted ? 0 : smoothedLevel
        }
        lock.unlock()

        if let levelToPush {
            onLevel?(levelToPush)
        }
        onBuffer?(copy, when)
    }
}

final class MicrophoneController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var level: Double = 0
    @Published private(set) var isMuted = false
    @Published private(set) var volume: Double = 0.9
    @Published private(set) var availableMics: [MicrophoneOption] = []
    @Published private(set) var selectedMicID: String?

    static let deniedMessage = "Microfone bloqueado. Ative em Ajustes do Sistema › Privacidade e Segurança › Microfone e tente de novo."

    let processor = MicProcessor()
    private let engine = AVAudioEngine()
    private var hasTap = false
    private var selectedDeviceID: AudioDeviceID?
    private var isReconfiguring = false
    private var configurationObserver: NSObjectProtocol?

    private static let defaultsKey = "gabiru.mic.device"

    init() {
        processor.onLevel = { [weak self] value in
            DispatchQueue.main.async {
                self?.level = value
            }
        }
        processor.setGain(muted: false, volume: volume)
        refreshMics()
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        }
    }

    deinit {
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
    }

    var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)? {
        get { processor.onBuffer }
        set { processor.onBuffer = newValue }
    }

    var selectedMicName: String? {
        guard let selectedMicID else { return nil }
        return availableMics.first(where: { $0.id == selectedMicID })?.name
    }

    func setMuted(_ value: Bool) {
        isMuted = value
        processor.setGain(muted: value, volume: volume)
    }

    func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        volume = clamped
        processor.setGain(muted: isMuted, volume: clamped)
    }

    // MARK: - Device selection

    func refreshMics() {
        let options = Self.inputDevices()
        availableMics = options
        let defaultID = Self.defaultInputDeviceID()
        let storedUID = selectedMicID ?? UserDefaults.standard.string(forKey: Self.defaultsKey)

        if let storedUID, let match = options.first(where: { $0.id == storedUID }) {
            selectedMicID = match.id
            selectedDeviceID = match.deviceID
        } else if let defaultID, let match = options.first(where: { $0.deviceID == defaultID }) {
            selectedMicID = match.id
            selectedDeviceID = match.deviceID
        } else if let first = options.first {
            selectedMicID = first.id
            selectedDeviceID = first.deviceID
        } else {
            selectedMicID = nil
            selectedDeviceID = nil
        }
    }

    func selectMicrophone(_ uid: String) {
        guard let option = availableMics.first(where: { $0.id == uid }) else { return }
        guard option.deviceID != selectedDeviceID || selectedMicID != option.id else { return }
        selectedMicID = option.id
        selectedDeviceID = option.deviceID
        UserDefaults.standard.set(option.id, forKey: Self.defaultsKey)
        restartIfNeeded()
    }

    func reloadMics() {
        let previousDeviceID = selectedDeviceID
        refreshMics()
        if previousDeviceID != selectedDeviceID {
            restartIfNeeded()
        }
    }

    private func restartIfNeeded() {
        guard isRunning || hasTap else { return }
        isReconfiguring = true
        stop()
        start()
        isReconfiguring = false
    }

    private func handleConfigurationChange() {
        guard !isReconfiguring, isRunning || hasTap else { return }
        isReconfiguring = true
        stop()
        refreshMics()
        start()
        isReconfiguring = false
    }

    private func setCurrentDevice(_ deviceID: AudioDeviceID, on input: AVAudioIONode) -> Bool {
        guard let audioUnit = input.audioUnit else { return false }
        var device = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &device,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        return status == noErr
    }

    private static func inputDevices() -> [MicrophoneOption] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &dataSize) == noErr, dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }

        var options: [MicrophoneOption] = []
        for id in ids {
            guard inputChannelCount(id) > 0 else { continue }
            guard let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) else { continue }
            let name = stringProperty(id, selector: kAudioObjectPropertyName) ?? "Microfone"
            options.append(MicrophoneOption(id: uid, name: name, deviceID: id))
        }
        return options
    }

    private static func defaultInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private static func inputChannelCount(_ id: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &dataSize) == noErr, dataSize > 0 else {
            return 0
        }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(dataSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &dataSize, raw) == noErr else {
            return 0
        }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    // MARK: - Capture

    func requestAndStart() async {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        var granted = status == .authorized
        if status == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .audio)
        }
        await MainActor.run {
            if granted {
                self.refreshMics()
                self.start()
            } else {
                self.errorMessage = Self.deniedMessage
                self.isRunning = false
            }
        }
    }

    func start() {
        guard !isRunning else { return }
        errorMessage = nil
        if availableMics.isEmpty {
            refreshMics()
        }

        let input = engine.inputNode
        if let deviceID = selectedDeviceID, !setCurrentDevice(deviceID, on: input) {
            if let fallbackID = Self.defaultInputDeviceID(), fallbackID != deviceID, setCurrentDevice(fallbackID, on: input) {
                if let match = availableMics.first(where: { $0.deviceID == fallbackID }) {
                    selectedMicID = match.id
                    selectedDeviceID = match.deviceID
                }
            }
        }

        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            errorMessage = "Nenhum microfone disponível."
            isRunning = false
            return
        }
        if !hasTap {
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [processor] buffer, when in
                processor.process(buffer, when: when)
            }
            hasTap = true
        }
        engine.prepare()
        do {
            try engine.start()
            isRunning = true
        } catch {
            if hasTap {
                input.removeTap(onBus: 0)
                hasTap = false
            }
            errorMessage = "Não foi possível iniciar o microfone. \(error.localizedDescription)"
            isRunning = false
        }
    }

    func stop() {
        guard isRunning || hasTap else { return }
        engine.stop()
        if hasTap {
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        isRunning = false
        level = 0
        processor.resetLevel()
    }
}
