import CoreGraphics
import Foundation

struct NormalizedRect: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

    func contains(_ point: CGPoint) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }

    func clamped() -> NormalizedRect {
        var copy = self
        copy.width = min(max(copy.width, 0.04), 1)
        copy.height = min(max(copy.height, 0.04), 1)
        copy.x = min(max(copy.x, 0), 1 - copy.width)
        copy.y = min(max(copy.y, 0), 1 - copy.height)
        return copy
    }
}

enum KeyColor: String, Codable, Sendable {
    case none
    case white
    case black
}

enum BrowserBackgroundMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case keep
    case transparent
    case removeWhite
    case removeBlack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .keep: return "Original"
        case .transparent: return "Transparente"
        case .removeWhite: return "Remover branco"
        case .removeBlack: return "Remover preto"
        }
    }

    var usesTransparencyScript: Bool {
        self == .transparent
    }

    var keyColor: KeyColor {
        switch self {
        case .removeWhite: return .white
        case .removeBlack: return .black
        case .keep, .transparent: return .none
        }
    }
}

enum LayerKind: String, Codable, Sendable {
    case screen
    case camera
    case browser
    case text
    case image
    case group
}

enum LayerContentMode: String, Codable, Sendable, CaseIterable {
    case fill
    case fit

    var title: String {
        switch self {
        case .fill: return "Preencher"
        case .fit: return "Ajustar"
        }
    }
}

struct RGBAColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    static let white = RGBAColor(red: 1, green: 1, blue: 1, alpha: 1)
}

struct Layer: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var kind: LayerKind
    var isVisible = true
    var frame: NormalizedRect = .full
    var opacity: Double = 1
    var cornerRadius: Double = 0
    var url: String?
    var backgroundMode: BrowserBackgroundMode = .keep
    var text: String?
    var textSize: Double = 72
    var textColor: RGBAColor = .white
    var textBold: Bool = true
    var imageFile: String?
    var contentMode: LayerContentMode = .fill
    var children: [Layer] = []

    var isGroup: Bool { kind == .group }

    var symbolName: String {
        switch kind {
        case .screen: return "macwindow"
        case .camera: return "video"
        case .browser: return "globe"
        case .text: return "textformat"
        case .image: return "photo"
        case .group: return "folder"
        }
    }

    var subtreeIDs: [UUID] {
        [id] + children.flatMap(\.subtreeIDs)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, isVisible, frame, opacity, cornerRadius, url, backgroundMode
        case text, textSize, textColor, textBold, imageFile, contentMode, children
    }

    init(
        id: UUID = UUID(),
        name: String,
        kind: LayerKind,
        isVisible: Bool = true,
        frame: NormalizedRect = .full,
        opacity: Double = 1,
        cornerRadius: Double = 0,
        url: String? = nil,
        backgroundMode: BrowserBackgroundMode = .keep,
        text: String? = nil,
        textSize: Double = 72,
        textColor: RGBAColor = .white,
        textBold: Bool = true,
        imageFile: String? = nil,
        contentMode: LayerContentMode = .fill,
        children: [Layer] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isVisible = isVisible
        self.frame = frame
        self.opacity = opacity
        self.cornerRadius = cornerRadius
        self.url = url
        self.backgroundMode = backgroundMode
        self.text = text
        self.textSize = textSize
        self.textColor = textColor
        self.textBold = textBold
        self.imageFile = imageFile
        self.contentMode = contentMode
        self.children = children
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(LayerKind.self, forKey: .kind)
        isVisible = try container.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        frame = try container.decodeIfPresent(NormalizedRect.self, forKey: .frame) ?? .full
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
        url = try container.decodeIfPresent(String.self, forKey: .url)
        backgroundMode = try container.decodeIfPresent(BrowserBackgroundMode.self, forKey: .backgroundMode) ?? .keep
        text = try container.decodeIfPresent(String.self, forKey: .text)
        textSize = try container.decodeIfPresent(Double.self, forKey: .textSize) ?? 72
        textColor = try container.decodeIfPresent(RGBAColor.self, forKey: .textColor) ?? .white
        textBold = try container.decodeIfPresent(Bool.self, forKey: .textBold) ?? true
        imageFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
        contentMode = try container.decodeIfPresent(LayerContentMode.self, forKey: .contentMode) ?? .fill
        children = try container.decodeIfPresent([Layer].self, forKey: .children) ?? []
    }
}

struct RenderItem: Sendable {
    enum Source: Sendable {
        case screen(UUID)
        case camera
        case browser(UUID)
        case overlay(UUID)
    }

