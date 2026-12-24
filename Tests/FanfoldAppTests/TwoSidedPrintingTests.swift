@testable import FanfoldApp
import XCTest

@MainActor
final class TwoSidedPrintingTests: XCTestCase {
    /// The same end of the paper goes in first both times, so the inside has to be turned, unless the user said otherwise.
    func testTheInsideIsTurnedUnlessToldOtherwise() throws {
        let name = "FanfoldTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(TwoSidedPrinting.turnsInside(defaults))
        defaults.set(false, forKey: "TurnsSecondSide")
        XCTAssertFalse(TwoSidedPrinting.turnsInside(defaults))
    }
}
