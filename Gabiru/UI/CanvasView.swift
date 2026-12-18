import AppKit
import SwiftUI

struct CanvasView: View {
    @EnvironmentObject private var studio: Studio
    @State private var drag: DragState?

    private enum Corner {
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
    }

    private enum DragState {
        case move(id: UUID, startFrame: NormalizedRect, startPoint: CGPoint)
        case resize(id: UUID, corner: Corner, startFrame: NormalizedRect)
        case moveGroup(startBounds: NormalizedRect, startFrames: [UUID: NormalizedRect], startPoint: CGPoint)
        case resizeGroup(corner: Corner, startBounds: NormalizedRect, startFrames: [UUID: NormalizedRect])
    }

    var body: some View {
        GeometryReader { geo in
            let fitted = Self.fitRect(CGSize(width: 1920, height: 1080), in: geo.size, inset: 26)
            ZStack {
                Theme.backdrop
                if studio.layers.hasVisualLayers() {
                    canvasSurface(fitted: fitted)
                } else {
                    emptyState(fitted: fitted)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(dragGesture(fitted: fitted), including: studio.layers.hasVisualLayers() ? .all : .none)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: studio.selectedID) { _, _ in
            drag = nil
        }
    }

    private func canvasSurface(fitted: CGRect) -> some View {
        ZStack {
            PreviewMetalView(store: studio.compositor.preview)
                .frame(width: fitted.width, height: fitted.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if let selected = studio.selectedLayer,
                       studio.layers.isEffectivelyVisible(selected.id) {
                        if selected.isGroup {
                            if let bounds = groupBounds(for: selected) {
                                selectionOverlay(for: selected, frame: bounds, size: fitted.size)
                            }
                        } else {
                            selectionOverlay(for: selected, frame: selected.frame, size: fitted.size)
                        }
                    }
                }
                .allowsHitTesting(false)
                .position(x: fitted.midX, y: fitted.midY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func selectionOverlay(for layer: Layer, frame: NormalizedRect, size: CGSize) -> some View {
        let rect = CGRect(
            x: frame.x * size.width,
            y: frame.y * size.height,
            width: frame.width * size.width,
            height: frame.height * size.height
        )
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ]
        let labelY = rect.minY - 24 >= 4 ? rect.minY - 24 : rect.minY + 6
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .stroke(Theme.paper, lineWidth: 1.5)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)

            ForEach(Array(corners.enumerated()), id: \.offset) { _, point in
                Rectangle()
                    .fill(Theme.paper)
                    .frame(width: 7, height: 7)
                    .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1))
                    .position(x: point.x, y: point.y)
            }

            Text(layer.name)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .offset(x: max(4, rect.minX), y: labelY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func emptyState(fitted: CGRect) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: 1)
                )
                .overlay {
                    VStack(spacing: 12) {
                        VStack(spacing: 6) {
                            Text("Sua cena está vazia")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.paper.opacity(0.92))
                            Text("Adicione uma tela, uma câmera, um texto ou uma imagem para começar.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.muted)
                        }
                        HStack(spacing: 8) {
                            Button {
                                studio.addScreenLayer()
                            } label: {
                                Label("Tela", systemImage: "macwindow")
                            }
                            .buttonStyle(StudioButtonStyle())

                            Button {
                                studio.addCameraLayer()
                            } label: {
                                Label("Câmera", systemImage: "video")
                            }
                            .buttonStyle(StudioButtonStyle(
                                background: Theme.surface,
                                foreground: Theme.paper,
                                border: Theme.line
                            ))
                        }
                    }
                }
                .frame(width: fitted.width, height: fitted.height)
                .position(x: fitted.midX, y: fitted.midY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dragGesture(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard fitted.width > 0, fitted.height > 0 else { return }
                if drag == nil {
                    drag = beginDrag(at: value.startLocation, fitted: fitted)
                }
                guard let drag else { return }
                switch drag {
                case let .move(id, startFrame, startPoint):
                    let dx = Double((value.location.x - startPoint.x) / fitted.width)
                    let dy = Double((value.location.y - startPoint.y) / fitted.height)
                    var frame = startFrame
                    frame.x = startFrame.x + dx
                    frame.y = startFrame.y + dy
                    studio.updateLayerFrame(id, frame.clamped())
                case let .resize(id, corner, startFrame):
                    let keepAspect = NSEvent.modifierFlags.contains(.shift)
                    let frame = resizedFrame(
                        startFrame: startFrame,
                        corner: corner,
                        location: value.location,
                        fitted: fitted,
                        keepAspect: keepAspect
                    )
                    studio.updateLayerFrame(id, frame)
                case let .moveGroup(startBounds, startFrames, startPoint):
                    let rawDx = Double((value.location.x - startPoint.x) / fitted.width)
                    let rawDy = Double((value.location.y - startPoint.y) / fitted.height)
                    let dx = min(max(rawDx, -startBounds.x), 1 - (startBounds.x + startBounds.width))
                    let dy = min(max(rawDy, -startBounds.y), 1 - (startBounds.y + startBounds.height))
                    var frames: [UUID: NormalizedRect] = [:]
                    for (id, frame) in startFrames {
                        frames[id] = NormalizedRect(
                            x: frame.x + dx,
                            y: frame.y + dy,
                            width: frame.width,
                            height: frame.height
                        )
                    }
                    studio.updateLayerFrames(frames)
                case let .resizeGroup(corner, startBounds, startFrames):
                    let keepAspect = NSEvent.modifierFlags.contains(.shift)
                    let newBounds = resizedFrame(
                        startFrame: startBounds,
                        corner: corner,
                        location: value.location,
                        fitted: fitted,
                        keepAspect: keepAspect
                    )
                    let scaleX = newBounds.width / max(startBounds.width, 0.0001)
                    let scaleY = newBounds.height / max(startBounds.height, 0.0001)
                    var frames: [UUID: NormalizedRect] = [:]
                    for (id, frame) in startFrames {
                        frames[id] = NormalizedRect(
                            x: newBounds.x + (frame.x - startBounds.x) * scaleX,
                            y: newBounds.y + (frame.y - startBounds.y) * scaleY,
                            width: frame.width * scaleX,
                            height: frame.height * scaleY
                        ).clamped()
                    }
                    studio.updateLayerFrames(frames)
                }
            }
            .onEnded { _ in
                drag = nil
            }
    }

    private func beginDrag(at point: CGPoint, fitted: CGRect) -> DragState? {
        guard fitted.contains(point) else {
            studio.selectedID = nil
            return nil
        }
        let normalized = CGPoint(
            x: (point.x - fitted.minX) / fitted.width,
            y: (point.y - fitted.minY) / fitted.height
        )

        if let selected = studio.selectedLayer,
           studio.layers.isEffectivelyVisible(selected.id) {
            if selected.isGroup {
                if let bounds = groupBounds(for: selected) {
                    let rect = viewRect(for: bounds, fitted: fitted)
                    if let corner = cornerHit(point: point, rect: rect) {
                        return .resizeGroup(corner: corner, startBounds: bounds, startFrames: groupFrames(for: selected))
                    }
                    if bounds.contains(normalized) {
                        return .moveGroup(startBounds: bounds, startFrames: groupFrames(for: selected), startPoint: point)
                    }
                }
            } else {
                let rect = viewRect(for: selected.frame, fitted: fitted)
                if let corner = cornerHit(point: point, rect: rect) {
                    return .resize(id: selected.id, corner: corner, startFrame: selected.frame)
                }
                if selected.frame.contains(normalized) {
                    return .move(id: selected.id, startFrame: selected.frame, startPoint: point)
                }
            }
        }

        if let hit = studio.layers.topmostVisualLayer(at: normalized) {
            studio.selectedID = hit.id
            return .move(id: hit.id, startFrame: hit.frame, startPoint: point)
        }

        studio.selectedID = nil
        return nil
    }

    private func groupFrames(for group: Layer) -> [UUID: NormalizedRect] {
        var frames: [UUID: NormalizedRect] = [:]
        func walk(_ layers: [Layer]) {
            for layer in layers {
                guard layer.isVisible else { continue }
                if layer.isGroup {
                    walk(layer.children)
                } else {
                    frames[layer.id] = layer.frame
                }
            }
        }
        walk(group.children)
        return frames
    }

    private func groupBounds(for group: Layer) -> NormalizedRect? {
        let frames = groupFrames(for: group)
        guard let first = frames.values.first else { return nil }
        var minX = first.x
        var minY = first.y
        var maxX = first.x + first.width
        var maxY = first.y + first.height
        for frame in frames.values {
            minX = min(minX, frame.x)
            minY = min(minY, frame.y)
            maxX = max(maxX, frame.x + frame.width)
            maxY = max(maxY, frame.y + frame.height)
        }
        return NormalizedRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func viewRect(for frame: NormalizedRect, fitted: CGRect) -> CGRect {
        CGRect(
            x: fitted.minX + frame.x * fitted.width,
            y: fitted.minY + frame.y * fitted.height,
            width: frame.width * fitted.width,
            height: frame.height * fitted.height
        )
    }

    private func cornerHit(point: CGPoint, rect: CGRect) -> Corner? {
        let candidates: [(Corner, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY))
        ]
        var best: (Corner, CGFloat)?
        for (corner, center) in candidates {
            let distance = hypot(point.x - center.x, point.y - center.y)
            if distance <= 11, best == nil || distance < best!.1 {
                best = (corner, distance)
            }
        }
        return best?.0
    }

    private func resizedFrame(startFrame: NormalizedRect, corner: Corner, location: CGPoint, fitted: CGRect, keepAspect: Bool) -> NormalizedRect {
        let canvas = CGSize(width: 1920, height: 1080)
        let start = CGRect(
            x: startFrame.x * canvas.width,
            y: startFrame.y * canvas.height,
            width: startFrame.width * canvas.width,
            height: startFrame.height * canvas.height
        )
        let point = CGPoint(
            x: ((location.x - fitted.minX) / fitted.width) * canvas.width,
            y: ((location.y - fitted.minY) / fitted.height) * canvas.height
        )

        let anchor: CGPoint
        var maxWidth: CGFloat
        var maxHeight: CGFloat
        switch corner {
        case .bottomRight:
            anchor = CGPoint(x: start.minX, y: start.minY)
            maxWidth = canvas.width - anchor.x
            maxHeight = canvas.height - anchor.y
        case .topLeft:
            anchor = CGPoint(x: start.maxX, y: start.maxY)
            maxWidth = anchor.x
            maxHeight = anchor.y
        case .topRight:
            anchor = CGPoint(x: start.minX, y: start.maxY)
            maxWidth = canvas.width - anchor.x
            maxHeight = anchor.y
        case .bottomLeft:
            anchor = CGPoint(x: start.maxX, y: start.minY)
            maxWidth = anchor.x
            maxHeight = canvas.height - anchor.y
        }

        let minWidth: CGFloat = 72
        let minHeight: CGFloat = 48
        var width = min(max(abs(point.x - anchor.x), minWidth), maxWidth)
        var height = min(max(abs(point.y - anchor.y), minHeight), maxHeight)

        if keepAspect {
            let aspect = max(start.width / max(start.height, 1), 0.0001)
            if width / max(height, 1) > aspect {
                height = width / aspect
            } else {
                width = height * aspect
            }
            if width > maxWidth {
                width = maxWidth
                height = width / aspect
            }
            if height > maxHeight {
                height = maxHeight
                width = height * aspect
            }
            if width < minWidth {
                width = min(minWidth, maxWidth)
                height = min(width / aspect, maxHeight)
                width = height * aspect
            }
            if height < minHeight {
                height = min(minHeight, maxHeight)
                width = min(height * aspect, maxWidth)
                height = width / aspect
            }
        }

        let origin: CGPoint
        switch corner {
        case .bottomRight:
            origin = anchor
        case .topLeft:
            origin = CGPoint(x: anchor.x - width, y: anchor.y - height)
        case .topRight:
            origin = CGPoint(x: anchor.x, y: anchor.y - height)
        case .bottomLeft:
            origin = CGPoint(x: anchor.x - width, y: anchor.y)
        }

        return NormalizedRect(
            x: Double(origin.x / canvas.width),
            y: Double(origin.y / canvas.height),
            width: Double(width / canvas.width),
            height: Double(height / canvas.height)
        ).clamped()
    }

    private static func fitRect(_ source: CGSize, in bounds: CGSize, inset: CGFloat) -> CGRect {
        let available = CGSize(width: max(0, bounds.width - inset * 2), height: max(0, bounds.height - inset * 2))
        guard source.width > 0, source.height > 0, available.width > 0, available.height > 0 else { return .zero }
        let scale = min(available.width / source.width, available.height / source.height)
        let size = CGSize(
            width: (source.width * scale).rounded(.down),
            height: (source.height * scale).rounded(.down)
        )
        return CGRect(
            x: ((bounds.width - size.width) / 2).rounded(.down),
            y: ((bounds.height - size.height) / 2).rounded(.down),
            width: size.width,
            height: size.height
        )
    }
}
