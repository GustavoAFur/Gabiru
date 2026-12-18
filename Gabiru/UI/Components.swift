import AppKit
import SwiftUI

struct PanelHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum PrivacyPane {
    case microphone
    case camera
    case screenRecording

    var url: URL {
        let anchor: String
        switch self {
        case .microphone: anchor = "Privacy_Microphone"
        case .camera: anchor = "Privacy_Camera"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    func open() {
        NSWorkspace.shared.open(url)
    }
}

struct SectionLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NumberField: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let suffix: String

    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 12, alignment: .leading)
            HStack(spacing: 2) {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundStyle(Theme.paper)
                    .multilineTextAlignment(.trailing)
                    .focused($isFocused)
                Text(suffix)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(isFocused ? Theme.lineStrong : Theme.line, lineWidth: 1)
            )
        }
        .onAppear {
            text = format(value)
        }
        .onChange(of: value) { _, newValue in
            if !isFocused {
                text = format(newValue)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                commit()
            }
        }
        .onSubmit {
            commit()
        }
    }

    private func format(_ number: Double) -> String {
        String(Int(number.rounded()))
    }

    private func commit() {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        if let parsed = Double(normalized) {
            let clamped = min(max(parsed, range.lowerBound), range.upperBound)
            value = clamped
            text = format(clamped)
        } else {
            text = format(value)
        }
    }
}

struct MeterView: View {
    var level: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.line)
                Capsule()
                    .fill(Theme.paper)
                    .frame(width: level <= 0.001 ? 0 : max(2, geo.size.width * CGFloat(min(max(level, 0), 1))))
            }
        }
        .frame(width: 72, height: 4)
        .animation(.linear(duration: 0.08), value: level)
    }
}

struct WarningBlock: View {
    let message: String
    let pane: PrivacyPane

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.warn)
                    .padding(.top, 1)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Abrir Ajustes do Sistema…") {
                pane.open()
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

extension RGBAColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}
