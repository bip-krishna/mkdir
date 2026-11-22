import XCTest
@testable import Folio

final class LinkedPDFTests: XCTestCase {
    @MainActor
    func testAuthorizedFileIsUpdatedAndExternalChangeIsPreserved() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Drawing.pdf")
        let original = Data("original".utf8), revised = Data("revised".utf8), other = Data("other editor".utf8)
        try original.write(to: url)
        let opened = try await LinkedPDF.open(url)
        let restored = try JSONDecoder().decode(PDFLink.self, from: JSONEncoder().encode(opened.link))
        XCTAssertEqual(opened.data, original)
        _ = try await LinkedPDF.write(revised, digest: LinkedPDF.digest(revised), to: restored)
        _ = try await LinkedPDF.write(revised, digest: LinkedPDF.digest(revised), to: restored)
        XCTAssertEqual(try Data(contentsOf: url), revised)
        try other.write(to: url)
        do {
            _ = try await LinkedPDF.write(revised, digest: LinkedPDF.digest(revised), to: restored)
            XCTFail("External revision was overwritten")
        } catch LinkIssue.changed { }
        XCTAssertEqual(try Data(contentsOf: url), other)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Drawing.pdf"])
    }
}
