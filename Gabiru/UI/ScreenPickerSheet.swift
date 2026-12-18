import AppKit
import ScreenCaptureKit
import SwiftUI

struct ScreenPickerSheet: View {
    @EnvironmentObject private var studio: Studio

    @State private var displays: [DisplayItem] = []
    @State private var windows: [WindowItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isPermissionError = false

    private struct DisplayItem: Identifiable {
        let id: CGDirectDisplayID
        let name: String
        let width: Int
        let height: Int
        let isMain: Bool
        let display: SCDisplay
    }

    private struct WindowItem: Identifiable {
        let id: CGWindowID
        let title: String
        let appName: String
        let icon: NSImage?
        let isOnScreen: Bool
        let window: SCWindow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Escolher tela ou janela")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    load()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .disabled(isLoading)
                .help("Atualizar lista")

                Button {
                    studio.cancelScreenPicker()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("Fechar")
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Carregando telas e janelas…")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.warn)
                            .padding(.top, 1)
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.paper.opacity(0.92))
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Button("Abrir Ajustes do Sistema…") {
                            PrivacyPane.screenRecording.open()
                        }
                        .buttonStyle(StudioButtonStyle(
                            background: Theme.surface,
                            foreground: Theme.paper,
                            border: Theme.line,
                            height: 26,
                            horizontalPadding: 10,
                            font: .system(size: 11, weight: .medium)
                        ))
                        if isPermissionError {
                            Button("Reiniciar o Gabiru") {
                                relaunchApp()
                            }
                            .buttonStyle(StudioButtonStyle(
                                background: Theme.paper,
                                foreground: Theme.ink,
                                height: 26,
                                horizontalPadding: 10,
                                font: .system(size: 11, weight: .medium)
                            ))
                            .help("Feche e abra o Gabiru para a permissão de gravação de tela passar a valer")
                        } else {
                            Button("Tentar de novo") {
                                load()
                            }
                            .buttonStyle(StudioButtonStyle(
                                background: .clear,
                                foreground: Theme.muted,
                                border: Theme.line,
                                height: 26,
                                horizontalPadding: 10,
                                font: .system(size: 11, weight: .medium)
                            ))
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !displays.isEmpty {
                            sectionTitle("Tela inteira")
                            ForEach(displays) { item in
                                displayRow(item)
                            }
                        }
                        if !windows.isEmpty {
                            sectionTitle("Janelas abertas")
                                .padding(.top, displays.isEmpty ? 0 : 12)
                            ForEach(windows) { item in
                                windowRow(item)
                            }
                        }
                        if displays.isEmpty, windows.isEmpty {
                            Text("Nenhuma tela ou janela disponível para capturar.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.faint)
                                .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                }
            }
        }
        .frame(width: 440, height: 520)
        .background(Theme.panel)
        .foregroundStyle(Theme.paper)
        .preferredColorScheme(.dark)
        .onAppear {
            load()
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func displayRow(_ item: DisplayItem) -> some View {
        Button {
            let filter = SCContentFilter(display: item.display, excludingWindows: [])
            studio.completeScreenPicker(filter: filter)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "display")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.paper)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.paper)
                        .lineLimit(1)
                    Text("Tela inteira · \(item.width) × \(item.height)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.faint)
                }
                Spacer(minLength: 0)
                if item.isMain {
                    Text("Principal")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                }
            }
        }
        .buttonStyle(PickerRowButtonStyle())
    }

    private func windowRow(_ item: WindowItem) -> some View {
        Button {
            let filter = SCContentFilter(desktopIndependentWindow: item.window)
            studio.completeScreenPicker(filter: filter)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let icon = item.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "macwindow")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.paper)
                    }
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.paper)
                        .lineLimit(1)
                    Text(item.appName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(PickerRowButtonStyle())
    }

    private func load() {
        isLoading = true
        errorMessage = nil
        isPermissionError = false
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                let ownPID = ProcessInfo.processInfo.processIdentifier
                let ownBundle = Bundle.main.bundleIdentifier
                let mainDisplayID = CGMainDisplayID()
                let names = Self.screenNamesByDisplayID()

                let displayItems = content.displays
                    .sorted { first, second in
                        if (first.displayID == mainDisplayID) != (second.displayID == mainDisplayID) {
                            return first.displayID == mainDisplayID
                        }
                        return first.displayID < second.displayID
                    }
                    .map { display in
                        DisplayItem(
                            id: display.displayID,
                            name: names[display.displayID] ?? "Tela \(display.displayID)",
                            width: display.width,
                            height: display.height,
                            isMain: display.displayID == mainDisplayID,
                            display: display
                        )
                    }

                let windowItems = content.windows.compactMap { window -> WindowItem? in
                    guard let app = window.owningApplication else { return nil }
                    if let ownBundle, app.bundleIdentifier == ownBundle { return nil }
                    if app.processID == ownPID { return nil }
                    if window.windowLayer != 0 { return nil }
                    guard window.frame.width >= 160, window.frame.height >= 100 else { return nil }
                    let appName = app.applicationName.isEmpty ? "App" : app.applicationName
                    let title = (window.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    // Janelas em outro Space ou em tela cheia chegam com isOnScreen = false,
                    // mas continuam capturáveis se tiverem título.
                    guard window.isOnScreen || !title.isEmpty else { return nil }
                    let icon = NSRunningApplication(processIdentifier: app.processID)?.icon
                    return WindowItem(
                        id: window.windowID,
                        title: title.isEmpty ? appName : title,
                        appName: appName,
                        icon: icon,
                        isOnScreen: window.isOnScreen,
                        window: window
                    )
                }
                .sorted { first, second in
                    if first.isOnScreen != second.isOnScreen {
                        return first.isOnScreen
                    }
                    let byApp = first.appName.localizedCaseInsensitiveCompare(second.appName)
                    if byApp == .orderedSame {
                        return first.title.localizedCaseInsensitiveCompare(second.title) == .orderedAscending
                    }
                    return byApp == .orderedAscending
                }

                displays = displayItems
                windows = Array(windowItems.prefix(150))
                isLoading = false
            } catch {
                isPermissionError = Self.isPermissionError(error)
                errorMessage = Self.friendlyMessage(for: error)
                isLoading = false
            }
        }
    }

    private func relaunchApp() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == SCStreamErrorDomain && nsError.code == -3801
    }

    private static func screenNamesByDisplayID() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                names[CGDirectDisplayID(number.uint32Value)] = screen.localizedName
            }
        }
        return names
    }

    private static func friendlyMessage(for error: Error) -> String {
        if isPermissionError(error) {
            return "A gravação de tela não está liberada para esta versão do Gabiru. Abra os Ajustes do Sistema, remova o Gabiru antigo com o botão − (ou desligue e ligue a chave) em Privacidade e Segurança › Gravação do Áudio do Sistema e da Tela, ative o Gabiru de novo e clique em Reiniciar o Gabiru."
        }
        return "Não foi possível listar telas e janelas. \(error.localizedDescription)"
    }
}

private struct PickerRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(height: 42)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                configuration.isPressed ? Theme.surface : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
