import Foundation

struct DrivePDFSource: Codable, Equatable, Sendable {
    let accountID: String
    let fileID: String
}

protocol DrivePDFStore: Sendable {
    func download(_ source: DrivePDFSource, editing: Bool) async throws -> (DrivePDF, Data)
    func write(_ bytes: Data, digest: Data, baseline: Data, to source: DrivePDFSource) async throws
}

struct DrivePDF: Decodable, Identifiable, Sendable {
    struct Capabilities: Decodable, Sendable {
        let canModifyContent: Bool?
        let canDownload: Bool?
    }

    static let fields = "id,name,mimeType,trashed,sha256Checksum,capabilities(canModifyContent,canDownload)"
    let id: String
    let name: String
    let mimeType: String
    let trashed: Bool?
    let sha256Checksum: String?
    let capabilities: Capabilities?
    var isPDF: Bool { mimeType == "application/pdf" && trashed != true }
    var canEdit: Bool { capabilities?.canModifyContent == true }
    var canDownload: Bool { capabilities?.canDownload != false }
}

struct DriveFiles: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let send: Transport

    init(send: @escaping Transport) { self.send = send }

    func account(token: String) async throws -> DriveAccount {
        struct About: Decodable { let user: DriveAccount }
        let request = try Self.request("/drive/v3/about", token: token, query: ["fields": "user(permissionId,emailAddress)"])
        let (data, _) = try await response(request)
        return try JSONDecoder().decode(About.self, from: data).user
    }

    func list(token: String) async throws -> [DrivePDF] {
        let items: [DrivePDF] = try await listItems(
            query: ["q": "mimeType = 'application/pdf' and trashed = false",
                    "supportsAllDrives": "true", "includeItemsFromAllDrives": "true"],
            fields: DrivePDF.fields, token: token)
        return Dictionary(items.filter(\.isPDF).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            .values.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
    }

    private struct Page<Item: Decodable>: Decodable {
        let nextPageToken: String?
        let files: [Item]?
    }

    func listItems<Item: Decodable & Sendable>(query requested: [String: String], fields: String, token: String) async throws -> [Item] {
        var items: [Item] = []
        var query = requested
        query["pageSize"] = "100"
        query["fields"] = "nextPageToken,files(\(fields))"
        var usedTokens = Set<String>()
        repeat {
            let request = try Self.request("/drive/v3/files", token: token, query: query)
            let (data, _) = try await response(request)
            let page = try JSONDecoder().decode(Page<Item>.self, from: data)
            items.append(contentsOf: page.files ?? [])
            query["pageToken"] = page.nextPageToken
            if let next = page.nextPageToken, !usedTokens.insert(next).inserted { throw DriveIssue.invalidResponse }
        } while query["pageToken"] != nil
        return items
    }

    func download(_ id: String, token: String, editing: Bool) async throws -> (DrivePDF, Data) {
        let (file, _) = try await metadata(id, token: token)
        guard file.isPDF, file.canDownload else { throw DriveIssue.permission }
        if editing && !file.canEdit { throw LinkIssue.readOnly }
        return (file, try await contents(id, token: token))
    }

    func write(_ bytes: Data, digest: Data, baseline: Data, to id: String, token: String) async throws {
        let (file, headers) = try await metadata(id, token: token)
        guard file.isPDF else { throw DriveIssue.permission }
        guard file.canEdit else { throw LinkIssue.readOnly }
        let current = try await contentDigest(id, checksum: file.sha256Checksum, token: token)
        if current == digest { return }
        guard current == baseline else { throw LinkIssue.changed }
        let saved = try await upload(bytes, to: id, updating: true, token: token,
                                     tag: headers.value(forHTTPHeaderField: "ETag"))
        struct Uploaded: Decodable { let id: String; let sha256Checksum: String? }
        let receipt = try JSONDecoder().decode(Uploaded.self, from: saved)
        guard receipt.id == id, receipt.sha256Checksum.map({ Self.hex(digest) == $0.lowercased() }) != false else { throw DriveIssue.invalidResponse }
    }

    func upload(_ bytes: Data, to id: String, updating: Bool, token: String,
                metadata: Data? = nil, tag: String? = nil, mime: String = "application/pdf") async throws -> Data {
        let resumable = bytes.count > 5_000_000
        let path = updating ? "/upload/drive/v3/files/" + (try Self.fileID(id)) : "/upload/drive/v3/files"
        let type = resumable ? "resumable" : (metadata == nil ? "media" : "multipart")
        var request = try Self.request(path, token: token, query: [
            "uploadType": type, "supportsAllDrives": "true", "fields": "id,sha256Checksum"
        ])
        request.httpMethod = updating ? "PATCH" : "POST"
        if let tag, tag.hasPrefix("\"") { request.setValue(tag, forHTTPHeaderField: "If-Match") }

        if resumable {
            request.setValue(mime, forHTTPHeaderField: "X-Upload-Content-Type")
            request.setValue(String(bytes.count), forHTTPHeaderField: "X-Upload-Content-Length")
            if let metadata {
                request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                request.httpBody = metadata
            }
            let (_, initiation) = try await response(request)
            guard let location = initiation.value(forHTTPHeaderField: "Location"), let url = URL(string: location),
                  url.scheme == "https", url.host == "www.googleapis.com" || url.host == "upload.googleapis.com",
                  url.user == nil, url.password == nil else { throw DriveIssue.invalidResponse }
            request = URLRequest(url: url)
            request.httpMethod = "PUT"
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            request.setValue(mime, forHTTPHeaderField: "Content-Type")
            request.httpBody = bytes
        } else if let metadata {
            let boundary = UUID().uuidString
            var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=utf-8\r\n\r\n".utf8)
            body.append(metadata)
            body.append(Data("\r\n--\(boundary)\r\nContent-Type: \(mime)\r\n\r\n".utf8))
            body.append(bytes)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        } else {
            request.setValue(mime, forHTTPHeaderField: "Content-Type")
            request.httpBody = bytes
        }
        return try await response(request).0
    }

    func contentDigest(_ id: String, checksum: String?, token: String) async throws -> Data {
        if let checksum, checksum.utf8.count == 64 {
            let pairs = Array(checksum.utf8)
            let bytes = stride(from: 0, to: pairs.count, by: 2).compactMap {
                UInt8(String(decoding: pairs[$0..<($0 + 2)], as: UTF8.self), radix: 16)
            }
            if bytes.count == 32 { return Data(bytes) }
        }
        return LinkedPDF.digest(try await contents(id, token: token))
    }

    static func hex(_ digest: Data) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    private func metadata(_ id: String, token: String) async throws -> (DrivePDF, HTTPURLResponse) {
        let request = try Self.request("/drive/v3/files/" + Self.fileID(id), token: token, query: [
            "fields": DrivePDF.fields, "supportsAllDrives": "true"
        ])
        let (data, headers) = try await response(request)
        let file = try JSONDecoder().decode(DrivePDF.self, from: data)
        guard file.id == id else { throw DriveIssue.invalidResponse }
        return (file, headers)
    }

    func contents(_ id: String, token: String) async throws -> Data {
        let request = try Self.request("/drive/v3/files/" + Self.fileID(id), token: token,
                                       query: ["alt": "media", "supportsAllDrives": "true"])
        return try await response(request).0
    }

    func response(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let result = try await send(request)
        switch result.1.statusCode {
        case 200..<300: return result
        case 401: throw DriveIssue.signIn
        case 403, 404:
            // Drive also uses 403 for per-user quotas. The local queue can retry those.
            struct Envelope: Decodable {
                struct Detail: Decodable {
                    struct Entry: Decodable { let reason: String? }
                    let errors: [Entry]?
                }
                let error: Detail
            }
            let errors = (try? JSONDecoder().decode(Envelope.self, from: result.0).error.errors) ?? []
            if errors.contains(where: { ["rateLimitExceeded", "userRateLimitExceeded", "dailyLimitExceeded"].contains($0.reason ?? "") }) {
                throw DriveIssue.request(429)
            }
            throw DriveIssue.permission
        case 409, 412: throw LinkIssue.changed
        default: throw DriveIssue.request(result.1.statusCode)
        }
    }

    static func fileID(_ id: String) throws -> String {
        guard id.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { throw DriveIssue.invalidResponse }
        return id
    }

    static func request(_ path: String, token: String, query: [String: String]) throws -> URLRequest {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "www.googleapis.com"
        url.path = path
        url.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        guard let endpoint = url.url else { throw DriveIssue.invalidResponse }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return request
    }
}

