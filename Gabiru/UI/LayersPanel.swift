import SwiftUI
import UniformTypeIdentifiers

struct LayersPanel: View {
    @EnvironmentObject private var studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScenesSection()
            Hairline()
            PanelHeader(title: "Camadas")

            if studio.layers.isEmpty {
                Text("As camadas da sua cena aparecem aqui. Adicione uma tela, uma câmera, uma página web ou um grupo.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.faint)
                    .lineSpacing(2)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        LayerTree(layers: studio.layers, depth: 0)
                        RootDropZone()
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }

            if let notice = studio.captureNotice {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.warn)
                    Text(notice)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        studio.dismissCaptureNotice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.faint)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            Hairline()
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    AddLayerButton(title: "Tela", symbol: "macwindow") {
                        studio.addScreenLayer()
                    }
                    AddLayerButton(title: "Câmera", symbol: "video") {
                        studio.addCameraLayer()
                    }
                    AddLayerButton(title: "Web", symbol: "globe") {
                        studio.addBrowserLayer()
                    }
                }
                HStack(spacing: 6) {
                    AddLayerButton(title: "Texto", symbol: "textformat") {
                        studio.addTextLayer()
                    }
                    AddLayerButton(title: "Imagem", symbol: "photo") {
                        studio.addImageLayer()
                    }
                    AddLayerButton(title: "Grupo", symbol: "folder") {
                        studio.addGroupLayer()
                    }
                }
            }
            .padding(10)
        }
        .background(Theme.panel)
    }
}

private struct AddLayerButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .regular))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(StudioButtonStyle(
            background: Theme.surface,
            foreground: Theme.paper,
            border: Theme.line,
            height: 44,
            horizontalPadding: 0
        ))
        .help("Adicionar \(title.lowercased())")
    }
}

private struct LayerTree: View {
    let layers: [Layer]
    let depth: Int

    var body: some View {
        ForEach(layers) { layer in
            LayerRow(layer: layer, depth: depth)
            if layer.isGroup, !layer.children.isEmpty {
                LayerTree(layers: layer.children, depth: depth + 1)
            }
        }
    }
}

private struct LayerRow: View {
    @EnvironmentObject private var studio: Studio
    let layer: Layer
    let depth: Int
    @State private var isDropTarget = false

    private var isSelected: Bool {
        studio.selectedID == layer.id
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: layer.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? Theme.paper : Theme.muted)
                .frame(width: 16)
            Text(layer.name)
                .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(layer.isVisible ? Theme.paper : Theme.faint)
                .lineLimit(1)
            Spacer(minLength: 4)
            if studio.screenErrors[layer.id] != nil || studio.browserErrors[layer.id] != nil || studio.screenNeedsContent.contains(layer.id) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.warn)
            }
            Button {
                studio.setVisibility(layer.id, visible: !layer.isVisible)
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .font(.system(size: 11))
                    .foregroundStyle(layer.isVisible ? Theme.muted : Theme.faint)
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(layer.isVisible ? "Ocultar camada" : "Mostrar camada")
        }
        .padding(.leading, 8 + CGFloat(depth) * 14)
        .padding(.trailing, 6)
        .frame(height: 30)
        .background(
            isSelected ? Theme.surface : (isDropTarget ? Theme.liveDim : Color.clear),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(isDropTarget ? Theme.paper.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onTapGesture {
            studio.selectedID = layer.id
        }
        .contextMenu {
            Button("Mover para cima") { studio.moveLayerUp(layer.id) }
                .disabled(!studio.canMoveUp(layer.id))
            Button("Mover para baixo") { studio.moveLayerDown(layer.id) }
                .disabled(!studio.canMoveDown(layer.id))
            Divider()
            Button("Excluir", role: .destructive) { studio.removeLayer(layer.id) }
        }
        .onDrag {
            NSItemProvider(object: layer.id.uuidString as NSString)
        }
        .onDrop(of: [UTType.plainText], delegate: LayerDropDelegate(studio: studio, targetID: layer.id, isTargeted: $isDropTarget))
    }
}

private struct LayerDropDelegate: DropDelegate {
    let studio: Studio
    let targetID: UUID
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let string = object as? String, let id = UUID(uuidString: string) else { return }
            Task { @MainActor in
                studio.dropLayer(id, onto: targetID)
            }
        }
        return true
    }
}

private struct RootDropZone: View {
    @EnvironmentObject private var studio: Studio
    @State private var isTargeted = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(height: 34)
            .overlay(alignment: .top) {
                if isTargeted {
                    Rectangle()
                        .fill(Theme.paper)
                        .frame(height: 2)
                        .padding(.horizontal, 6)
                }
            }
            .onDrop(of: [UTType.plainText], delegate: RootDropDelegate(studio: studio, isTargeted: $isTargeted))
    }
}

private struct RootDropDelegate: DropDelegate {
    let studio: Studio
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let string = object as? String, let id = UUID(uuidString: string) else { return }
            Task { @MainActor in
                studio.dropLayerAtRoot(id)
            }
        }
        return true
    }
}
