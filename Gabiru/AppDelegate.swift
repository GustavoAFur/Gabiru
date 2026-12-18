import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var closeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.attachToMainWindow()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if closeObserver == nil {
            attachToMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = Self.mainWindow() {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }

    private func attachToMainWindow() {
        guard let window = Self.mainWindow() else { return }
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first { window in
            window.styleMask.contains(.titled)
                && window.canBecomeMain
                && window.identifier?.rawValue != "gabiru.browser"
        }
    }
}
