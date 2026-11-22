import CryptoKit
import Foundation
import Security

enum DriveIssue: LocalizedError {
    case configuration, callback, cancelled, signIn, wrongAccount, permission, invalidResponse, keychain
    case request(Int)

    var errorDescription: String? {
        switch self {
        case .configuration: "This build needs a Google OAuth client ID. See the Folio setup guide."
        case .callback: "Google’s sign-in response could not be verified. Try connecting again."
        case .cancelled: "Google sign-in was cancelled."
        case .signIn: "Reconnect the original Google account from Cloud Files."
        case .wrongAccount: "Choose files with the Google account currently connected to Folio."
        case .permission: "Google Drive denied access. Check your permission or select the file again in Cloud Files."
        case .invalidResponse: "Google Drive returned an incomplete response. Try again."
        case .keychain: "Folio couldn’t access the saved Google connection in Keychain."
        case .request(let status): "Google Drive returned HTTP \(status)."
        }
    }
}

struct DriveAuthorization: Sendable {
    static let scope = "https://www.googleapis.com/auth/drive.file"
    static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    let clientID: String
    let callbackScheme: String

    static var configured: Self? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "FolioDriveClientID") as? String,
              let configuration = Self(clientID: id),
              let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(configuration.callbackScheme) == true })
        else { return nil }
        return configuration
    }

    init?(clientID: String) {
        guard clientID.range(of: #"^[a-zA-Z0-9-]+\.apps\.googleusercontent\.com$"#, options: .regularExpression) != nil else { return nil }
        self.clientID = clientID
        callbackScheme = clientID.split(separator: ".").reversed().joined(separator: ".")
    }

    var callback: String { callbackScheme + ":/oauth2redirect" }

    struct Attempt: Sendable {
        let url: URL
        let verifier: String
        let state: String
        let callback: String

        func code(from url: URL) throws -> String {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let query = components.queryItems,
                  components.fragment == nil else { throw DriveIssue.callback }
            var base = components
            base.query = nil
            let states = query.filter { $0.name == "state" }
            guard base.string == callback, states.count == 1, states.first?.value == state else { throw DriveIssue.callback }
            if query.contains(where: { $0.name == "error" && $0.value == "access_denied" }) { throw DriveIssue.cancelled }
            let codes = query.filter { $0.name == "code" }
            guard !query.contains(where: { $0.name == "error" }), codes.count == 1,
                  let code = codes.first?.value, !code.isEmpty else { throw DriveIssue.callback }
            return code
        }
    }

    enum Purpose { case signIn, choosePDFs }

    func begin(_ purpose: Purpose, loginHint: String? = nil) throws -> Attempt {
        let state = try Self.random()
        let verifier = try Self.random()
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var query: [(String, String)] = [
            ("client_id", clientID), ("redirect_uri", callback), ("response_type", "code"),
            ("scope", Self.scope), ("state", state), ("code_challenge", challenge), ("code_challenge_method", "S256"),
            ("access_type", "offline"), ("prompt", "consent")
        ]
        if purpose == .choosePDFs {
            query += [("trigger_onepick", "true"), ("allow_multiple", "true"), ("mimetypes", "application/pdf")]
        }
        if let loginHint { query.append(("login_hint", loginHint)) }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.google.com"
        components.path = "/o/oauth2/v2/auth"
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components.url else { throw DriveIssue.configuration }
        return Attempt(url: url, verifier: verifier, state: state, callback: callback)
    }

    func exchange(code: String, verifier: String) -> URLRequest {
        tokenRequest([("grant_type", "authorization_code"), ("code", code),
                      ("code_verifier", verifier), ("redirect_uri", callback)])
    }

    func refresh(_ token: String) -> URLRequest {
        tokenRequest([("grant_type", "refresh_token"), ("refresh_token", token)])
    }

    private func tokenRequest(_ values: [(String, String)]) -> URLRequest {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let form = (values + [("client_id", clientID)]).map { name, value in
            name + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&")
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form.utf8)
        return request
    }

    private static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw DriveIssue.callback }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

struct DriveAccount: Codable, Equatable, Sendable {
    let permissionId: String
    let emailAddress: String?
}

struct DriveCredentials: Codable, Sendable {
    let account: DriveAccount
    let refreshToken: String
}

enum DriveKeychain {
    private static func attributes(clientID: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "studio.folio.notes.google-drive",
            kSecAttrAccount as String: clientID
        ]
        #if os(iOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    static func load(clientID: String) throws -> DriveCredentials? {
        var query = attributes(clientID: clientID)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw DriveIssue.keychain }
        return try JSONDecoder().decode(DriveCredentials.self, from: data)
    }

    static func save(_ value: DriveCredentials, clientID: String) throws {
        let query = attributes(clientID: clientID)
        let data = try JSONEncoder().encode(value)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw DriveIssue.keychain }
        var item = query
        item[kSecValueData as String] = data
        #if os(iOS)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw DriveIssue.keychain }
    }

    static func remove(clientID: String) throws {
        let status = SecItemDelete(attributes(clientID: clientID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw DriveIssue.keychain }
    }
}
