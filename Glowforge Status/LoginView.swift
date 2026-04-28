import SwiftUI
import WebKit
import AppKit

// MARK: - NSViewRepresentable wrapper for WKWebView

struct WebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

// MARK: - Login coordinator: owns the WKWebView and detects successful login

@Observable
@MainActor
final class LoginCoordinator: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    var isLoading = true
    var onLoginDetected: (() -> Void)?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        if let url = URL(string: "https://app.glowforge.com/users/sign_in") {
            webView.load(URLRequest(url: url))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor in self.isLoading = true }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.isLoading = false
            guard let urlString = webView.url?.absoluteString else { return }
            let isAuthPage = urlString.contains("sign_in") ||
                             urlString.contains("sign_up") ||
                             urlString.contains("login")
            if urlString.contains("glowforge.com") && !isAuthPage {
                self.onLoginDetected?()
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.isLoading = false }
    }
}

// MARK: - Login window controller: opens a standalone NSPanel

@MainActor
final class LoginWindowController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var coordinator: LoginCoordinator?

    func show(onLogin: @escaping () -> Void) {
        // Bring existing panel to front if already open
        if let existing = panel {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let coordinator = LoginCoordinator()
        let triggerLogin = { [weak self] in
            onLogin()
            self?.close()
        }
        coordinator.onLoginDetected = triggerLogin
        self.coordinator = coordinator

        let content = LoginPanelView(
            coordinator: coordinator,
            onDone: triggerLogin,
            onCancel: { [weak self] in self?.close() }
        )

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 580),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        p.title = "Sign in to Glowforge"
        p.contentView = NSHostingView(rootView: content)
        p.center()
        p.delegate = self
        p.isReleasedWhenClosed = false
        p.makeKeyAndOrderFront(nil)

        // Temporarily become a regular app so the panel can receive focus
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        self.panel = p
    }

    func close() {
        panel?.close()
        panel = nil
        coordinator = nil
        NSApp.setActivationPolicy(.accessory)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            panel = nil
            coordinator = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

// MARK: - The login panel's SwiftUI content

struct LoginPanelView: View {
    @State var coordinator: LoginCoordinator
    let onDone: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "rays")
                    .foregroundColor(Color(red: 17.0/255, green: 161.0/255, blue: 186.0/255))
                Text("Sign in to Glowforge")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if coordinator.isLoading {
                    ProgressView().scaleEffect(0.7).frame(width: 16, height: 16)
                }
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // Instructional banner + Done button
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundColor(.secondary)
                    .font(.system(size: 11))
                Text("Sign in on the page below, then click **Done**.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Button("Done — I've signed in") {
                    onDone()
                }
                .buttonStyle(OrangeMiniButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            WebViewRepresentable(webView: coordinator.webView)
        }
        .frame(width: 520, height: 580)
    }
}

struct OrangeMiniButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color(red: 17.0/255, green: 161.0/255, blue: 186.0/255).opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}
