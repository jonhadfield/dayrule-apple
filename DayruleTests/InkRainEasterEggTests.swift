import XCTest
@testable import Dayrule

final class InkRainEasterEggTests: XCTestCase {
    func testGlyphAlphabetIsFixedAndNonEmpty() {
        let glyphs = InkRainEasterEgg.glyphs
        XCTAssertFalse(glyphs.isEmpty)
        // Never pull from user content — alphabet is a compile-time constant.
        XCTAssertEqual(String(glyphs), "DayruleINK01¶§æøå·•")
    }
}