    let source: Source
    let frame: NormalizedRect
    let opacity: Double
    let cornerRadius: Double
    let keyColor: KeyColor
    let contentMode: LayerContentMode
}

extension Array where Element == Layer {
    func layer(withID id: UUID) -> Layer? {
        for layer in self {
            if layer.id == id { return layer }
            if let match = layer.children.layer(withID: id) { return match }
        }
        return nil
    }

    func containsLayer(_ id: UUID) -> Bool {
        layer(withID: id) != nil
    }

    func hasVisualLayers() -> Bool {
        contains { $0.kind != .group || $0.children.hasVisualLayers() }
    }

    func containsKind(_ kind: LayerKind) -> Bool {
        contains { $0.kind == kind || $0.children.containsKind(kind) }
    }

    func parentID(of id: UUID) -> UUID? {
        for layer in self {
            if layer.children.contains(where: { $0.id == id }) { return layer.id }
            if let found = layer.children.parentID(of: id) { return found }
        }
        return nil
    }

    func siblings(of id: UUID) -> (parent: UUID?, index: Int)? {
        for (index, layer) in enumerated() {
            if layer.id == id { return (nil, index) }
            if let found = layer.children.siblings(of: id) {
                return (found.parent ?? layer.id, found.index)
            }
        }
        return nil
    }

    @discardableResult
    mutating func updateLayer(_ id: UUID, _ transform: (inout Layer) -> Void) -> Bool {
        for index in indices {
            if self[index].id == id {
                transform(&self[index])
                return true
            }
            if self[index].children.updateLayer(id, transform) { return true }
        }
        return false
    }

    @discardableResult
    mutating func removeLayer(_ id: UUID) -> Layer? {
        for index in indices {
            if self[index].id == id { return remove(at: index) }
            if let removed = self[index].children.removeLayer(id) { return removed }
        }
        return nil
    }

    mutating func insertLayer(_ layer: Layer, into parentID: UUID?, at index: Int) {
        if let parentID, updateLayer(parentID, { parent in
            parent.children.insert(layer, at: Swift.min(Swift.max(index, 0), parent.children.count))
        }) {
            return
        }
        insert(layer, at: Swift.min(Swift.max(index, 0), count))
    }

    mutating func moveLayer(_ id: UUID, by offset: Int) {
        guard let info = siblings(of: id) else { return }
        let target = info.index + offset
        if let parent = info.parent {
            updateLayer(parent) { parent in
                guard parent.children.indices.contains(target) else { return }
                parent.children.swapAt(info.index, target)
            }
        } else {
            guard indices.contains(target) else { return }
            swapAt(info.index, target)
        }
    }

    func isEffectivelyVisible(_ id: UUID) -> Bool {
        func walk(_ layers: [Layer], parentVisible: Bool) -> Bool? {
            for layer in layers {
                let visible = parentVisible && layer.isVisible
                if layer.id == id { return visible }
                if let found = walk(layer.children, parentVisible: visible) { return found }
            }
            return nil
        }
        return walk(self, parentVisible: true) ?? false
    }

    func topmostVisualLayer(at point: CGPoint) -> Layer? {
        for layer in self {
            guard layer.isVisible else { continue }
            if layer.isGroup {
                if let match = layer.children.topmostVisualLayer(at: point) { return match }
            } else if layer.frame.contains(point) {
                return layer
            }
        }
        return nil
    }

    func renderItems() -> [RenderItem] {
        var items: [RenderItem] = []

        func walk(_ layers: [Layer], opacity: Double) {
            for layer in layers.reversed() {
                guard layer.isVisible else { continue }
                let effective = opacity * layer.opacity
                if layer.isGroup {
                    walk(layer.children, opacity: effective)
                } else if effective > 0.001 {
                    let source: RenderItem.Source
                    switch layer.kind {
                    case .screen:
                        source = .screen(layer.id)
                    case .browser:
                        source = .browser(layer.id)
                    case .text, .image:
                        source = .overlay(layer.id)
                    case .camera:
                        source = .camera
                    case .group:
                        continue
                    }
                    let contentMode: LayerContentMode
                    switch layer.kind {
                    case .text:
                        contentMode = .fit
                    case .image:
                        contentMode = layer.contentMode
                    default:
                        contentMode = .fill
                    }
                    items.append(RenderItem(
                        source: source,
                        frame: layer.frame,
                        opacity: effective,
                        cornerRadius: layer.cornerRadius,
                        keyColor: layer.kind == .browser ? layer.backgroundMode.keyColor : .none,
                        contentMode: contentMode
                    ))
                }
            }
        }

        walk(self, opacity: 1)
        return items
    }
}
