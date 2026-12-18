import AVFoundation
import Combine

struct CameraOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

final class CameraController: NSObject, ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var activeDeviceID: String?

    static let deniedMessage = "Câmera bloqueada. Ative em Ajustes do Sistema › Privacidade e Segurança › Câmera e tente de novo."

    private let frames: LatestFrames
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "gabiru.camera.session")
    private let outputQueue = DispatchQueue(label: "gabiru.camera.output")
    private let output = AVCaptureVideoDataOutput()
    private var currentDeviceID: String?

    init(frames: LatestFrames) {
        self.frames = frames
        super.init()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: outputQueue)
    }

    static func availableCameras() -> [CameraOption] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        return discovery.devices.map { CameraOption(id: $0.uniqueID, name: $0.localizedName) }
    }

    func start(deviceID: String?) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            beginSession(deviceID: deviceID)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.beginSession(deviceID: deviceID)
                    } else {
                        self.errorMessage = Self.deniedMessage
                        self.isRunning = false
                    }
                }
            }
        default:
            errorMessage = Self.deniedMessage
            isRunning = false
            frames.setCamera(nil)
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
        frames.setCamera(nil)
    }

    private func beginSession(deviceID: String?) {
        guard let device = Self.resolveDevice(id: deviceID) else {
            errorMessage = "Nenhuma câmera encontrada."
            isRunning = false
            frames.setCamera(nil)
            return
        }

        errorMessage = nil
        let targetID = device.uniqueID
        activeDeviceID = targetID

        sessionQueue.async { [weak self] in
            guard let self else { return }
            var failure: String?
            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            if self.currentDeviceID != targetID {
                for input in self.session.inputs {
                    self.session.removeInput(input)
                }
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    if self.session.canAddInput(input) {
                        self.session.addInput(input)
                    }
                    if self.session.canAddOutput(self.output) {
                        self.session.addOutput(self.output)
                    }
                    self.currentDeviceID = targetID
                } catch {
                    failure = "Não foi possível abrir a câmera. \(error.localizedDescription)"
                }
            }
            self.session.commitConfiguration()

            if failure == nil, !self.session.isRunning {
                self.session.startRunning()
            }
            if failure == nil, !self.session.isRunning {
                failure = "Não foi possível iniciar a câmera."
            }

            let running = self.session.isRunning && failure == nil
            DispatchQueue.main.async {
                self.errorMessage = failure
                self.isRunning = running
                if !running {
                    self.frames.setCamera(nil)
                }
            }
        }
    }

    private static func resolveDevice(id: String?) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        if let id, let match = discovery.first(where: { $0.uniqueID == id }) {
            return match
        }
        return discovery.first ?? AVCaptureDevice.default(for: .video)
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard connection.isEnabled, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frames.setCamera(pixelBuffer)
    }
}
