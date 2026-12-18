import Cocoa
import WebKit
import SwiftUI

@MainActor
final class SpotifyLoginWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate {
    private var window: NSWindow?
    private var webView: WKWebView?
    private var checkTimer: Timer?
    private var didCapture = false
    private let language: AppLanguage
    private let onCaptured: (String) -> Void

    init(language: AppLanguage, onCaptured: @escaping (String) -> Void) {
        self.language = language
        self.onCaptured = onCaptured
        super.init()
    }

    func show() {
        didCapture = false
        let isEN = language == .en

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        let statusBar = NSHostingView(rootView: LoginHeaderBanner(isEN: isEN))
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        wv.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 640))
        container.addSubview(statusBar)
        container.addSubview(wv)

        NSLayoutConstraint.activate([
            statusBar.topAnchor.constraint(equalTo: container.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 44),

            wv.topAnchor.constraint(equalTo: statusBar.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = isEN ? "Sign in to Spotify" : "登入 Spotify 帳號"
        win.contentView = container
        win.center()
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.delegate = self

        self.webView = wv
        self.window = win

        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "accounts.spotify.com"
        comps.path = "/login"
        comps.queryItems = [
            URLQueryItem(name: "continue", value: "https://open.spotify.com/")
        ]
        if let url = comps.url {
            wv.load(URLRequest(url: url))
        }

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        checkTimer?.invalidate()
        checkTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkForSpDcCookie()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        checkForSpDcCookie()
    }

    private func checkForSpDcCookie() {
        guard !didCapture, let wv = webView else { return }
        wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, !self.didCapture else { return }
            if let spDc = cookies.first(where: {
                $0.name == "sp_dc" &&
                $0.domain.contains("spotify.com") &&
                !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) {
                Task { @MainActor in
                    guard !self.didCapture else { return }
                    self.didCapture = true
                    self.checkTimer?.invalidate()
                    self.checkTimer = nil
                    let value = spDc.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.onCaptured(value)
                    self.window?.close()
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        checkTimer?.invalidate()
        checkTimer = nil
        webView?.navigationDelegate = nil
        webView = nil
    }
}

private struct LoginHeaderBanner: View {
    let isEN: Bool
    private let spotifyGreen = Color(red: 0.114, green: 0.725, blue: 0.329)

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 13))
                .foregroundColor(spotifyGreen)
            Text(isEN
                 ? "Sign in below — Friend Activity will connect automatically."
                 : "請在下方登入 Spotify，完成後會自動連線好友動態並關閉此視窗。")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
