import AppKit
import CoreImage
import WebKit

@MainActor
final class BrowserLayerController: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let layerID: UUID
    var onLoading: (@MainActor () -> Void)?
    var onLoaded: (@MainActor () -> Void)?
    var onError: (@MainActor (String) -> Void)?
    var onInteractiveChange: (@MainActor (Bool) -> Void)?

    private let frames: LatestFrames
    private let webView: WKWebView
    private let window: NSWindow
    private var snapshotTimer: Timer?
    private var currentSize: CGSize = .zero
    private var currentURL: URL?
    private var isSnapshotting = false
    private var isStopped = false
    private var isInteractive = false

    private static let defaultSize = CGSize(width: 800, height: 500)
    private static let minimumInteractiveSize = CGSize(width: 760, height: 560)

    private static let visibilityScript = """
    (function () {
      try {
        Object.defineProperty(document, 'hidden', { configurable: true, get: function () { return false; } });
        Object.defineProperty(document, 'visibilityState', { configurable: true, get: function () { return 'visible'; } });
        Object.defineProperty(document, 'webkitHidden', { configurable: true, get: function () { return false; } });
        Object.defineProperty(document, 'webkitVisibilityState', { configurable: true, get: function () { return 'visible'; } });
      } catch (error) {}
    })();
    """

    private static func parkedOrigin() -> NSPoint {
        let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: frame.minX + 2, y: frame.minY + 2)
    }

    private static let transparencyScript = """
    (function () {
      if (window.__gabiruTransparencyInstalled) { return; }
      window.__gabiruTransparencyInstalled = true;

      var style = document.createElement('style');
      style.textContent = 'html, body { background: transparent !important; background-color: transparent !important; } iframe { background: transparent !important; }';

      function ensureStyle() {
        if (style.isConnected) { return; }
        var host = document.head || document.documentElement;
        if (host) { host.appendChild(style); }
      }

      function clearBackdrops() {
        if (!document.body) { return; }
        var vw = window.innerWidth || 1;
        var vh = window.innerHeight || 1;
        var viewportArea = vw * vh;
        if (viewportArea <= 0) { return; }
        var elements = document.querySelectorAll('body *');
        for (var i = 0; i < elements.length; i++) {
          var el = elements[i];
          var tag = el.tagName;
          if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'LINK' || tag === 'META' || tag === 'NOSCRIPT' || tag === 'BR') { continue; }
          var rect = el.getBoundingClientRect();
          if (rect.width <= 0 || rect.height <= 0) { continue; }
          var visibleWidth = Math.min(rect.right, vw) - Math.max(rect.left, 0);
          var visibleHeight = Math.min(rect.bottom, vh) - Math.max(rect.top, 0);
          if (visibleWidth <= 0 || visibleHeight <= 0) { continue; }
          if ((visibleWidth * visibleHeight) / viewportArea < 0.72) { continue; }
          var computed = getComputedStyle(el);
          var bg = computed.backgroundColor;
          var hasColor = bg && bg !== 'transparent' && bg !== 'rgba(0, 0, 0, 0)';
          var hasImage = computed.backgroundImage && computed.backgroundImage !== 'none';
          if (hasColor) { el.style.setProperty('background-color', 'transparent', 'important'); }
          if (hasImage) { el.style.setProperty('background-image', 'none', 'important'); }
        }
      }

      function run() {
        ensureStyle();
        clearBackdrops();
      }

      function start() {
        run();
        setInterval(run, 800);
        window.addEventListener('resize', run);
      }

      if (document.readyState === 'loading') {
        ensureStyle();
        document.addEventListener('DOMContentLoaded', start);
      } else {
        start();
      }
    })();
    """

    init(layerID: UUID, frames: LatestFrames, transparentBackground: Bool) {
        self.layerID = layerID
        self.frames = frames

        let configuration = WKWebViewConfiguration()
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let userContentController = WKUserContentController()
        userContentController.addUserScript(WKUserScript(
            source: Self.visibilityScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        if transparentBackground {
            userContentController.addUserScript(WKUserScript(
                source: Self.transparencyScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }
        configuration.userContentController = userContentController

        let webView = WKWebView(
            frame: NSRect(origin: .zero, size: Self.defaultSize),
            configuration: configuration
        )
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.underPageBackgroundColor = .clear
        webView.setValue(false, forKey: "drawsBackground")

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = .floating
        window.alphaValue = 0
        window.sharingType = .none
        window.identifier = NSUserInterfaceItemIdentifier("gabiru.browser")

        self.webView = webView
        self.window = window
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.delegate = self
        window.contentView = webView
        applyParkedSize()
        window.orderFront(nil)
        startSnapshotTimer()
    }

    func load(url: URL) {
        currentURL = url
        frames.removeBrowserImage(layerID)
        onLoading?()
        webView.load(URLRequest(url: url))
    }

    func resize(to size: CGSize) {
        let width = min(max(size.width.rounded(), 64), 1920)
        let height = min(max(size.height.rounded(), 64), 1080)
        let clamped = CGSize(width: width, height: height)
        guard clamped != currentSize else { return }
        currentSize = clamped
        guard !isInteractive else { return }
        applyParkedSize()
    }

    func setInteractive(_ interactive: Bool, title: String) {
        guard !isStopped, interactive != isInteractive else { return }
        isInteractive = interactive

        if interactive {
            window.level = .normal
            window.alphaValue = 1
            window.sharingType = .readOnly
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            window.title = title
            window.isOpaque = true
            window.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1)
            window.hasShadow = true
            window.ignoresMouseEvents = false
            window.collectionBehavior = [.managed]
            let base = currentSize == .zero ? Self.defaultSize : currentSize
            let size = CGSize(
                width: max(base.width, Self.minimumInteractiveSize.width),
                height: max(base.height, Self.minimumInteractiveSize.height)
            )
            window.setContentSize(size)
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.styleMask = [.borderless]
            window.title = ""
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.level = .floating
            window.alphaValue = 0
            window.sharingType = .none
            applyParkedSize()
            window.orderFront(nil)
        }

        onInteractiveChange?(interactive)
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        snapshotTimer?.invalidate()
        snapshotTimer = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        window.delegate = nil
        window.orderOut(nil)
        frames.removeBrowserImage(layerID)
        if isInteractive {
            isInteractive = false
            onInteractiveChange?(false)
        }
    }

    private func applyParkedSize() {
        let size = currentSize == .zero ? Self.defaultSize : currentSize
        window.setContentSize(size)
        window.setFrameOrigin(Self.parkedOrigin())
        webView.frame = NSRect(origin: .zero, size: size)
    }

    private func startSnapshotTimer() {
        let timer = Timer(timeInterval: 0.1, target: self, selector: #selector(handleTimer), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        snapshotTimer = timer
    }

    @objc private func handleTimer() {
        capture()
    }

    private func capture() {
        guard !isStopped, !isInteractive, !isSnapshotting else { return }
        let bounds = webView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        isSnapshotting = true
        let configuration = WKSnapshotConfiguration()
        configuration.rect = bounds
        configuration.afterScreenUpdates = true
        configuration.snapshotWidth = NSNumber(value: Double(bounds.width))
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSnapshotting = false
                guard !self.isStopped,
                      !self.isInteractive,
                      let image,
                      let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    return
                }
                self.frames.setBrowserImage(CIImage(cgImage: cgImage), for: self.layerID)
            }
        }
    }

    private func fail(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        frames.removeBrowserImage(layerID)
        onError?("Não foi possível carregar a página. \(error.localizedDescription)")
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        onLoading?()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onLoaded?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        frames.removeBrowserImage(layerID)
        onError?("A página do navegador parou de responder. Use Recarregar.")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" || scheme == "about" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        setInteractive(false, title: "")
        return false
    }
}