actor GoogleDrive: DrivePDFStore, DriveNotebookStore {
    private struct Token: Decodable, Sendable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: Int
        let tokenType: String
        let scope: String?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }()

    private let config: DriveAuthorization?
    private let files = DriveFiles(send: GoogleDrive.send)
    private var credentials: DriveCredentials?
    private var access: (value: String, expires: Date)?
    private var loaded = false
    private var generation = UUID()
    private var refresh: Task<Token, Error>?

    init(config: DriveAuthorization? = DriveAuthorization.configured) { self.config = config }

    func account() throws -> DriveAccount? {
        guard let config else { return nil }
        if !loaded {
            credentials = try DriveKeychain.load(clientID: config.clientID)
            loaded = true
        }
        return credentials?.account
    }

    func connect(attempt: DriveAuthorization.Attempt, callback: URL, expectedAccountID: String? = nil) async throws -> DriveAccount {
        guard let config else { throw DriveIssue.configuration }
        _ = try account()
        let active = generation
        let code = try attempt.code(from: callback)
        let token = try await Self.token(config.exchange(code: code, verifier: attempt.verifier))
        let identity = try await files.account(token: token.accessToken)
        guard !identity.permissionId.isEmpty, active == generation else { throw DriveIssue.signIn }
        if let expectedAccountID, identity.permissionId != expectedAccountID { throw DriveIssue.wrongAccount }
        let previous = credentials?.account.permissionId == identity.permissionId ? credentials?.refreshToken : nil
        guard let refreshToken = token.refreshToken ?? previous else { throw DriveIssue.signIn }
        let saved = DriveCredentials(account: identity, refreshToken: refreshToken)
        try DriveKeychain.save(saved, clientID: config.clientID)
        credentials = saved
        cache(token)
        generation = UUID()
        refresh?.cancel()
        refresh = nil
        return identity
    }

    func disconnect() throws {
        guard let config else { return }
        try DriveKeychain.remove(clientID: config.clientID)
        generation = UUID()
        refresh?.cancel()
        refresh = nil
        credentials = nil
        access = nil
        loaded = true
    }

    func list() async throws -> [DrivePDF] {
        try await authorized { try await files.list(token: $0) }
    }

    func download(_ source: DrivePDFSource, editing: Bool) async throws -> (DrivePDF, Data) {
        try await authorized(accountID: source.accountID) { try await files.download(source.fileID, token: $0, editing: editing) }
    }

    func write(_ bytes: Data, digest: Data, baseline: Data, to source: DrivePDFSource) async throws {
        try await authorized(accountID: source.accountID) {
            try await files.write(bytes, digest: digest, baseline: baseline, to: source.fileID, token: $0)
        }
    }

    func listNotebooks(accountID: String) async throws -> [DriveNotebookFile] {
        try await authorized(accountID: accountID) { try await files.listNotebooks(token: $0) }
    }

    func reserveNotebookID(accountID: String) async throws -> String {
        try await authorized(accountID: accountID) { try await files.reserveID(token: $0) }
    }

    func downloadNotebook(file: DriveNotebookFile, accountID: String) async throws -> Data {
        try await authorized(accountID: accountID) { try await files.contents(file.id, token: $0) }
    }

    func saveNotebook(_ record: PendingNotebookSave, notebookID: UUID, link: NotebookDriveLink, fileID: String) async throws {
        try await authorized(accountID: link.accountID) {
            try await files.saveNotebook(record, notebookID: notebookID, baseline: link.baseline, id: fileID, token: $0)
        }
    }

    private func authorized<T: Sendable>(accountID: String? = nil, _ use: (String) async throws -> T) async throws -> T {
        let active = generation
        if let accountID, try account()?.permissionId != accountID { throw DriveIssue.signIn }
        let initial = try await accessToken()
        guard active == generation else { throw DriveIssue.signIn }
        let result: T
        do { result = try await use(initial) }
        catch DriveIssue.signIn {
            guard active == generation else { throw DriveIssue.signIn }
            if access?.value == initial { access = nil }
            let renewed = try await accessToken()
            guard active == generation else { throw DriveIssue.signIn }
            result = try await use(renewed)
        }
        guard active == generation else { throw DriveIssue.signIn }
        return result
    }

    private func accessToken() async throws -> String {
        guard let config, let identity = try account(), let credentials else { throw DriveIssue.signIn }
        if let access, access.expires > Date() { return access.value }
        let active = generation
        let existing = refresh
        let task = existing ?? Task { try await Self.token(config.refresh(credentials.refreshToken)) }
        if existing == nil { refresh = task }
        defer {
            if existing == nil && active == generation { refresh = nil }
        }
        let token = try await task.value
        guard active == generation else { throw DriveIssue.signIn }
        if let rotated = token.refreshToken {
            let updated = DriveCredentials(account: identity, refreshToken: rotated)
            try DriveKeychain.save(updated, clientID: config.clientID)
            self.credentials = updated
        }
        cache(token)
        return token.accessToken
    }

    private func cache(_ token: Token) {
        access = (token.accessToken, Date().addingTimeInterval(TimeInterval(max(0, token.expiresIn - 45))))
    }

    private static func token(_ request: URLRequest) async throws -> Token {
        let (data, response) = try await send(request)
        if response.statusCode == 400 || response.statusCode == 401 { throw DriveIssue.signIn }
        guard (200..<300).contains(response.statusCode) else { throw DriveIssue.request(response.statusCode) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let token = try decoder.decode(Token.self, from: data)
        guard !token.accessToken.isEmpty, token.tokenType.caseInsensitiveCompare("Bearer") == .orderedSame,
              token.scope.map({ Set($0.split(separator: " ").map(String.init)) == [DriveAuthorization.scope] }) != false
        else { throw DriveIssue.permission }
        return token
    }

    private static func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveIssue.invalidResponse }
        return (bytes, http)
    }
}
