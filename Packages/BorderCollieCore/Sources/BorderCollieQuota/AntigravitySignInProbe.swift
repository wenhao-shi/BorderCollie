import Foundation
import Security

enum AntigravitySignInState: Equatable, Sendable {
    /// `accountKey` changes when the stored login is replaced, so a cached
    /// quota is not shown for a different account.
    case signedIn(accountKey: String)
    case signedOut
    /// The login keychain is locked; starting agy now would raise a prompt.
    case locked
}

protocol AntigravitySignInProbing: Sendable {
    func signInState() -> AntigravitySignInState
}

/// Checks whether agy has a stored login without reading the login itself.
///
/// agy owns authentication. BorderCollie only needs to know that starting it
/// will not prompt: attribute lookups never ask for keychain access, and the
/// lock check never shows an unlock dialog.
struct AntigravitySignInProbe: AntigravitySignInProbing {
    static let keychainService = "gemini"

    private let homeDirectory: URL
    private let environment: [String: String]
    private let isKeychainLocked: @Sendable () -> Bool
    private let keychainItemRevision: @Sendable (_ account: String) -> String?

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isKeychainLocked: @escaping @Sendable () -> Bool = Self.defaultKeychainIsLocked,
        keychainItemRevision: @escaping @Sendable (String) -> String? = Self.keychainItemCreationKey
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
        self.isKeychainLocked = isKeychainLocked
        self.keychainItemRevision = keychainItemRevision
    }

    func signInState() -> AntigravitySignInState {
        guard !isKeychainLocked() else {
            return .locked
        }

        let account = usesUnifiedLogin ? "antigravity-unified" : "antigravity"
        if let revision = keychainItemRevision(account) {
            return .signedIn(accountKey: "\(account):\(revision)")
        }

        // agy falls back to a token file when the keychain is unavailable to it.
        let tokenFile = geminiDirectory.appendingPathComponent(
            usesUnifiedLogin
                ? "antigravity-cli/antigravity-oauth-token-unified"
                : "antigravity-cli/antigravity-oauth-token"
        )
        if FileManager.default.fileExists(atPath: tokenFile.path) {
            return .signedIn(accountKey: "\(account):file")
        }

        return .signedOut
    }

    /// agy 1.5.30+ keeps a legacy and a unified login side by side and reads
    /// only the one this flag file selects.
    private var usesUnifiedLogin: Bool {
        let setting = (environment["AGY_UNIFIED_LOGIN"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard ["", "1", "true", "on"].contains(setting) else {
            return false
        }
        return FileManager.default.fileExists(
            atPath: geminiDirectory.appendingPathComponent("antigravity-unified-session").path
        )
    }

    private var geminiDirectory: URL {
        homeDirectory.appendingPathComponent(".gemini", isDirectory: true)
    }

    /// `SecKeychainGetStatus` is deprecated with no replacement that reports
    /// the lock state without risking a dialog.
    static func defaultKeychainIsLocked() -> Bool {
        var status = SecKeychainStatus()
        guard SecKeychainGetStatus(nil, &status) == errSecSuccess else {
            return true
        }
        return status & SecKeychainStatus(kSecUnlockStateStatus) == 0
    }

    /// Attributes only. Never add `kSecReturnData`: reading the secret prompts.
    static func keychainItemCreationKey(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let attributes = item as? [String: Any]
        else {
            return nil
        }

        let created = attributes[kSecAttrCreationDate as String] as? Date
        return created.map { String(Int($0.timeIntervalSince1970)) } ?? "unknown"
    }
}
