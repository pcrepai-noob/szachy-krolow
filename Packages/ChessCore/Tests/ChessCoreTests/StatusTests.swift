import XCTest
import ChessCore

final class StatusTests: XCTestCase {
    func testStartIsOngoingAndNotInCheck() {
        XCTAssertEqual(Position.start.status, .ongoing)
        XCTAssertFalse(Position.start.isInCheck)
    }

    func testFoolsMate() throws {
        var p = Position.start
        for uci in ["f2f3", "e7e5", "g2g4", "d8h4"] {
            p = try XCTUnwrap(p.applying(Move(uci: uci)!))
        }
        XCTAssertTrue(p.isInCheck)
        XCTAssertTrue(p.legalMoves().isEmpty)
        XCTAssertEqual(p.status, .checkmate(winner: .black))
    }

    func testStalemate() throws {
        let p = try XCTUnwrap(Position(fen: "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1"))
        XCTAssertFalse(p.isInCheck)
        XCTAssertTrue(p.legalMoves().isEmpty)
        XCTAssertEqual(p.status, .draw(.stalemate))
    }

    func testBareKingsHaveInsufficientMaterial() throws {
        let p = try XCTUnwrap(Position(fen: "8/8/8/8/8/8/8/K6k w - - 0 1"))
        XCTAssertEqual(p.status, .draw(.insufficientMaterial))
    }

    func testSingleMinorPieceHasInsufficientMaterial() throws {
        for fen in [
            "7k/8/8/8/8/8/8/KN6 w - - 0 1",
            "6nk/8/8/8/8/8/8/K7 w - - 0 1",
            "7k/8/8/8/8/8/8/K1B5 w - - 0 1",
            "5b1k/8/8/8/8/8/8/K7 w - - 0 1"
        ] {
            let p = try XCTUnwrap(Position(fen: fen))
            XCTAssertEqual(p.status, .draw(.insufficientMaterial), fen)
        }
    }

    func testBishopsOnSameColorHaveInsufficientMaterial() throws {
        let p = try XCTUnwrap(Position(fen: "5b1k/8/8/8/8/8/8/2B3K1 w - - 0 1"))
        XCTAssertEqual(p.status, .draw(.insufficientMaterial))
    }

    func testMaterialThatCanMateKeepsGameOngoing() throws {
        for fen in [
            "8/8/8/8/8/8/8/KNN4k w - - 0 1",
            "6nk/8/8/8/8/8/8/KN6 w - - 0 1",
            "4b2k/8/8/8/8/8/8/2B3K1 w - - 0 1",
            "7k/8/8/8/8/8/P7/K7 w - - 0 1",
            "7k/8/8/8/8/8/8/KR6 w - - 0 1",
            "7k/8/8/8/8/8/8/KQ6 w - - 0 1"
        ] {
            let p = try XCTUnwrap(Position(fen: fen))
            XCTAssertEqual(p.status, .ongoing, fen)
        }
    }

    func testFiftyMoveRuleAtOneHundredHalfmoves() throws {
        for (clock, expected) in [(99, GameStatus.ongoing), (100, .draw(.fiftyMove)), (101, .draw(.fiftyMove))] {
            let p = try XCTUnwrap(Position(fen: "7k/8/8/8/8/8/8/KR6 w - - \(clock) 51"))
            XCTAssertEqual(p.status, expected)
        }
    }

    func testQuietMoveReachesFiftyMoveThresholdAndPawnMoveResetsIt() throws {
        let p = try XCTUnwrap(Position(fen: "7k/8/8/8/8/8/P7/KR6 w - - 99 51"))
        XCTAssertEqual(p.applying(Move(uci: "b1b2")!)?.status, .draw(.fiftyMove))
        XCTAssertEqual(p.applying(Move(uci: "a2a3")!)?.status, .ongoing)
    }

    func testCheckmatePrecedesFiftyMoveRule() throws {
        let p = try XCTUnwrap(Position(fen: "8/8/8/8/8/2k5/1q6/K7 w - - 100 1"))
        XCTAssertEqual(p.status, .checkmate(winner: .black))
    }

    func testCheckDetectionForEveryAttackTypeAndBothSides() throws {
        for fen in [
            "7k/8/8/3p4/4K3/8/8/8 w - - 0 1",
            "7k/8/5n2/8/4K3/8/8/8 w - - 0 1",
            "7k/1b6/8/8/4K3/8/8/8 w - - 0 1",
            "4r2k/8/8/8/4K3/8/8/8 w - - 0 1",
            "7k/8/8/8/q3K3/8/8/8 w - - 0 1",
            "8/8/8/4k3/4K3/8/8/8 w - - 0 1",
            "8/8/8/4k3/3P4/8/8/K7 b - - 0 1"
        ] {
            let p = try XCTUnwrap(Position(fen: fen))
            XCTAssertTrue(p.isInCheck, fen)
        }
        let blocked = try XCTUnwrap(Position(fen: "4r2k/8/8/4P3/4K3/8/8/8 w - - 0 1"))
        XCTAssertFalse(blocked.isInCheck)
    }
}
