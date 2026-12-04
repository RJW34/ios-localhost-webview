import UIKit
import WebKit

/// Full-screen WKWebView that loads a user-chosen site through the loopback
/// proxy, so the page origin is http://localhost (the origin Firebase
/// authorizes). On first launch it asks for the site URL; shake the device to
/// change it later.
///
/// Note on Google sign-in: Google blocks OAuth inside app web views
/// ("disallowed_useragent"). This app presents a current Mobile Safari
/// user-agent as a best effort; it may or may not satisfy Google. Email
/// sign-in always works.
final class WebViewController: UIViewController, WKUIDelegate, WKNavigationDelegate {

    private static let safariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1"

    private var webView: WKWebView!
    private var popupViewController: UIViewController?
    private var didStart = false

    private func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()       // persist the sign-in across launches
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let prefs = WKPreferences()
        prefs.javaScriptCanOpenWindowsAutomatically = true
        config.preferences = prefs
        return config
    }

    override func loadView() {
        webView = WKWebView(frame: .zero, configuration: makeConfiguration())
        webView.customUserAgent = Self.safariUA
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view = webView
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else { return }
        didStart = true
        if let url = ServerStore.url {
            start(with: url)
        } else {
            promptForURL()
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    // Shake to change the server.
    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { promptForURL() }
    }
    override var canBecomeFirstResponder: Bool { true }
    override func viewDidLoad() {
        super.viewDidLoad()
        becomeFirstResponder()
    }

    private func start(with url: URL) {
        LocalProxyServer.shared.configureAndStart(base: url)
        LocalProxyServer.shared.retarget(base: url)
        let local = URL(string: "http://localhost:\(LocalProxyServer.shared.port)/")!
        webView.load(URLRequest(url: local))
    }

    private func promptForURL() {
        let alert = UIAlertController(
            title: "Server address",
            message: "Enter the site to load (e.g. https://your-site.example).",
            preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "https://your-site.example"
            tf.text = ServerStore.rawString.isEmpty ? "https://" : ServerStore.rawString
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Load", style: .default) { [weak self, weak alert] _ in
            let text = alert?.textFields?.first?.text ?? ""
            guard let url = ServerStore.save(text) else {
                self?.promptForURL()   // invalid; ask again
                return
            }
            self?.start(with: url)
        })
        if ServerStore.url != nil {
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        }
        present(alert, animated: true)
    }

    // MARK: - Popups (sign-in opens a new window)

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let host = navigationAction.request.url?.host ?? ""
        guard isAuthHost(host) else {
            if let url = navigationAction.request.url { UIApplication.shared.open(url) }
            return nil
        }
        let popup = WKWebView(frame: view.bounds, configuration: configuration)
        popup.customUserAgent = Self.safariUA
        popup.uiDelegate = self
        popup.navigationDelegate = self
        popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let container = UIViewController()
        container.view = popup
        container.modalPresentationStyle = .pageSheet
        popupViewController = container
        present(container, animated: true)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        popupViewController?.dismiss(animated: true)
        popupViewController = nil
    }

    private func isAuthHost(_ host: String) -> Bool {
        host.hasSuffix("firebaseapp.com")
            || host.hasSuffix("google.com")
            || host.hasSuffix("googleapis.com")
            || host.hasSuffix("googleusercontent.com")
            || host.hasSuffix("twitter.com")
            || host.hasSuffix("x.com")
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("[webview] didFail: \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("[webview] didFailProvisional: \(error)")
    }
}
