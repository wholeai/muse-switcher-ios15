import Foundation
import WebKit

/// iOS 15/16: accounts take turns using the default WebKit cookie store.
/// This is cookie isolation only: localStorage, IndexedDB, caches and other
/// website data are shared. Do not treat this as a security boundary.
@MainActor
struct CookieVault {
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("cookie-vault", isDirectory: true)

    func read(_ id: UUID) throws -> [StoredCookie]? {
        do {
            let data = try Data(contentsOf: file(id))
            return try JSONDecoder().decode([StoredCookie].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func write(_ cookies: [StoredCookie], for id: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(cookies).write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(_ id: UUID) throws {
        do {
            try FileManager.default.removeItem(at: file(id))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // The account may never have been opened.
        }
    }

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    static func cookies(in store: WKHTTPCookieStore) async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    static func clear(_ store: WKHTTPCookieStore) async -> Bool {
        for cookie in await cookies(in: store) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.delete(cookie) { continuation.resume() }
            }
        }
        return (await cookies(in: store)).isEmpty
    }

    static func restore(_ cookies: [StoredCookie], to store: WKHTTPCookieStore) async {
        let now = Date().timeIntervalSince1970
        for entry in cookies {
            if entry.session != true, let expires = entry.expiresDate, expires <= now { continue }
            guard let cookie = CookieSync.httpCookie(from: entry) else { continue }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.setCookie(cookie) { continuation.resume() }
            }
        }
    }
}

/// Wait for the outgoing document to be replaced before switching jars.
/// Fail closed if WebKit does not confirm it; retrying can try again.
@MainActor
final class CookieVaultPageRetirement: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var navigation: WKNavigation?

    func retire(_ webView: WKWebView) async -> Bool {
        webView.stopLoading()
        webView.uiDelegate = nil
        webView.navigationDelegate = self
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            navigation = webView.loadHTMLString("<!doctype html><title></title>", baseURL: nil)
            if navigation == nil { finish(false) }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self?.finish(false)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let navigation, navigation === self.navigation { finish(true) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let navigation, navigation === self.navigation { finish(false) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let navigation, navigation === self.navigation { finish(false) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(true)
    }

    private func finish(_ success: Bool) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: success)
    }
}
