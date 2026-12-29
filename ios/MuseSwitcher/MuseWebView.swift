import SwiftUI
import WebKit

/// SwiftUI wrapper around a WKWebView owned by WebViewManager.
/// The manager retains iOS 17+ account pages. On iOS 15/16 it replaces
/// the outgoing page before swapping the shared cookie jar.
struct MuseWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // The manager owns the web view and its state; nothing to sync here.
    }
}
