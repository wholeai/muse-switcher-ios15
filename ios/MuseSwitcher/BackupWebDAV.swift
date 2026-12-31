import Foundation
import Security
import SwiftUI

@MainActor
func makeEncryptedBackup(store: AccountStore, password: String, includeGroups: Bool) async throws -> Data {
    let accounts = try await WebViewManager.shared.accountsForEncryptedBackup(store)
    let groups = GroupChatStore.shared.groups
    let preferences = EncryptedBackup.Preferences.current()
    return try await Task.detached(priority: .userInitiated) {
        try EncryptedBackup.exportData(accounts: accounts, groups: groups, includeGroups: includeGroups,
                                       password: password, preferences: preferences)
    }.value
}

private enum WebDAVError: LocalizedError {
    case invalidAddress, keychain, invalidResponse, status(Int), tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return L("Enter an HTTPS WebDAV folder or .musebackup file URL without credentials, query or fragment.")
        case .keychain: return L("Could not update the WebDAV password in Keychain.")
        case .invalidResponse: return L("Invalid WebDAV response.")
        case .status(let status): return String(format: L("WebDAV returned HTTP %@."), "\(status)")
        case .tooLarge: return L("The backup exceeds the 64 MiB download limit.")
        }
    }
}

private enum WebDAVPassword {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.fallahibagaskara.muse-switcher.webdav",
        kSecAttrAccount as String: "webdav"
    ]

    static func read() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else { throw WebDAVError.keychain }
        return password
    }

    static func save(_ password: String) throws {
        if password.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw WebDAVError.keychain }
            return
        }
        let data = Data(password.utf8)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw WebDAVError.keychain }
        } else if status != errSecSuccess {
            throw WebDAVError.keychain
        }
    }
}

private final class NoWebDAVRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Do not send Basic credentials to a different endpoint or downgrade TLS.
        completionHandler(nil)
    }
}

private enum BackupWebDAV {
    static func fileURL(_ raw: String) throws -> URL {
        guard let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let url = parts.url else { throw WebDAVError.invalidAddress }
        if url.pathExtension.lowercased() == "musebackup", !parts.path.hasSuffix("/") { return url }
        return url.appendingPathComponent("muse-switcher-sync.musebackup", isDirectory: false)
    }

    static func transfer(url: URL, username: String, password: String, upload: Data?) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 120
        let session = URLSession(configuration: configuration, delegate: NoWebDAVRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = upload == nil ? "GET" : "PUT"
        if !username.isEmpty || !password.isEmpty {
            let token = Data("\(username):\(password)".utf8).base64EncodedString()
            request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        }
        if let upload {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let (_, response) = try await session.upload(for: request, from: upload)
            try validate(response)
            return Data()
        }
        let (location, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: location) }
        try validate(response)
        let limit = 64 * 1024 * 1024
        let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? limit + 1
        guard size <= limit else { throw WebDAVError.tooLarge }
        return try Data(contentsOf: location)
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw WebDAVError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw WebDAVError.status(http.statusCode) }
    }
}

struct BackupWebDAVView: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("backupWebDAVURL") private var savedAddress = ""
    @AppStorage("backupWebDAVUser") private var savedUser = ""
    @State private var address = ""
    @State private var user = ""
    @State private var serverPassword = ""
    @State private var hasPassword = false
    @State private var backupPassword = ""
    @State private var repeatPassword = ""
    @State private var includeGroups = true
    @State private var busy = false
    @State private var showUploadConfirmation = false
    @State private var status: String?
    @State private var downloaded: Download?

    private struct Download: Identifiable {
        let id = UUID()
        let data: Data
    }

    var body: some View {
        AppNavigationView {
            Form {
                Section {
                    TextField(L("HTTPS WebDAV URL"), text: $address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                    TextField(L("Username"), text: $user)
                        .textInputAutocapitalization(.never).disableAutocorrection(true)
                    SecureField(hasPassword ? L("New WebDAV password (optional)") : L("WebDAV password"), text: $serverPassword)
                    Button(L("Save connection")) { saveConnection() }
                    if hasPassword {
                        Button(L("Forget WebDAV password"), role: .destructive) { forgetPassword() }
                    }
                } footer: {
                    Text(L("Save the connection before transferring. Leaving the password blank keeps the saved password unless the URL or username changes."))
                }
                Section {
                    SecureField(L("Backup password"), text: $backupPassword)
                    SecureField(L("Repeat password"), text: $repeatPassword)
                    Toggle(L("Include group chats"), isOn: $includeGroups)
                    Button(L("Upload encrypted backup")) { showUploadConfirmation = true }
                        .disabled(backupPassword.trimmingCharacters(in: .whitespacesAndNewlines).count < 4 || backupPassword != repeatPassword)
                    Button(L("Download encrypted backup")) { transfer(upload: false) }
                } footer: {
                    Text(L("Both actions use the same file. The backup password encrypts the file and is never sent to WebDAV."))
                }
                if let status { Text(status).font(.footnote) }
                if busy { ProgressView() }
            }
            .disabled(busy)
            .navigationTitle(L("WebDAV backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Done")) { dismiss() }.disabled(busy) }
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            address = savedAddress
            user = savedUser
            do { hasPassword = try !WebDAVPassword.read().isEmpty }
            catch { status = error.localizedDescription }
        }
        .confirmationDialog(L("Replace the remote backup?"), isPresented: $showUploadConfirmation, titleVisibility: .visible) {
            Button(L("Upload and replace"), role: .destructive) { transfer(upload: true) }
        }
        .sheet(item: $downloaded) { item in
            EncryptedBackupImportView(data: item.data) { status = $0 }
        }
    }

    private func saveConnection() {
        do {
            let normalized = try BackupWebDAV.fileURL(address).absoluteString
            let newUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !newUser.contains(":") else {
                status = L("Basic Auth usernames cannot contain a colon.")
                return
            }
            if !serverPassword.isEmpty || normalized != savedAddress || newUser != savedUser {
                try WebDAVPassword.save(serverPassword)
                hasPassword = !serverPassword.isEmpty
            }
            savedAddress = normalized
            savedUser = newUser
            address = normalized
            user = newUser
            serverPassword = ""
            status = L("WebDAV connection saved.")
        } catch { status = error.localizedDescription }
    }

    private func forgetPassword() {
        do {
            try WebDAVPassword.save("")
            serverPassword = ""
            hasPassword = false
            status = L("WebDAV password removed.")
        } catch { status = error.localizedDescription }
    }

    private func transfer(upload: Bool) {
        guard address == savedAddress, user == savedUser, serverPassword.isEmpty else {
            status = L("Save your WebDAV connection changes first.")
            return
        }
        busy = true
        status = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let url = try BackupWebDAV.fileURL(savedAddress)
                let secret = try WebDAVPassword.read()
                let payload = upload ? try await makeEncryptedBackup(store: store, password: backupPassword, includeGroups: includeGroups) : nil
                let data = try await BackupWebDAV.transfer(url: url, username: savedUser, password: secret, upload: payload)
                if upload {
                    backupPassword = ""
                    repeatPassword = ""
                    status = L("Encrypted backup uploaded.")
                } else {
                    guard EncryptedBackup.isEncryptedBackup(data) else { throw EncryptedBackup.BackupError.unsupportedFormat }
                    downloaded = Download(data: data)
                }
            } catch { status = error.localizedDescription }
        }
    }
}
