import SwiftUI

struct RootView: View {
    @EnvironmentObject private var studio: Studio

    var body: some View {
        VStack(spacing: 0) {
            TopBar(streamer: studio.streamer)
            Hairline()
            StreamErrorBanner(streamer: studio.streamer)
            HStack(spacing: 0) {
                LayersPanel()
                    .frame(width: 236)
                    .sheet(isPresented: $studio.isScreenPickerPresented, onDismiss: {
                        studio.handleScreenPickerDismissed()
                    }) {
                        ScreenPickerSheet()
                            .environmentObject(studio)
                    }
                VerticalHairline()
                VStack(spacing: 0) {
                    CanvasView()
                    Hairline()
                    AudioStrip()
                }
                VerticalHairline()
                InspectorPanel()
                    .frame(width: 248)
            }
        }
        .background(Theme.ink)
        .foregroundStyle(Theme.paper)
        .preferredColorScheme(.dark)
        .tint(Theme.paper)
        .frame(minWidth: 1000, minHeight: 640)
        .sheet(isPresented: $studio.isSettingsPresented, onDismiss: {
            studio.handleSettingsDismissed()
        }) {
            StreamSettingsSheet()
                .environmentObject(studio)
        }
    }
}

private struct TopBar: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var streamer: StreamController

    var body: some View {
        HStack(spacing: 10) {
            TallyDot(state: streamer.state)
            Text("Gabiru")
                .font(.system(size: 13, weight: .semibold))
                .tracking(-0.1)
            Spacer(minLength: 0)
            statusCenter
            Spacer(minLength: 0)
            Button {
                studio.openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(IconButtonStyle())
            .disabled(streamer.state == .connecting || streamer.isLive)
            .help(streamer.isLive || streamer.state == .connecting ? "Encerre a transmissão para alterar os ajustes." : "Ajustes da transmissão")

            streamButton
        }
        .padding(.leading, 78)
        .padding(.trailing, 12)
        .frame(height: 42)
        .background(WindowDragView())
    }

    @ViewBuilder
    private var statusCenter: some View {
        switch streamer.state {
        case .live:
            if let startedAt = streamer.startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Self.timecode(context.date.timeIntervalSince(startedAt)))
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.paper)
                }
            }
        case .connecting:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                    .tint(Theme.muted)
                Text("Conectando…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
        case .idle, .failed:
            Text("00:00:00")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
        }
    }

    @ViewBuilder
    private var streamButton: some View {
        switch streamer.state {
        case .idle, .failed:
            Button {
                Task { await studio.startStreaming() }
            } label: {
                Text("Transmitir")
                    .frame(minWidth: 62)
            }
            .buttonStyle(StudioButtonStyle())
            .help("Iniciar a transmissão")
        case .connecting:
            Button {
            } label: {
                Text("Conectando…")
            }
            .buttonStyle(StudioButtonStyle())
            .disabled(true)
        case .live:
            Button {
                Task { await studio.stopStreaming() }
            } label: {
                Text("Encerrar")
                    .frame(minWidth: 62)
            }
            .buttonStyle(StudioButtonStyle(background: Theme.live, foreground: .white))
            .help("Encerrar a transmissão")
        }
    }

    private static func timecode(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}

private struct TallyDot: View {
    let state: StreamController.State

    var body: some View {
        ZStack {
            switch state {
            case .live:
                Circle()
                    .fill(Theme.live)
                    .frame(width: 9, height: 9)
                    .shadow(color: Theme.live.opacity(0.8), radius: 4)
            case .connecting:
                Circle()
                    .strokeBorder(Theme.live.opacity(0.85), lineWidth: 1.5)
                    .frame(width: 9, height: 9)
                Circle()
                    .fill(Theme.live.opacity(0.6))
                    .frame(width: 3.5, height: 3.5)
            case .idle, .failed:
                Circle()
                    .strokeBorder(Theme.muted, lineWidth: 1.5)
                    .frame(width: 9, height: 9)
            }
        }
        .frame(width: 12, height: 12)
    }
}

private struct StreamErrorBanner: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var streamer: StreamController

    var body: some View {
        if case .failed(let message) = streamer.state {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.live)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.paper)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Ajustes") {
                        studio.openSettings()
                    }
                    .buttonStyle(StudioButtonStyle(
                        background: Theme.surface,
                        foreground: Theme.paper,
                        border: Theme.line,
                        height: 24,
                        horizontalPadding: 10,
                        font: .system(size: 11, weight: .medium)
                    ))
                    Button {
                        studio.dismissStreamError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Fechar aviso")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Theme.live.opacity(0.12))
                Hairline()
            }
        }
    }
}
