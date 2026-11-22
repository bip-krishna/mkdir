import Foundation

extension DriveFiles {
    func listNotebooks(token: String) async throws -> [DriveNotebookFile] {
        let query = "trashed = false and appProperties has { key='folioKind' and value='notebook' }"
        let entries: [DriveNotebookFile] = try await listItems(query: ["q": query], fields: DriveNotebookFile.fields, token: token)
        return Dictionary(entries.filter { $0.notebookID != nil }.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            .values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func reserveID(token: String) async throws -> String {
        struct IDs: Decodable { let ids: [String] }
        let request = try Self.request("/drive/v3/files/generateIds", token: token,
                                       query: ["count": "1", "space": "drive", "type": "files"])
        let (bytes, _) = try await response(request)
        guard let id = try JSONDecoder().decode(IDs.self, from: bytes).ids.first else { throw DriveIssue.invalidResponse }
        return try Self.fileID(id)
    }

    func saveNotebook(_ record: PendingNotebookSave, notebookID: UUID, baseline: Data?, id: String, token: String) async throws {
        struct Metadata: Encodable {
            let name: String
            var id: String?
            var parents: [String]?
            var mimeType: String?
            var appProperties: [String: String]?
        }
        struct Receipt: Decodable { let id: String; let sha256Checksum: String? }

        let digest = LinkedPDF.digest(record.data)
        let encoder = JSONEncoder()
        let mime = "application/octet-stream"
        let updated: Data
        if let baseline {
            let (remote, tag) = try await notebookInfo(id, token: token)
            guard remote.notebookID == notebookID else { throw DriveNotebookIssue.invalid }
            let current = try await contentDigest(id, checksum: remote.sha256Checksum, token: token)
            if current == digest { return }
            guard current == baseline else { throw LinkIssue.changed }
            updated = try await upload(record.data, to: id, updating: true, token: token,
                                       metadata: encoder.encode(Metadata(name: record.filename)), tag: tag, mime: mime)
        } else {
            let folder = try await notebookFolder(token: token)
            let file = Metadata(name: record.filename, id: id, parents: [folder], mimeType: mime,
                                appProperties: ["folioKind": "notebook", "folioBookID": notebookID.uuidString])
            do {
                updated = try await upload(record.data, to: id, updating: false, token: token,
                                           metadata: encoder.encode(file), mime: mime)
            } catch LinkIssue.changed {
                // The previous create may have completed just before the connection dropped.
                let (remote, _) = try await notebookInfo(id, token: token)
                guard remote.notebookID == notebookID,
                      try await contentDigest(id, checksum: remote.sha256Checksum, token: token) == digest
                else { throw LinkIssue.changed }
                return
            }
        }

        let receipt = try JSONDecoder().decode(Receipt.self, from: updated)
        guard receipt.id == id, receipt.sha256Checksum.map({ Self.hex(digest) == $0.lowercased() }) != false
        else { throw DriveIssue.invalidResponse }
    }

    private func notebookInfo(_ id: String, token: String) async throws -> (DriveNotebookFile, String?) {
        let request = try Self.request("/drive/v3/files/" + Self.fileID(id), token: token,
                                       query: ["fields": DriveNotebookFile.fields, "supportsAllDrives": "true"])
        let (bytes, result) = try await response(request)
        let item = try JSONDecoder().decode(DriveNotebookFile.self, from: bytes)
        guard item.id == id else { throw DriveIssue.invalidResponse }
        return (item, result.value(forHTTPHeaderField: "ETag"))
    }

    private func notebookFolder(token: String) async throws -> String {
        struct Folder: Decodable { let id: String }
        let mimeType = "application/vnd.google-apps.folder"
        let query = "trashed = false and mimeType = '\(mimeType)' and appProperties has { key='folioKind' and value='notebook-folder' }"
        let folders: [Folder] = try await listItems(query: ["q": query, "orderBy": "createdTime"],
                                                    fields: "id", token: token)
        if let existing = folders.first { return try Self.fileID(existing.id) }

        struct NewFolder: Encodable {
            let name = "Folio Notebooks"
            let mimeType: String
            let appProperties = ["folioKind": "notebook-folder"]
        }
        var request = try Self.request("/drive/v3/files", token: token, query: ["fields": "id"])
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(NewFolder(mimeType: mimeType))
        let (bytes, _) = try await response(request)
        return try Self.fileID(JSONDecoder().decode(Folder.self, from: bytes).id)
    }
}
