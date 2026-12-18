import SwiftUI

struct AudioStrip: View {
    @EnvironmentObject private var studio: Studio

    var body: some View {
        MicrophoneControls(mic: studio.mic)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Theme.panel)
    }
}

private struct MicrophoneControls: View {
    @ObservedObject var mic: MicrophoneController

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: mic.isMuted ? "mic.slash.fill" : "mic.fill")
                .font(.system(size: 11))
                .foregroundStyle(mic.isMuted || !mic.isRunning ? Theme.faint : Theme.muted)
                .frame(width: 16)

            micPicker

            if !mic.isRunning, let error = mic.errorMessage {
                Button("Abrir Ajustes…") {
                    PrivacyPane.microphone.open()
                }
                .buttonStyle(StudioButtonStyle(
                    background: Theme.surface,
                    foreground: Theme.paper,
                    border: Theme.line,
                    height: 24,
                    horizontalPadding: 8,
                    font: .system(size: 10.5, weight: .medium)
                ))
                Button("Tentar de novo") {
                    Task { await mic.requestAndStart() }
                }
                .buttonStyle(StudioButtonStyle(
                    background: .clear,
                    foreground: Theme.muted,
                    border: Theme.line,
                    height: 24,
                    horizontalPadding: 8,
                    font: .system(size: 10.5, weight: .medium)
                ))
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(error)
            } else {
                MeterView(level: mic.isMuted ? 0 : mic.level)
                Slider(value: Binding(
                    get: { mic.volume },
                    set: { mic.setVolume($0) }
                ), in: 0...1)
                .controlSize(.mini)
                .frame(width: 86)
                .disabled(!mic.isRunning)
                Text("\(Int((mic.volume * 100).rounded()))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 32, alignment: .trailing)
                Button {
                    mic.setMuted(!mic.isMuted)
                } label: {
                    Image(systemName: mic.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(mic.isMuted ? Theme.faint : Theme.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!mic.isRunning)
                .help(mic.isMuted ? "Reativar som" : "Silenciar")
            }

            Rectangle()
                .fill(Theme.line)
                .frame(width: 1, height: 16)

            SystemAudioButton()

            Spacer(minLength: 0)

            Text("1920 × 1080 · 30 fps")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.faint)
        }
    }

    private var micPicker: some View {
        Menu {
            ForEach(mic.availableMics) { option in
                Button {
                    mic.selectMicrophone(option.id)
                } label: {
                    if option.id == mic.selectedMicID {
                        Label(option.name, systemImage: "checkmark")
                    } else {
                        Text(option.name)
                    }
                }
            }
            if mic.availableMics.isEmpty {
                Text("Nenhum microfone encontrado")
            }
            Divider()
            Button("Atualizar lista") {
                mic.reloadMics()
            }
        } label: {
            HStack(spacing: 4) {
                Text(mic.selectedMicName ?? "Microfone")
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.muted)
            .frame(width: 150, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Escolher microfone")
    }
}


private struct SystemAudioButton: View {
    @EnvironmentObject private var studio: Studio
    @State private var isPresented = false

    private var isMuted: Bool {
        studio.systemAudioMuted || studio.systemAudioVolume <= 0.001
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "music.note")
                .font(.system(size: 11))
                .foregroundStyle(isMuted ? Theme.faint : Theme.muted)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isMuted ? "Áudio do sistema (silenciado)" : "Áudio do sistema")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            SystemAudioPopover()
                .environmentObject(studio)
                .preferredColorScheme(.dark)
        }
    }
}

private struct SystemAudioPopover: View {
    @EnvironmentObject private var studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Som do sistema")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                Spacer()
                Button(studio.systemAudioMuted ? "Reativar" : "Silenciar") {
                    studio.systemAudioMuted.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.muted)
            }

            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.1")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
                Slider(value: $studio.systemAudioVolume, in: 0...1)
                    .controlSize(.small)
                    .tint(Theme.paper)
                Text("\(Int((studio.systemAudioVolume * 100).rounded()))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 32, alignment: .trailing)
            }
            .opacity(studio.systemAudioMuted ? 0.5 : 1)

            Text("Captura o áudio do conteúdo exibido na tela, junto com o som dos widgets. Misturado ao microfone na transmissão.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 260)
        .background(Theme.panel)
    }
}
