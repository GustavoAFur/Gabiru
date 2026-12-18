import SwiftUI

struct InspectorPanel: View {
    @EnvironmentObject private var studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: "Propriedades")

            if let layer = studio.selectedLayer {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        nameSection
                        if layer.kind == .screen {
                            screenSection(layer)
                        }
                        if layer.kind == .camera {
                            CameraSection(camera: studio.camera)
                        }
                        if layer.kind == .browser {
                            BrowserSection(
                                layerID: layer.id,
                                currentURL: layer.url,
                                backgroundMode: layer.backgroundMode
                            )
                        }
                        if layer.kind == .text {
                            TextSection(layerID: layer.id)
                        }
                        if layer.kind == .image {
                            ImageSection(layerID: layer.id, contentMode: layer.contentMode)
                        }
                        if layer.kind == .group {
                            groupHint
                        }
                        if !layer.isGroup {
                            geometrySection
                        }
                        appearanceSection(layer)
                        actionsSection(layer)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
                .id(layer.id)
            } else {
                Text("Selecione uma camada para ajustar posição, tamanho e opacidade.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Theme.panel)
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Nome")
            TextField("", text: Binding(
                get: { studio.selectedLayer?.name ?? "" },
                set: { studio.renameSelected($0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
        }
    }

    private var geometrySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Posição e tamanho")
            HStack(spacing: 8) {
                NumberField(label: "X", value: frameBinding(\.x), range: 0...100, suffix: "%")
                NumberField(label: "Y", value: frameBinding(\.y), range: 0...100, suffix: "%")
            }
            HStack(spacing: 8) {
                NumberField(label: "L", value: frameBinding(\.width), range: 4...100, suffix: "%")
                NumberField(label: "A", value: frameBinding(\.height), range: 4...100, suffix: "%")
            }
            HStack(spacing: 6) {
                Button("Preencher tela") {
                    studio.fillSelectedFrame()
                }
                .buttonStyle(StudioButtonStyle(
                    background: Theme.surface,
                    foreground: Theme.paper,
                    border: Theme.line,
                    height: 26,
                    horizontalPadding: 10,
                    font: .system(size: 11, weight: .medium)
                ))
                Button("Centralizar") {
                    studio.centerSelectedFrame()
                }
                .buttonStyle(StudioButtonStyle(
                    background: Theme.surface,
                    foreground: Theme.paper,
                    border: Theme.line,
                    height: 26,
                    horizontalPadding: 10,
                    font: .system(size: 11, weight: .medium)
                ))
            }
        }
    }

    private func frameBinding(_ keyPath: WritableKeyPath<NormalizedRect, Double>) -> Binding<Double> {
        Binding(
            get: { (studio.selectedLayer?.frame[keyPath: keyPath] ?? 0) * 100 },
            set: { newValue in
                studio.updateSelectedFrame { frame in
                    frame[keyPath: keyPath] = newValue / 100
                }
            }
        )
    }

    private func appearanceSection(_ layer: Layer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Aparência")
            sliderRow(
                title: "Opacidade",
                value: Binding(
                    get: { studio.selectedLayer?.opacity ?? 1 },
                    set: { newValue in studio.updateSelected { $0.opacity = newValue } }
                ),
                range: 0...1,
                display: "\(Int(((studio.selectedLayer?.opacity ?? 1) * 100).rounded()))%"
            )
            if layer.kind != .group, layer.kind != .text {
                sliderRow(
                    title: "Cantos",
                    value: Binding(
                        get: { studio.selectedLayer?.cornerRadius ?? 0 },
                        set: { newValue in studio.updateSelected { $0.cornerRadius = newValue } }
                    ),
                    range: 0...80,
                    display: "\(Int((studio.selectedLayer?.cornerRadius ?? 0).rounded())) px"
                )
            }
        }
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, display: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                Spacer()
                Text(display)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.faint)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(Theme.paper)
        }
    }

    private func screenSection(_ layer: Layer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Tela")
            Button("Escolher conteúdo…") {
                studio.changeScreenContent(layer.id)
            }
            .buttonStyle(StudioButtonStyle(
                background: Theme.surface,
                foreground: Theme.paper,
                border: Theme.line,
                height: 28,
                horizontalPadding: 10,
                font: .system(size: 12, weight: .medium)
            ))
            if let error = studio.screenErrors[layer.id] {
                WarningBlock(message: error, pane: .screenRecording)
            } else if studio.screenNeedsContent.contains(layer.id) {
                Text("O conteúdo desta tela precisa ser escolhido de novo depois de reabrir o app.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Escolha uma janela, um app ou a tela inteira no seletor do sistema.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var groupHint: some View {
        Text("Arraste camadas para este grupo para organizá-las. Com o grupo selecionado, arraste no canvas para mover todas juntas e use os cantos para redimensionar o conjunto. A opacidade do grupo vale para tudo que está dentro dele.")
            .font(.system(size: 11))
            .foregroundStyle(Theme.faint)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func actionsSection(_ layer: Layer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Organizar")
            HStack(spacing: 6) {
                Button {
                    studio.moveLayerUp(layer.id)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(IconButtonStyle(size: 28, background: Theme.surface, border: Theme.line))
                .disabled(!studio.canMoveUp(layer.id))
                .help("Mover para cima")

                Button {
                    studio.moveLayerDown(layer.id)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(IconButtonStyle(size: 28, background: Theme.surface, border: Theme.line))
                .disabled(!studio.canMoveDown(layer.id))
                .help("Mover para baixo")

                Spacer()

                Button {
                    studio.removeLayer(layer.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(IconButtonStyle(size: 28, background: Theme.surface, border: Theme.line))
                .help("Excluir camada")
            }
        }
    }
}

private struct CameraSection: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var camera: CameraController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Câmera")
            if studio.availableCameras.isEmpty {
                Text("Nenhuma câmera encontrada.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
            } else {
                Picker("", selection: Binding(
                    get: { studio.cameraDeviceID ?? studio.availableCameras.first?.id ?? "" },
                    set: { studio.selectCamera($0) }
                )) {
                    ForEach(studio.availableCameras) { device in
                        Text(device.name).tag(device.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error = camera.errorMessage {
                WarningBlock(message: error, pane: .camera)
            }
        }
    }
}


private struct BrowserSection: View {
    @EnvironmentObject private var studio: Studio
    let layerID: UUID
    let currentURL: String?
    let backgroundMode: BrowserBackgroundMode

    @State private var draft = ""
    @State private var inputError: String?
    @FocusState private var urlFocused: Bool

    private var isInteractive: Bool {
        studio.browserInteractive.contains(layerID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Navegador")
            TextField("https://…", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Theme.paper)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(urlFocused || inputError != nil ? Theme.lineStrong : Theme.line, lineWidth: 1)
                )
                .focused($urlFocused)
                .onSubmit {
                    apply()
                }

            HStack(spacing: 6) {
                Button("Abrir") {
                    apply()
                }
                .buttonStyle(StudioButtonStyle(
                    background: Theme.paper,
                    foreground: Theme.ink,
                    height: 26,
                    horizontalPadding: 12,
                    font: .system(size: 11, weight: .medium)
                ))
                Button {
                    studio.reloadBrowser(layerID)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(IconButtonStyle(size: 26, background: Theme.surface, border: Theme.line))
                .disabled(currentURL == nil)
                .help("Recarregar página")

                Spacer(minLength: 0)

                Button(isInteractive ? "Recolher" : "Interagir") {
                    studio.toggleBrowserInteractive(layerID)
                }
                .buttonStyle(StudioButtonStyle(
                    background: isInteractive ? Theme.paper : Theme.surface,
                    foreground: isInteractive ? Theme.ink : Theme.paper,
                    border: isInteractive ? .clear : Theme.line,
                    height: 26,
                    horizontalPadding: 10,
                    font: .system(size: 11, weight: .medium)
                ))
                .disabled(currentURL == nil)
                .help(isInteractive ? "Recolher a janela e voltar a página para o canvas" : "Abrir a página numa janela para clicar e fazer login")
            }

            HStack(spacing: 8) {
                Text("Fundo")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Picker("", selection: Binding(
                    get: { backgroundMode },
                    set: { studio.setBrowserBackgroundMode(layerID, $0) }
                )) {
                    ForEach(BrowserBackgroundMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
            }
            .help("Original mostra a página como o site entrega. Transparente força o fundo da página transparente. Remover branco/preto aplica chroma key na cor escolhida, inclusive em textos e ícones dessa cor.")

            if let inputError {
                Text(inputError)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let error = studio.browserErrors[layerID] {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if currentURL == nil {
                Text("Cole a URL de um widget (LivePix, chat, meta) ou de qualquer página. O fundo transparente é preservado.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if studio.browserLoading.contains(layerID) {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Carregando página…")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.faint)
                }
            } else if backgroundMode == .removeWhite || backgroundMode == .removeBlack {
                Text("Chroma key ativo: os pixels da cor escolhida ficam transparentes, inclusive em textos e ícones. Use Interagir para fazer login.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if backgroundMode == .keep {
                Text("A página aparece como o site entrega. Se vier com fundo e você quiser um overlay, mude Fundo para Transparente ou Remover branco. Para login, use Interagir.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Precisa de login? Use Interagir para abrir a página numa janela e entrar com sua conta. O fundo transparente continua no canvas.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            draft = currentURL ?? ""
            if currentURL == nil {
                DispatchQueue.main.async {
                    urlFocused = true
                }
            }
        }
        .onChange(of: currentURL) { _, newValue in
            if !urlFocused {
                draft = newValue ?? ""
            }
        }
    }

    private func apply() {
        let message = studio.setBrowserURL(layerID, draft)
        inputError = message
        if message == nil {
            urlFocused = false
            if let normalized = studio.selectedLayer?.url {
                draft = normalized
            }
        }
    }
}

private struct TextSection: View {
    @EnvironmentObject private var studio: Studio
    let layerID: UUID

    private var layer: Layer? {
        studio.layers.layer(withID: layerID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Texto")
            TextField("Escreva o texto", text: Binding(
                get: { layer?.text ?? "" },
                set: { newValue in studio.updateLayer(layerID) { $0.text = newValue } }
            ), axis: .vertical)
            .lineLimit(1...4)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Tamanho")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Text("\(Int((layer?.textSize ?? 72).rounded())) px")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                }
                Slider(value: Binding(
                    get: { layer?.textSize ?? 72 },
                    set: { newValue in studio.updateLayer(layerID) { $0.textSize = newValue.rounded() } }
                ), in: 16...220, step: 1)
                .controlSize(.small)
                .tint(Theme.paper)
            }

            HStack(spacing: 8) {
                Text("Cor")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                Spacer(minLength: 0)
                Text("Negrito")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                Toggle("", isOn: Binding(
                    get: { layer?.textBold ?? true },
                    set: { newValue in studio.updateLayer(layerID) { $0.textBold = newValue } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Theme.paper)
            }

            Text("O texto fica centralizado na camada e acompanha o tamanho dela.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { (layer?.textColor ?? .white).swiftUIColor },
            set: { newColor in
                let nsColor = NSColor(newColor).usingColorSpace(.sRGB) ?? .white
                studio.updateLayer(layerID) { layer in
                    layer.textColor = RGBAColor(
                        red: Double(nsColor.redComponent),
                        green: Double(nsColor.greenComponent),
                        blue: Double(nsColor.blueComponent),
                        alpha: 1
                    )
                }
            }
        )
    }
}

private struct ImageSection: View {
    @EnvironmentObject private var studio: Studio
    let layerID: UUID
    let contentMode: LayerContentMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Imagem")
            Button("Escolher imagem…") {
                studio.replaceImage(layerID)
            }
            .buttonStyle(StudioButtonStyle(
                background: Theme.surface,
                foreground: Theme.paper,
                border: Theme.line,
                height: 28,
                horizontalPadding: 10,
                font: .system(size: 12, weight: .medium)
            ))

            HStack(spacing: 6) {
                Text("Encaixe")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                ForEach(LayerContentMode.allCases, id: \.self) { mode in
                    let selected = contentMode == mode
                    Button(mode.title) {
                        studio.setContentMode(layerID, mode)
                    }
                    .buttonStyle(StudioButtonStyle(
                        background: selected ? Theme.paper : Theme.surface,
                        foreground: selected ? Theme.ink : Theme.paper,
                        border: selected ? .clear : Theme.line,
                        height: 24,
                        horizontalPadding: 9,
                        font: .system(size: 11, weight: .medium)
                    ))
                }
            }

            Text("Ajustar mostra a imagem inteira; Preencher ocupa a camada e pode cortar as bordas.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
