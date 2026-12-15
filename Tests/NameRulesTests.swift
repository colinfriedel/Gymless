import XCTest

final class NameRulesTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(NameRules.normalizeUsername("  @Colin_F "), "colin_f")
        XCTAssertEqual(NameRules.normalizeUsername("@@maya"), "maya")
    }

    func testUsernameRules() {
        XCTAssertNil(NameRules.usernameProblem("colin"))
        XCTAssertNil(NameRules.usernameProblem("riley.runs"))
        XCTAssertNil(NameRules.usernameProblem("lexi_lifts99"))
        XCTAssertEqual(NameRules.usernameProblem("ab"), .tooShort)
        XCTAssertEqual(NameRules.usernameProblem(String(repeating: "a", count: 21)), .tooLong)
        XCTAssertEqual(NameRules.usernameProblem("colin f"), .badCharacters)
        XCTAssertEqual(NameRules.usernameProblem("colin-f"), .badCharacters)
        XCTAssertEqual(NameRules.usernameProblem("9lives"), .mustStartWithLetter)
        XCTAssertEqual(NameRules.usernameProblem("_maya"), .mustStartWithLetter)
        XCTAssertEqual(NameRules.usernameProblem("maya."), .dots)
        XCTAssertEqual(NameRules.usernameProblem("ma..ya"), .dots)
        XCTAssertEqual(NameRules.usernameProblem("stayfit"), .reserved)
        XCTAssertEqual(NameRules.usernameProblem("gymless"), .reserved)
        XCTAssertEqual(NameRules.usernameProblem("stay_fit"), .reserved)
        XCTAssertEqual(NameRules.usernameProblem("admin"), .reserved)
    }

    func testFilterCatchesObviousWords() {
        XCTAssertTrue(NameRules.isOffensive("fuckface"))
        XCTAssertTrue(NameRules.isOffensive("Sh1t Lord"))
        XCTAssertTrue(NameRules.isOffensive("big_dick"))
        XCTAssertEqual(NameRules.usernameProblem("shitlifter"), .offensive)
    }

    func testFilterLeavesOrdinaryNamesAlone() {
        for name in ["Cassandra", "Dickens", "Hancock", "Peacock", "Essex", "Grape", "Scunthorpe", "Ignazio",
                     "Pass", "Assad", "Cumberbatch", "Therapist", "Matsushita", "Pedometer Pete", "Sussex"] {
            XCTAssertFalse(NameRules.isOffensive(name), name)
        }
    }

    func testNameRules() {
        XCTAssertNil(NameRules.nameProblem("Maya"))
        XCTAssertNotNil(NameRules.nameProblem("   "))
        XCTAssertNotNil(NameRules.nameProblem(String(repeating: "a", count: 25)))
    }

    func testSearchKey() {
        XCTAssertEqual(NameRules.searchKey("  José   Álvarez "), "jose alvarez")
        XCTAssertTrue(NameRules.looksLikeUsername("@maya"))
        XCTAssertTrue(NameRules.looksLikeUsername("riley.runs"))
        XCTAssertFalse(NameRules.looksLikeUsername("Alex Kim"))
    }
}
