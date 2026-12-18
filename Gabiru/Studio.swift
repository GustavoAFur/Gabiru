import AppKit
import AVFoundation
import Combine
import CoreImage
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Studio: NSObject, ObservableObject {
    @Published private(set) var scenes: [StudioScene] = []
    @Published private(set) var activeSceneID = UUID()
    @Published var selectedID: UUID?
    @Published private(set) var screenErrors: [UUID: String] = [:]
    @Published private(set) var screenNeedsContent: Set<UUID> = []
    @Published private(set) var browserLoading: Set<UUID> = []
    @Published private(set) var browserErrors: [UUID: String] = [:]
    @Published private(set) var browserInteractive: Set<UUID> = []
    @Published private(set) var captureNotice: String?
    @Published private(set) var availableCameras: [CameraOption] = []
    @Published private(set) var cameraDeviceID: String?
    @Published var streamURL: String
    @Published var streamKey: String
    @Published var streamResolution: StreamResolution
    @Published var streamDestination: StreamDestination
    @Published var isSettingsPresented = false
    @Published var settingsNotice: String?
    @Published var isScreenPickerPresented = false
    @Published var systemAudioVolume: Double = 0.8 {
        didSet { audioMixer.setSystemGain(volume: systemAudioVolume, muted: systemAudioMuted) }
    }
    @Published var systemAudioMuted = false {
        didSet { audioMixer.setSystemGain(volume: systemAudioVolume, muted: systemAudioMuted) }
    }

    let frames: LatestFrames
    let hub: StreamHub
    let audioMixer: AudioMixer
    let compositor: SceneCompositor
    let camera: CameraController
    let mic: MicrophoneController
    let streamer: StreamController

    private var pendingScreen: PendingScreen?
    private var screenSessions: [UUID: ScreenCaptureSession] = [:]
    private var browserControllers: [UUID: BrowserLayerController] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var saveWorkItem: DispatchWorkItem?

    private static let cameraDefaultsKey = "gabiru.camera.device"

    private enum StreamKeys {
        static let legacyURL = "gabiru.stream.url"
        static let legacyResolution = "gabiru.stream.resolution"
        static let destination = "gabiru.stream.destination"
        static func url(_ destination: StreamDestination) -> String { "gabiru.stream.url.\(destination.rawValue)" }
        static func resolution(_ destination: StreamDestination) -> String { "gabiru.stream.resolution.\(destination.rawValue)" }
    }

    private struct PendingScreen {
        let id: UUID
        let createLayer: Bool
    }

    override init() {
        LegacyMigration.migrateIfNeeded()
        let frames = LatestFrames()
        let hub = StreamHub()
        let audioMixer = AudioMixer { [hub] buffer, when in
            hub.sendAudio(buffer, when: when)
        }
        self.frames = frames
        self.hub = hub
        self.audioMixer = audioMixer
        self.compositor = SceneCompositor(frames: frames, hub: hub)
        self.camera = CameraController(frames: frames)
        self.mic = MicrophoneController()
        self.streamer = StreamController(hub: hub)
        let streamState = Self.loadInitialStreamSettings()
        self.streamDestination = streamState.destination
        self.streamURL = streamState.url
        self.streamKey = streamState.key
        self.streamResolution = streamState.resolution
        self.cameraDeviceID = UserDefaults.standard.string(forKey: Self.cameraDefaultsKey)
        let loadedWorkspace = WorkspaceStore.load()
        let initialScenes: [StudioScene]
        if let loadedScenes = loadedWorkspace?.scenes, !loadedScenes.isEmpty {
            initialScenes = loadedScenes
        } else {
            initialScenes = [StudioScene(name: "Cena 1")]
        }
        let initialActiveSceneID: UUID
        if let loadedWorkspace, initialScenes.contains(where: { $0.id == loadedWorkspace.activeSceneID }) {
            initialActiveSceneID = loadedWorkspace.activeSceneID
        } else {
            initialActiveSceneID = initialScenes[0].id
        }
        let initialSelectedID: UUID?
        if let loadedWorkspace, let selected = loadedWorkspace.selectedID {
            let activeLayers = initialScenes.first(where: { $0.id == initialActiveSceneID })?.layers ?? []
            initialSelectedID = activeLayers.containsLayer(selected) ? selected : nil
        } else {
            initialSelectedID = nil
        }
        self.scenes = initialScenes
        self.activeSceneID = initialActiveSceneID
        self.selectedID = initialSelectedID
        super.init()

        if let loadedWorkspace {
            systemAudioVolume = loadedWorkspace.systemAudioVolume
            systemAudioMuted = loadedWorkspace.systemAudioMuted
            mic.setVolume(loadedWorkspace.micVolume)
            mic.setMuted(loadedWorkspace.micMuted)
            screenNeedsContent = Set(initialScenes.flatMap { screenIDs(in: $0.layers) })
        }

        mic.onBuffer = { [audioMixer] buffer, _ in
            audioMixer.ingestMic(buffer)
        }
        refreshCameras()
        restoreStaticLayers()
        commitScene()
        syncCamera()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            self?.restoreBrowserControllers()
        }
        objectWillChange
            .sink { [weak self] _ in self?.scheduleWorkspaceSave() }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillTerminate),
            name: NSApplication.willTerminateNotification,
            object: nil
        )
        Task { await mic.requestAndStart() }
    }

    var activeSceneIndex: Int {
        scenes.firstIndex(where: { $0.id == activeSceneID }) ?? 0
    }

    var layers: [Layer] {
        get {
            guard scenes.indices.contains(activeSceneIndex) else { return [] }
            return scenes[activeSceneIndex].layers
        }
        set {
            guard scenes.indices.contains(activeSceneIndex) else { return }
            scenes[activeSceneIndex].layers = newValue
        }
    }

    var selectedLayer: Layer? {
        guard let selectedID else { return nil }
        return layers.layer(withID: selectedID)
    }

    func commitScene() {
        compositor.update(items: layers.renderItems())
        syncBrowserSizes()
    }

    // MARK: - Scenes

    private func nextSceneName() -> String {
        let used = Set(scenes.map(\.name))
        var index = 1
        while used.contains("Cena \(index)") { index += 1 }
        return "Cena \(index)"
    }

    @discardableResult
    func addScene() -> UUID {
        let scene = StudioScene(name: nextSceneName())
        scenes.append(scene)
        selectScene(scene.id)
        return scene.id
    }

    func selectScene(_ id: UUID) {
        guard id != activeSceneID, scenes.contains(where: { $0.id == id }) else { return }
        activeSceneID = id
        selectedID = nil
        commitScene()
        syncCamera()
        syncScreenCaptures()
    }

    func renameScene(_ id: UUID, to name: String) {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        scenes[index].name = trimmed
    }

    func removeScene(_ id: UUID) {
        guard scenes.count > 1, let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        let removed = scenes[index]
        for screenID in screenIDs(in: removed.layers) {
            if let session = screenSessions.removeValue(forKey: screenID) {
                Task { await session.stop() }
            }
            frames.removeScreen(screenID)
            screenErrors[screenID] = nil
            screenNeedsContent.remove(screenID)
        }
        for browserID in browserIDs(in: removed.layers) {
            stopBrowser(browserID)
        }
        for layer in removed.layers {
            removeStaticLayers(in: layer)
        }

        let wasActive = id == activeSceneID
        scenes.remove(at: index)
        if wasActive {
            let nextIndex = min(index, scenes.count - 1)
            activeSceneID = scenes[nextIndex].id
            selectedID = nil
            commitScene()
            syncCamera()
            syncScreenCaptures()
        }
    }

    private func syncScreenCaptures() {
        let activeIDs = Set(screenIDs(in: layers))
        for (id, session) in screenSessions {
            let shouldBeActive = activeIDs.contains(id)
            Task { await session.setActive(shouldBeActive) }
        }
    }

    // MARK: - Layers

    private func nextName(for kind: LayerKind) -> String {
        let base: String
        switch kind {
        case .screen: base = "Tela"
        case .camera: base = "Câmera"
        case .browser: base = "Navegador"
        case .text: base = "Texto"
        case .image: base = "Imagem"
        case .group: base = "Grupo"
        }
        var used = Set<String>()
        func collect(_ layers: [Layer]) {
            for layer in layers {
                used.insert(layer.name)
                collect(layer.children)
            }
        }
        collect(layers)
        var index = 1
        while used.contains("\(base) \(index)") { index += 1 }
        return "\(base) \(index)"
    }

    func addScreenLayer() {
        pendingScreen = PendingScreen(id: UUID(), createLayer: true)
        captureNotice = nil
        isScreenPickerPresented = true
    }

    func changeScreenContent(_ id: UUID) {
        guard layers.layer(withID: id)?.kind == .screen else { return }
        pendingScreen = PendingScreen(id: id, createLayer: false)
        captureNotice = nil
        isScreenPickerPresented = true
    }

    func addCameraLayer() {
        refreshCameras()
        let width = 0.26
        let frame = NormalizedRect(x: 1 - width - 0.03, y: 1 - width - 0.04, width: width, height: width)
        let layer = Layer(name: nextName(for: .camera), kind: .camera, frame: frame, cornerRadius: 14)
        layers.insert(layer, at: 0)
        selectedID = layer.id
        commitScene()
        syncCamera()
    }

    func addBrowserLayer() {
        let width = 0.42
        let height = 0.26
        let frame = NormalizedRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
        let layer = Layer(name: nextName(for: .browser), kind: .browser, frame: frame)
        layers.insert(layer, at: 0)
        selectedID = layer.id
        commitScene()
    }

    func addGroupLayer() {
        let layer = Layer(name: nextName(for: .group), kind: .group)
        layers.insert(layer, at: 0)
        selectedID = layer.id
        commitScene()
        syncCamera()
    }

    func setVisibility(_ id: UUID, visible: Bool) {
        guard layers.updateLayer(id, { $0.isVisible = visible }) else { return }
        commitScene()
    }

    func renameSelected(_ name: String) {
        guard let id = selectedID else { return }
        layers.updateLayer(id) { $0.name = name }
    }

    func updateSelected(_ transform: (inout Layer) -> Void) {
        guard let id = selectedID, layers.updateLayer(id, transform) else { return }
        refreshOverlayIfNeeded(id)
        commitScene()
    }

    func updateLayer(_ id: UUID, _ transform: (inout Layer) -> Void) {
        guard layers.updateLayer(id, transform) else { return }
        refreshOverlayIfNeeded(id)
        commitScene()
    }

    private func refreshOverlayIfNeeded(_ id: UUID) {
        guard let layer = layers.layer(withID: id), layer.kind == .text else { return }
        refreshTextImage(for: layer)
    }

    func updateSelectedFrame(_ transform: (inout NormalizedRect) -> Void) {
        updateSelected { layer in
            var frame = layer.frame
            transform(&frame)
            layer.frame = frame.clamped()
        }
    }

    func updateLayerFrame(_ id: UUID, _ frame: NormalizedRect) {
        guard layers.updateLayer(id, { $0.frame = frame.clamped() }) else { return }
        commitScene()
    }

    func updateLayerFrames(_ frames: [UUID: NormalizedRect]) {
        var changed = false
        for (id, frame) in frames {
            if layers.updateLayer(id, { $0.frame = frame.clamped() }) {
                changed = true
            }
        }
        if changed {
            commitScene()
        }
    }

    func fillSelectedFrame() {
        updateSelected { $0.frame = .full }
    }

    func centerSelectedFrame() {
        updateSelected { layer in
            layer.frame.x = (1 - layer.frame.width) / 2
            layer.frame.y = (1 - layer.frame.height) / 2
        }
    }

    func removeLayer(_ id: UUID) {
        guard let removed = layers.removeLayer(id) else { return }
        for screenID in screenIDs(in: removed) {
            if let session = screenSessions.removeValue(forKey: screenID) {
                Task { await session.stop() }
            }
            frames.removeScreen(screenID)
            screenErrors[screenID] = nil
            screenNeedsContent.remove(screenID)
        }
        for browserID in browserIDs(in: removed) {
            stopBrowser(browserID)
        }
        removeStaticLayers(in: removed)
        if let selectedID, !layers.containsLayer(selectedID) {
            self.selectedID = nil
        }
        commitScene()
        syncCamera()
    }

    func moveLayerUp(_ id: UUID) {
        layers.moveLayer(id, by: -1)
        commitScene()
    }

    func moveLayerDown(_ id: UUID) {
        layers.moveLayer(id, by: 1)
        commitScene()
    }

    func canMoveUp(_ id: UUID) -> Bool {
        (layers.siblings(of: id)?.index ?? 0) > 0
    }

    func canMoveDown(_ id: UUID) -> Bool {
        guard let info = layers.siblings(of: id) else { return false }
        let count = info.parent.flatMap { layers.layer(withID: $0)?.children.count } ?? layers.count
        return info.index < count - 1
    }

    func dropLayer(_ id: UUID, onto targetID: UUID) {
        guard id != targetID,
              let moving = layers.layer(withID: id),
              let target = layers.layer(withID: targetID) else { return }
        let movingIDs = Set(moving.subtreeIDs)

        let destinationParent: UUID?
        var destinationIndex: Int
        if target.isGroup {
            guard !movingIDs.contains(targetID) else { return }
            destinationParent = targetID
            destinationIndex = 0
        } else {
            guard let info = layers.siblings(of: targetID) else { return }
            if let parent = info.parent, movingIDs.contains(parent) { return }
            destinationParent = info.parent
            destinationIndex = info.index
        }

        let origin = layers.siblings(of: id)
        layers.removeLayer(id)
        if let origin, origin.parent == destinationParent, origin.index < destinationIndex {
            destinationIndex -= 1
        }
        layers.insertLayer(moving, into: destinationParent, at: destinationIndex)
        selectedID = id
        commitScene()
    }

    func dropLayerAtRoot(_ id: UUID) {
        guard let moving = layers.layer(withID: id) else { return }
        layers.removeLayer(id)
        layers.append(moving)
        selectedID = id
        commitScene()
    }

    private func screenIDs(in layer: Layer) -> [UUID] {
        (layer.kind == .screen ? [layer.id] : []) + layer.children.flatMap { screenIDs(in: $0) }
    }

    private func screenIDs(in layers: [Layer]) -> [UUID] {
        layers.flatMap { screenIDs(in: $0) }
    }

    private func browserIDs(in layer: Layer) -> [UUID] {
        (layer.kind == .browser ? [layer.id] : []) + layer.children.flatMap { browserIDs(in: $0) }
    }

    private func browserIDs(in layers: [Layer]) -> [UUID] {
        layers.flatMap { browserIDs(in: $0) }
    }

    // MARK: - Browser layers

    @discardableResult
    func setBrowserURL(_ id: UUID, _ text: String) -> String? {
        guard let layer = layers.layer(withID: id), layer.kind == .browser else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Informe a URL do widget."
        }
        guard let url = Self.normalizedBrowserURL(trimmed) else {
            return "URL inválida. Use um endereço http:// ou https://."
        }

        layers.updateLayer(id) { $0.url = url.absoluteString }
        browserErrors[id] = nil
        browserLoading.insert(id)

        let controller = ensureBrowserController(for: layer)
        controller.resize(to: browserPixelSize(for: layer.frame))
        controller.load(url: url)
        return nil
    }

    func toggleBrowserInteractive(_ id: UUID) {
        guard let layer = layers.layer(withID: id), let controller = browserControllers[id] else { return }
        let active = !browserInteractive.contains(id)
        controller.setInteractive(active, title: layer.name)
    }

    func setBrowserBackgroundMode(_ id: UUID, _ mode: BrowserBackgroundMode) {
        guard let layer = layers.layer(withID: id),
              layer.kind == .browser,
              layer.backgroundMode != mode else { return }
        layers.updateLayer(id) { $0.backgroundMode = mode }
        commitScene()
        guard let urlString = layer.url else { return }
        browserControllers.removeValue(forKey: id)?.stop()
        browserInteractive.remove(id)
        browserLoading.remove(id)
        browserErrors[id] = nil
        _ = setBrowserURL(id, urlString)
    }

    func reloadBrowser(_ id: UUID) {
        guard let layer = layers.layer(withID: id),
              let urlString = layer.url,
              let url = URL(string: urlString) else { return }
        browserErrors[id] = nil
        browserControllers[id]?.load(url: url)
    }

    private func syncBrowserSizes() {
        func walk(_ layers: [Layer]) {
            for layer in layers {
                if layer.kind == .browser, let controller = browserControllers[layer.id] {
                    controller.resize(to: browserPixelSize(for: layer.frame))
                }
                walk(layer.children)
            }
        }
        walk(layers)
    }

    private func browserPixelSize(for frame: NormalizedRect) -> CGSize {
        CGSize(
            width: max(64, (frame.width * SceneCompositor.outputSize.width).rounded()),
            height: max(64, (frame.height * SceneCompositor.outputSize.height).rounded())
        )
    }

    private func stopBrowser(_ id: UUID) {
        browserControllers.removeValue(forKey: id)?.stop()
        frames.removeBrowserImage(id)
        browserLoading.remove(id)
        browserErrors[id] = nil
        browserInteractive.remove(id)
    }

    private static func normalizedBrowserURL(_ text: String) -> URL? {
        let candidate = text.contains("://") ? text : "https://\(text)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let url = components.url else {
            return nil
        }
        return url
    }

    // MARK: - Text and image layers

    func addTextLayer() {
        var layer = Layer(
            name: nextName(for: .text),
            kind: .text,
            frame: NormalizedRect(x: 0.2, y: 0.42, width: 0.6, height: 0.16)
        )
        layer.text = "Seu texto"
        layer.textSize = 72
        layer.textColor = .white
        layer.textBold = true
        layers.insert(layer, at: 0)
        selectedID = layer.id
        refreshTextImage(for: layer)
        commitScene()
    }

    func addImageLayer() {
        chooseImage { [weak self] url in
            self?.insertImageLayer(from: url)
        }
    }

    func replaceImage(_ id: UUID) {
        guard layers.layer(withID: id)?.kind == .image else { return }
        chooseImage { [weak self] url in
            self?.applyImageFile(url, to: id)
        }
    }

    func setContentMode(_ id: UUID, _ mode: LayerContentMode) {
        guard layers.updateLayer(id, { $0.contentMode = mode }) else { return }
        commitScene()
    }

    private func chooseImage(completion: @escaping @MainActor (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Escolha uma imagem para adicionar à cena"
        panel.prompt = "Escolher"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                completion(url)
            }
        }
    }

    private func insertImageLayer(from url: URL) {
        let id = UUID()
        guard let file = ImageStore.importImage(from: url, id: id),
              let cgImage = ImageStore.loadCGImage(file: file) else {
            captureNotice = "Não foi possível abrir essa imagem."
            return
        }
        let pixelWidth = Double(max(cgImage.width, 1))
        let pixelHeight = Double(max(cgImage.height, 1))
        let scale = min((1920.0 * 0.6) / pixelWidth, (1080.0 * 0.6) / pixelHeight)
        let width = pixelWidth * scale
        let height = pixelHeight * scale

        var layer = Layer(id: id, name: nextName(for: .image), kind: .image)
        layer.imageFile = file
        layer.contentMode = .fit
        layer.frame = NormalizedRect(
            x: ((1920 - width) / 2) / 1920,
            y: ((1080 - height) / 2) / 1080,
            width: width / 1920,
            height: height / 1080
        ).clamped()
        layers.insert(layer, at: 0)
        selectedID = id
        frames.setStaticImage(CIImage(cgImage: cgImage), for: id)
        commitScene()
    }

    private func applyImageFile(_ url: URL, to id: UUID) {
        guard let layer = layers.layer(withID: id), layer.kind == .image else { return }
        guard let file = ImageStore.importImage(from: url, id: id),
              let cgImage = ImageStore.loadCGImage(file: file) else {
            captureNotice = "Não foi possível abrir essa imagem."
            return
        }
        if let oldFile = layer.imageFile, oldFile != file {
            ImageStore.delete(file: oldFile)
        }
        layers.updateLayer(id) { $0.imageFile = file }
        frames.setStaticImage(CIImage(cgImage: cgImage), for: id)
        commitScene()
    }

    private func refreshTextImage(for layer: Layer) {
        guard layer.kind == .text else { return }
        if let image = TextLayerRenderer.makeImage(
            text: layer.text ?? "",
            fontSize: layer.textSize,
            color: layer.textColor,
            bold: layer.textBold
        ) {
            frames.setStaticImage(image, for: layer.id)
        } else {
            frames.removeStaticImage(layer.id)
        }
    }

    private func restoreStaticLayers() {
        func walk(_ layers: [Layer]) {
            for layer in layers {
                switch layer.kind {
                case .text:
                    refreshTextImage(for: layer)
                case .image:
                    if let file = layer.imageFile, let cgImage = ImageStore.loadCGImage(file: file) {
                        frames.setStaticImage(CIImage(cgImage: cgImage), for: layer.id)
                    }
                default:
                    break
                }
                walk(layer.children)
            }
        }
        for scene in scenes {
            walk(scene.layers)
        }
    }

    private func removeStaticLayers(in layer: Layer) {
        if layer.kind == .text || layer.kind == .image {
            frames.removeStaticImage(layer.id)
            if let file = layer.imageFile {
                ImageStore.delete(file: file)
            }
        }
        for child in layer.children {
            removeStaticLayers(in: child)
        }
    }

    // MARK: - Workspace persistence

    private func scheduleWorkspaceSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.saveWorkspace()
            }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    func saveWorkspace() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let workspace = WorkspaceFile(
            scenes: scenes,
            activeSceneID: activeSceneID,
            selectedID: selectedID,
            systemAudioVolume: systemAudioVolume,
            systemAudioMuted: systemAudioMuted,
            micVolume: mic.volume,
            micMuted: mic.isMuted
        )
        WorkspaceStore.save(workspace)
    }

    @objc private func handleWillTerminate() {
        saveWorkspace()
    }

    private func ensureBrowserController(for layer: Layer) -> BrowserLayerController {
        if let existing = browserControllers[layer.id] { return existing }
        let id = layer.id
        let controller = BrowserLayerController(
            layerID: id,
            frames: frames,
            transparentBackground: layer.backgroundMode.usesTransparencyScript
        )
        controller.onLoading = { [weak self] in
            guard let self else { return }
            self.browserErrors[id] = nil
            self.browserLoading.insert(id)
        }
        controller.onLoaded = { [weak self] in
            guard let self else { return }
            self.browserErrors[id] = nil
            self.browserLoading.remove(id)
        }
        controller.onError = { [weak self] message in
            guard let self else { return }
            self.browserLoading.remove(id)
            self.browserErrors[id] = message
        }
        controller.onInteractiveChange = { [weak self] interactive in
            guard let self else { return }
            if interactive {
                self.browserInteractive.insert(id)
            } else {
                self.browserInteractive.remove(id)
            }
        }
        browserControllers[id] = controller
        return controller
    }

    private func restoreBrowserControllers() {
        func walk(_ layers: [Layer]) {
            for layer in layers {
                if layer.kind == .browser, let urlString = layer.url, let url = URL(string: urlString) {
                    let controller = ensureBrowserController(for: layer)
                    controller.resize(to: browserPixelSize(for: layer.frame))
                    controller.load(url: url)
                }
                walk(layer.children)
            }
        }
        for scene in scenes {
            walk(scene.layers)
        }
    }

    // MARK: - Streaming

    var streamSettings: StreamSettings {
        StreamSettings(url: streamURL, key: streamKey, resolution: streamResolution)
    }

    func openSettings() {
        settingsNotice = nil
        isSettingsPresented = true
    }

    func handleSettingsDismissed() {
        reloadStreamSettings()
        settingsNotice = nil
    }

    private static func loadInitialStreamSettings() -> (destination: StreamDestination, url: String, key: String, resolution: StreamResolution) {
        let defaults = UserDefaults.standard
        let legacyURL = defaults.string(forKey: StreamKeys.legacyURL)
        let legacyResolution = defaults.string(forKey: StreamKeys.legacyResolution)
        let destination = defaults.string(forKey: StreamKeys.destination).flatMap(StreamDestination.init(rawValue:))
            ?? (legacyURL != nil ? StreamDestination.infer(from: legacyURL!) : .youtube)

        if let legacyURL {
            if defaults.string(forKey: StreamKeys.url(destination)) == nil {
                defaults.set(Self.migratedStreamURL(legacyURL), forKey: StreamKeys.url(destination))
            }
            defaults.removeObject(forKey: StreamKeys.legacyURL)
        }
        if let legacyResolution, StreamResolution(rawValue: legacyResolution) != nil {
            if defaults.string(forKey: StreamKeys.resolution(destination)) == nil {
                defaults.set(legacyResolution, forKey: StreamKeys.resolution(destination))
            }
            defaults.removeObject(forKey: StreamKeys.legacyResolution)
        }
        defaults.set(destination.rawValue, forKey: StreamKeys.destination)
        CredentialStore.migrateLegacyStreamKey(to: destination)

        let storedURL = defaults.string(forKey: StreamKeys.url(destination))
        let url = Self.migratedStreamURL(storedURL ?? destination.defaultURL ?? "")
        if let storedURL, storedURL != url {
            defaults.set(url, forKey: StreamKeys.url(destination))
        }
        let resolution = StreamResolution(rawValue: defaults.string(forKey: StreamKeys.resolution(destination)) ?? "") ?? .p1080
        let key = CredentialStore.readStreamKey(for: destination) ?? ""
        return (destination, url, key, resolution)
    }

    func persistStreamSettings() {
        let defaults = UserDefaults.standard
        defaults.set(streamURL, forKey: StreamKeys.url(streamDestination))
        defaults.set(streamResolution.rawValue, forKey: StreamKeys.resolution(streamDestination))
        defaults.set(streamDestination.rawValue, forKey: StreamKeys.destination)
        CredentialStore.saveStreamKey(streamKey, destination: streamDestination)
    }

    func selectDestination(_ destination: StreamDestination) {
        guard destination != streamDestination else { return }
        persistStreamSettings()
        streamDestination = destination
        UserDefaults.standard.set(destination.rawValue, forKey: StreamKeys.destination)
        loadDestinationSettings(destination)
    }

    private func loadDestinationSettings(_ destination: StreamDestination) {
        let defaults = UserDefaults.standard
        let storedURL = defaults.string(forKey: StreamKeys.url(destination))
        streamURL = Self.migratedStreamURL(storedURL ?? destination.defaultURL ?? "")
        streamResolution = StreamResolution(rawValue: defaults.string(forKey: StreamKeys.resolution(destination)) ?? "") ?? .p1080
        streamKey = CredentialStore.readStreamKey(for: destination) ?? ""
    }

    private static func migratedStreamURL(_ url: String) -> String {
        url.replacingOccurrences(of: "rtmps://a.rtmp.youtube.com", with: "rtmps://a.rtmps.youtube.com")
    }

    func reloadStreamSettings() {
        streamDestination = UserDefaults.standard.string(forKey: StreamKeys.destination).flatMap(StreamDestination.init(rawValue:)) ?? streamDestination
        loadDestinationSettings(streamDestination)
    }

    func startStreaming() async {
        let settings = streamSettings
        guard (try? RTMPEndpoint.parse(urlText: settings.url, keyText: settings.key)) != nil else {
            settingsNotice = "Informe a URL e a chave da transmissão para começar."
            isSettingsPresented = true
            return
        }
        await streamer.start(settings: settings)
    }

    func stopStreaming() async {
        await streamer.stop()
    }

    func dismissStreamError() {
        streamer.clearError()
    }

    func dismissCaptureNotice() {
        captureNotice = nil
    }

    // MARK: - Camera

    func refreshCameras() {
        availableCameras = CameraController.availableCameras()
        if cameraDeviceID == nil || !availableCameras.contains(where: { $0.id == cameraDeviceID }) {
            cameraDeviceID = availableCameras.first?.id
        }
    }

    func selectCamera(_ id: String) {
        cameraDeviceID = id
        UserDefaults.standard.set(id, forKey: Self.cameraDefaultsKey)
        if layers.containsKind(.camera) {
            camera.start(deviceID: id)
        }
    }

    private func syncCamera() {
        if layers.containsKind(.camera) {
            camera.start(deviceID: cameraDeviceID)
        } else {
            camera.stop()
        }
    }

    // MARK: - Screen picker

    func completeScreenPicker(filter: SCContentFilter) {
        handlePickedFilter(filter)
        isScreenPickerPresented = false
    }

    func cancelScreenPicker() {
        pendingScreen = nil
        isScreenPickerPresented = false
    }

    func handleScreenPickerDismissed() {
        pendingScreen = nil
    }

    private func handlePickedFilter(_ filter: SCContentFilter) {
        guard let pending = pendingScreen else { return }
        pendingScreen = nil

        if pending.createLayer {
            let layer = Layer(id: pending.id, name: nextName(for: .screen), kind: .screen, frame: .full, cornerRadius: 0)
            layers.insert(layer, at: 0)
            selectedID = layer.id
            commitScene()
        } else {
            guard layers.layer(withID: pending.id) != nil else {
                return
            }
            layers.updateLayer(pending.id) { $0.isVisible = true }
            selectedID = pending.id
            commitScene()
        }

        startScreenSession(for: pending.id, filter: filter)
    }

    private func startScreenSession(for id: UUID, filter: SCContentFilter) {
        screenErrors[id] = nil
        screenNeedsContent.remove(id)
        let old = screenSessions[id]
        let session = ScreenCaptureSession(layerID: id, frames: frames)
        session.onError = { [weak self] message in
            guard let self else { return }
            if self.screenSessions[id] === session {
                self.screenErrors[id] = message
            }
        }
        session.onSystemAudio = { [audioMixer] buffer in
            audioMixer.ingestSystem(buffer)
        }
        screenSessions[id] = session
        Task {
            await old?.stop()
            do {
                try await session.start(filter: filter)
            } catch {
                guard screenSessions[id] === session else { return }
                screenErrors[id] = ScreenCaptureSession.friendlyMessage(for: error)
                await session.stop()
                screenSessions[id] = nil
                    }
        }
    }
}
