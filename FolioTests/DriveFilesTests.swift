import Foundation
import Testing
@testable import Folio

struct DriveFilesTests {
    @Test func pickerUsesOnlySelectedFileScopeAndVerifiesTheRoundTrip() throws {
        let setup = try #require(DriveAuthorization(clientID: "123-example.apps.googleusercontent.com"))
        let attempt = try setup.begin(.choosePDFs)
        let values = try #require(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ key: String) -> String? { values.first(where: { $0.name == key })?.value }
        #expect(value("scope") == DriveAuthorization.scope)
        #expect(value("trigger_onepick") == "true")
        #expect(value("mimetypes") == "application/pdf")
        #expect(value("code_challenge_method") == "S256")
        #expect(value("code_challenge") != attempt.verifier)
        #expect(try attempt.code(from: #require(URL(string: setup.callback + "?state=\(attempt.state)&code=good&picked_file_ids=pdf_1"))) == "good")
        #expect(throws: DriveIssue.self) {
            try attempt.code(from: #require(URL(string: setup.callback + "?state=wrong&code=good")))
        }
        #expect(throws: DriveIssue.self) {
            try attempt.code(from: #require(URL(string: setup.callback + "?state=\(attempt.state)&code=good&code=bad")))
        }
        let form = try #require(setup.exchange(code: "a+b&c", verifier: attempt.verifier).httpBody)
        #expect(String(decoding: form, as: UTF8.self).contains("code=a%2Bb%26c"))
    }

    @Test func signInGrantsOfflineAccessWithoutOpeningThePicker() throws {
        let setup = try #require(DriveAuthorization(clientID: "123-example.apps.googleusercontent.com"))
        let attempt = try setup.begin(.signIn)
        let query = try #require(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.contains(URLQueryItem(name: "access_type", value: "offline")))
        #expect(query.contains(URLQueryItem(name: "scope", value: DriveAuthorization.scope)))
        #expect(!query.contains { $0.name == "trigger_onepick" || $0.name == "mimetypes" })
    }

    @Test func selectedPDFListPaginatesAndFiltersResponses() async throws {
        let drive = DriveFiles { request in
            let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
            #expect(components.path == "/drive/v3/files")
            #expect(components.queryItems?.first(where: { $0.name == "q" })?.value == "mimeType = 'application/pdf' and trashed = false")
            let next = components.queryItems?.first(where: { $0.name == "pageToken" })?.value
            let body = next == nil
                ? #"{"files":[{"id":"pdf_1","name":"Draft","mimeType":"application/pdf"}],"nextPageToken":"two"}"#
                : #"{"files":[{"id":"trash","name":"Deleted","mimeType":"application/pdf","trashed":true},{"id":"pdf_2","name":"Article","mimeType":"application/pdf"}]}"#
            return try response(request, body: body)
        }
        let result = try await drive.list(token: "test")
        #expect(result.map(\.id) == ["pdf_2", "pdf_1"])
    }

    @Test func notebookUploadIncludesTheReservedIDAndDriveFolder() async throws {
        let id = UUID()
        let record = PendingNotebookSave(revision: 1, data: Data("editable notebook".utf8), filename: "Notes.folio")
        let drive = DriveFiles { request in
            let url = try #require(request.url)
            switch (url.path, request.httpMethod) {
            case ("/drive/v3/files/generateIds", "GET"):
                return try response(request, body: #"{"ids":["reserved-id"]}"#)
            case ("/drive/v3/files", "GET"):
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                #expect(query?.first(where: { $0.name == "q" })?.value?.contains("notebook-folder") == true)
                return try response(request, body: #"{"files":[{"id":"folder-id"}]}"#)
            case ("/upload/drive/v3/files", "POST"):
                let body = try #require(request.httpBody)
                let text = String(decoding: body, as: UTF8.self)
                #expect(text.contains("reserved-id"))
                #expect(text.contains("folder-id"))
                #expect(text.contains(id.uuidString))
                #expect(text.contains("Notes.folio"))
                #expect(text.contains("editable notebook"))
                return try response(request, body: #"{"id":"reserved-id"}"#)
            default: throw DriveIssue.invalidResponse
            }
        }
        let reserved = try await drive.reserveID(token: "test")
        try await drive.saveNotebook(record, notebookID: id, baseline: nil, id: reserved, token: "test")
    }

    @Test func updatesTheOriginalIDAndRefusesAChangedBaseline() async throws {
        let original = LinkedPDF.digest(Data("before".utf8))
        let edited = Data("after".utf8)
        let digest = LinkedPDF.digest(edited)
        let originalHex = hex(original)
        let editedHex = hex(digest)
        let patched = CallCount()
        let drive = DriveFiles { request in
            if request.httpMethod == "PATCH" {
                await patched.increment()
                #expect(request.url?.path == "/upload/drive/v3/files/sample_123")
                #expect(request.value(forHTTPHeaderField: "If-Match") == "\"current\"")
                #expect(request.httpBody == edited)
                return try response(request, body: #"{"id":"sample_123","sha256Checksum":"\#(editedHex)"}"#)
            }
            return try response(request, body: #"{"id":"sample_123","name":"PDF","mimeType":"application/pdf","sha256Checksum":"\#(originalHex)","capabilities":{"canModifyContent":true}}"#,
                                headers: ["ETag": "\"current\""])
        }
        try await drive.write(edited, digest: digest, baseline: original, to: "sample_123", token: "test")
        await #expect(throws: LinkIssue.self) {
            try await drive.write(edited, digest: digest, baseline: Data(), to: "sample_123", token: "test")
        }
        // After an interrupted acknowledgement, matching remote bytes require no upload.
        try await drive.write(Data(), digest: original, baseline: Data(), to: "sample_123", token: "test")
        #expect(await patched.value == 1)
    }
}

private actor CallCount {
    private(set) var value = 0
    func increment() { value += 1 }
}

private func hex(_ digest: Data) -> String { digest.map { String(format: "%02x", $0) }.joined() }

private func response(_ request: URLRequest, body: String, headers: [String: String] = [:]) throws -> (Data, HTTPURLResponse) {
    let url = try #require(request.url)
    let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
    return (Data(body.utf8), response)
}
