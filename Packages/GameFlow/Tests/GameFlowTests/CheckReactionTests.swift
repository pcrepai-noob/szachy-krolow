import ChessCore
import GameFlow
import XCTest

final class CheckReactionTests: XCTestCase {
    func testDiscoveredCheckFacesRookInsteadOfMovedBishop() {
        let position = Position(fen: "k3r3/8/8/1b6/8/8/8/4K3 w - - 0 1")!
        XCTAssertEqual(CheckReaction.attacker(in: position, preferring: Square("b5")!), Square("e8")!)
    }

    func testBlockedSliderIsNotChosenOverCheckingKnight() {
        let position = Position(fen: "k3r3/8/8/8/4p3/5n2/8/4K3 w - - 0 1")!
        XCTAssertEqual(CheckReaction.attacker(in: position, preferring: Square("e8")!), Square("f3")!)
    }

    func testDoubleCheckPrefersTheMovedChecker() {
        let position = Position(fen: "k3r3/8/8/8/1b6/8/8/4K3 w - - 0 1")!
        XCTAssertEqual(CheckReaction.attacker(in: position, preferring: Square("b4")!), Square("b4")!)
    }

    func testPawnCheckForBothSides() {
        for (fen, pawn) in [("k7/8/8/8/8/8/3p4/4K3 w - - 0 1", "d2"),
                            ("4k3/3P4/8/8/8/8/8/K7 b - - 0 1", "d7")] {
            XCTAssertEqual(CheckReaction.attacker(in: Position(fen: fen)!), Square(pawn)!)
        }
    }

    func testQuietPositionHasNoFacingTarget() {
        XCTAssertNil(CheckReaction.attacker(in: .start, preferring: Square("d8")!))
    }
}
