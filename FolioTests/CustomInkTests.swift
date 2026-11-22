import SwiftUI
import XCTest
@testable import Folio

final class CustomInkTests: XCTestCase {
    func testNamedAndCustomInksUseStableStringStorage() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(Pigment.self, from: Data(#""ocean""#.utf8)), .ocean)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(Pigment.ocean), as: UTF8.self), #""ocean""#)
        let custom = try XCTUnwrap(Pigment(rawValue: "#13a7e9"))
        XCTAssertEqual(custom.label, "#13A7E9")
        XCTAssertEqual(try XCTUnwrap(Pigment(customColor: custom.color)), custom)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(custom), as: UTF8.self), ##""#13A7E9""##)
        XCTAssertNil(Pigment(rawValue: "#xyz123"))
        XCTAssertNil(Pigment(rawValue: "#00112233"))
    }

    @MainActor
    func testAppStorageRestoresCustomAndNamedInk() throws {
        let suite = "folio-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("brick", forKey: "ink")
        let preference = AppStorage(wrappedValue: Pigment.graphite, "ink", store: defaults)
        XCTAssertEqual(preference.wrappedValue, .brick)
        let custom = try XCTUnwrap(Pigment(rawValue: "#7506EF"))
        preference.wrappedValue = custom
        XCTAssertEqual(defaults.string(forKey: "ink"), custom.rawValue)
        let reloaded = AppStorage(wrappedValue: Pigment.graphite, "ink", store: defaults)
        XCTAssertEqual(reloaded.wrappedValue, custom)
    }

    func testCustomMarkerRetainsRGBAndCoverageInAnArchivedNotebook() throws {
        let chosen = try XCTUnwrap(Pigment(rawValue: "#9041BC"))
        let original = Mark(points: [.zero, CGPoint(x: 45, y: 38)], pigment: chosen, width: 12, highlighted: true)
        let restored = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(restored.pigment, chosen)
        XCTAssertEqual(restored.inkColor.alpha, 0.43, accuracy: 0.001)
        XCTAssertEqual(Pigment(customColor: restored.inkColor), chosen)
        var oldMarker = original
        oldMarker.pigment = .graphite
        XCTAssertEqual(oldMarker.inkColor, Pigment.sunflower.color.copy(alpha: 0.43))
        oldMarker.highlighted = false
        oldMarker.pigment = chosen
        XCTAssertEqual(oldMarker.inkColor.alpha, 1)
    }
}
