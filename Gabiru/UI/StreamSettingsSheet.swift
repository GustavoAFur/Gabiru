import SwiftUI

struct StreamSettingsSheet: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var revealKey = false
    @State private var validation: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case url
        case key
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                Text("Transmissão")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("Fechar")
            }

            if let notice = studio.settingsNotice {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.warn)
                        .padding(.top, 1)
                    Text(notice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.paper.opacity(0.92))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Destino")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                HStack(spacing: 6) {
                    ForEach(StreamDestination.allCases) { destination in
                        let selected = studio.streamDestination == destination
                        Button {
                            validation = nil
                            studio.selectDestination(destination)
                        } label: {
                            Text(destination.title)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(StudioButtonStyle(
                            background: selected ? Theme.paper : Theme.ink,
                            foreground: selected ? Theme.ink : Theme.paper,
                            border: selected ? .clear : Theme.line,
                            height: 28,
                            horizontalPadding: 8,
                            font: .system(size: 11.5, weight: .medium)
                        ))
                    }
                }
                Text("Cada destino guarda a própria URL, chave e qualidade.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.faint)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Endereço RTMP")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                TextField(studio.streamDestination.defaultURL ?? "rtmps://…", text: $studio.streamURL)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.paper)
                    .focused($focusedField, equals: .url)
                    .onSubmit {
                        validateAndSave()
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(focusedField == .url ? Theme.lineStrong : Theme.line, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Chave da transmissão")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                HStack(spacing: 6) {
                    Group {
                        if revealKey {
                            TextField("xxxx-xxxx-xxxx-xxxx", text: $studio.streamKey)
                        } else {
                            SecureField("xxxx-xxxx-xxxx-xxxx", text: $studio.streamKey)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.paper)
                    .focused($focusedField, equals: .key)
                    .onSubmit {
                        validateAndSave()
                    }

                    Button {
                        revealKey.toggle()
                    } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(revealKey ? "Ocultar chave" : "Mostrar chave")
                }
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(focusedField == .key ? Theme.lineStrong : Theme.line, lineWidth: 1)
                )
            }

            Text(studio.streamDestination.hint + " A chave fica salva localmente na pasta do app, com permissão restrita ao seu usuário.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Qualidade")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                HStack(spacing: 6) {
                    ForEach(StreamResolution.allCases) { option in
                        let selected = studio.streamResolution == option
                        Button {
                            studio.streamResolution = option
                        } label: {
                            VStack(spacing: 2) {
                                Text(option.title)
                                    .font(.system(size: 12, weight: .medium))
                                Text(option.detail)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(selected ? Theme.ink.opacity(0.62) : Theme.faint)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(StudioButtonStyle(
                            background: selected ? Theme.paper : Theme.ink,
                            foreground: selected ? Theme.ink : Theme.paper,
                            border: selected ? .clear : Theme.line,
                            height: 46,
                            horizontalPadding: 8
                        ))
                    }
                }
            }

            if let validation {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.warn)
                        .padding(.top, 1)
                    Text(validation)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                .buttonStyle(StudioButtonStyle(
                    background: Theme.surface,
                    foreground: Theme.paper,
                    border: Theme.line,
                    height: 28,
                    horizontalPadding: 14
                ))
                Button("Salvar") {
                    validateAndSave()
                }
                .buttonStyle(StudioButtonStyle(height: 28, horizontalPadding: 16))
            }
        }
        .padding(22)
        .frame(width: 460)
        .background(Theme.panel)
        .foregroundStyle(Theme.paper)
        .preferredColorScheme(.dark)
        .onAppear {
            validation = nil
            if studio.streamURL.isEmpty {
                studio.streamURL = StreamSettings.defaultURL
            }
        }
    }

    private func validateAndSave() {
        do {
            _ = try RTMPEndpoint.parse(urlText: studio.streamURL, keyText: studio.streamKey)
        } catch {
            validation = error.localizedDescription
            return
        }
        validation = nil
        studio.streamURL = studio.streamURL.trimmingCharacters(in: .whitespacesAndNewlines)
        studio.streamKey = studio.streamKey.trimmingCharacters(in: .whitespacesAndNewlines)
        studio.persistStreamSettings()
        dismiss()
    }
}
