import SwiftUI

enum Theme {
    static let ink = Color(hex: 0x0C0D0F)
    static let backdrop = Color(hex: 0x08090A)
    static let panel = Color(hex: 0x121416)
    static let surface = Color(hex: 0x1A1D20)
    static let surfaceHover = Color(hex: 0x23272B)
    static let line = Color.white.opacity(0.07)
    static let lineStrong = Color.white.opacity(0.14)
    static let paper = Color(hex: 0xECEAE4)
    static let muted = Color(hex: 0x8A8F95)
    static let faint = Color(hex: 0x5C6167)
    static let live = Color(hex: 0xFF4B36)
    static let liveDim = Color(hex: 0xFF4B36).opacity(0.14)
    static let warn = Color(hex: 0xE3A14A)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

struct StudioButtonStyle: ButtonStyle {
    var background: Color = Theme.paper
    var foreground: Color = Theme.ink
    var border: Color = .clear
    var height: CGFloat = 28
    var horizontalPadding: CGFloat = 12
    var font: Font = .system(size: 12, weight: .medium)

    func makeBody(configuration: Configuration) -> some View {
        StyledButtonBody(
            configuration: configuration,
            background: background,
            foreground: foreground,
            border: border,
            height: height,
            horizontalPadding: horizontalPadding,
            font: font
        )
    }

    private struct StyledButtonBody: View {
        let configuration: Configuration
        let background: Color
        let foreground: Color
        let border: Color
        let height: CGFloat
        let horizontalPadding: CGFloat
        let font: Font
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(font)
                .foregroundStyle(foreground)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.38)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 26
    var background: Color = .clear
    var foreground: Color = Theme.muted
    var border: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        StyledIconBody(configuration: configuration, size: size, background: background, foreground: foreground, border: border)
    }

    private struct StyledIconBody: View {
        let configuration: Configuration
        let size: CGFloat
        let background: Color
        let foreground: Color
        let border: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(background, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 1)
    }
}

struct VerticalHairline: View {
    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: 1)
    }
}

struct WindowDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
