import Foundation
import XCTest
import ChessCore

final class PGNTests: XCTestCase {
    func testFoolsMatePGN() throws {
        let game = try Game(pgn: "1. f3 e5 2. g4 Qh4# 0-1")
        XCTAssertEqual(game.status, .checkmate(winner: .black))
        XCTAssertEqual(game.moves.map(\.uci), ["f2f3", "e7e5", "g2g4", "d8h4"])
        XCTAssertEqual(game.tags["Result"], "0-1")
    }

    func testPGNRoundTrip() throws {
        var game = Game()
        game.tags = ["Event": "Test PGN", "Result": "*"]
        for uci in ["e2e4", "e7e5", "g1f3"] {
            try game.play(Move(uci: uci)!)
        }
        let imported = try Game(pgn: game.pgn)
        XCTAssertEqual(imported.moves, game.moves)
        XCTAssertEqual(imported.position.fen, game.position.fen)
        XCTAssertEqual(imported.tags, game.tags)
        XCTAssertTrue(game.pgn.hasSuffix("1. e4 e5 2. Nf3 *"))
    }

    func testPGNSkipsCommentsNestedVariationsNAGsAndMoveNumbers() throws {
        let pgn = """
        1.f3{Ignore e4 ( and [Event "not a tag"]} $1 e5; Ignore Qh5
        (1...d5 {ignore )} (2.d4) 2.e4 ; ignore )
        ) 2.g4!?$123 Qh4#!! 0-1
        """
        let game = try Game(pgn: pgn)
        XCTAssertEqual(game.moves.map(\.uci), ["f2f3", "e7e5", "g2g4", "d8h4"])
        XCTAssertEqual(game.status, .checkmate(winner: .black))
        XCTAssertNil(game.tags["Event"])
    }

    func testPGNCommentsSeparateAdjacentMoves() throws {
        let game = try Game(pgn: "1.e4{comment}e5 2.Nf3(2.Bc4)Nc6 *")
        XCTAssertEqual(game.moves.map(\.uci), ["e2e4", "e7e5", "g1f3", "b8c6"])
    }

    func testPGNRecognizesAllResultMarkers() throws {
        for result in ["1-0", "0-1", "1/2-1/2", "*"] {
            let game = try Game(pgn: "1. Nf3 \(result)")
            XCTAssertEqual(game.tags["Result"], result)
            XCTAssertEqual(game.moves.map(\.uci), ["g1f3"])
            XCTAssertTrue(game.pgn.hasSuffix(result))
        }
    }

    func testPGNTagEscapingAndDelimitersRoundTrip() throws {
        let pgn = #"""
        [Event "Open \"Test\""]
        [Site "C:\\Chess"]
        [Round "(1) {final}; [A]"]
        [Result "*"]

        1. Nf3 *
        """#
        let game = try Game(pgn: pgn)
        XCTAssertEqual(game.tags["Event"], "Open \"Test\"")
        XCTAssertEqual(game.tags["Site"], "C:\\Chess")
        XCTAssertEqual(game.tags["Round"], "(1) {final}; [A]")
        let imported = try Game(pgn: game.pgn)
        XCTAssertEqual(imported.tags, game.tags)
        XCTAssertEqual(imported.moves, game.moves)
    }

    func testPGNRoundTripPreservesCustomStartAndMoveNumber() throws {
        let position = try XCTUnwrap(Position(fen: "k7/4P3/8/8/8/8/8/7K w - - 0 12"))
        var game = Game(start: position)
        try game.play(Move(uci: "e7e8q")!)
        let imported = try Game(pgn: game.pgn)
        XCTAssertEqual(imported.tags["SetUp"], "1")
        XCTAssertEqual(imported.tags["FEN"], position.fen)
        XCTAssertEqual(imported.moves, game.moves)
        XCTAssertEqual(imported.position.fen, game.position.fen)
        XCTAssertTrue(game.pgn.hasSuffix("12. e8=Q+ *"))
    }

    func testPGNStartWithBlackToMove() throws {
        let pgn = """
        [SetUp "1"]
        [FEN "7k/8/8/8/8/8/8/KR6 b - - 7 12"]
        12... Kg8 13. Rb2 *
        """
        let game = try Game(pgn: pgn)
        XCTAssertEqual(game.moves.map(\.uci), ["h8g8", "b1b2"])
        XCTAssertTrue(game.pgn.hasSuffix("12... Kg8 13. Rb2 *"))
        XCTAssertEqual(try Game(pgn: game.pgn).position.fen, game.position.fen)
    }

    func testPGNExportsResultFromStatus() throws {
        var game = Game()
        for uci in ["f2f3", "e7e5", "g2g4", "d8h4"] {
            try game.play(Move(uci: uci)!)
        }
        XCTAssertTrue(game.pgn.contains("[Result \"0-1\"]"))
        XCTAssertTrue(game.pgn.hasSuffix("2. g4 Qh4# 0-1"))
        XCTAssertEqual(try Game(pgn: game.pgn).status, .checkmate(winner: .black))
    }

    func testPGNRoundTripPreservesThreefold() throws {
        var game = Game()
        for _ in 0..<2 {
            for uci in ["g1f3", "g8f6", "f3g1", "f6g8"] {
                try game.play(Move(uci: uci)!)
            }
        }
        XCTAssertTrue(game.pgn.hasSuffix("1/2-1/2"))
        XCTAssertEqual(try Game(pgn: game.pgn).status, .draw(.threefold))
    }

    func testPGNIllegalSANThrows() {
        for pgn in ["1. e5 *", "1. Nf3 Nf6 2. e5 *", "1. Qz9 *"] {
            XCTAssertThrowsError(try Game(pgn: pgn), pgn)
        }
    }

    func testPGNMalformedInputThrows() {
        for pgn in [
            "[Event Test] 1. e4 *",
            "[Event \"unfinished]",
            "1. e4 {unfinished",
            "1. e4 (1. d4",
            "1. e4 ) *",
            "[SetUp \"1\"] [FEN \"invalid\"] *"
        ] {
            XCTAssertThrowsError(try Game(pgn: pgn), pgn)
        }
    }

    func testRubinsteinFixtureParsesWithEveryMoveLegal() throws {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "rotlewi-rubinstein-1907", withExtension: "pgn", subdirectory: "Fixtures"
        ))
        let fixture = try String(contentsOf: url, encoding: .utf8)
        let game = try Game(pgn: fixture)
        XCTAssertEqual(game.tags["Result"], "0-1")
        XCTAssertEqual(game.moves.count, 50)
        var position = Position.start
        for move in game.moves {
            XCTAssertTrue(position.legalMoves().contains(move), move.uci)
            position = try XCTUnwrap(position.applying(move), move.uci)
        }
        XCTAssertEqual(position[Square("h3")!], Piece(kind: .rook, side: .black))
        XCTAssertEqual(position[Square("g2")!], Piece(kind: .queen, side: .white))
        XCTAssertEqual(game.position.fen, position.fen)
        XCTAssertTrue(game.pgn.hasSuffix("0-1"))
        XCTAssertEqual(try Game(pgn: game.pgn).moves, game.moves)
    }
}
