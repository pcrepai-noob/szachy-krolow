import XCTest
import ChessCore

final class FENTests: XCTestCase {
    func testStartFENRoundTrip() {
        XCTAssertEqual(Position.start.fen, "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
    }

    func testParseKiwipete() {
        let f = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
        XCTAssertEqual(Position(fen: f)?.fen, f)
    }

    func testInvalidFENRejected() {
        XCTAssertNil(Position(fen: "rnbqkbnr/pppppppp/8/8 w KQkq - 0 1"))
    }

    func testSquareAlgebraic() {
        XCTAssertEqual(Square("e4")?.file, 4)
        XCTAssertEqual(Square("e4")?.rank, 3)
        XCTAssertNil(Square("i9"))
    }

    func testMoveUCI() {
        XCTAssertEqual(Move(uci: "e7e8q")?.promotion, .queen)
        XCTAssertEqual(Move(uci: "e2e4")?.uci, "e2e4")
    }

    func testParsedPiecesAndSide() throws {
        let pieces: [(String, Piece)] = [
            ("a1", Piece(kind: .rook, side: .white)),
            ("b1", Piece(kind: .knight, side: .white)),
            ("c1", Piece(kind: .bishop, side: .white)),
            ("d1", Piece(kind: .queen, side: .white)),
            ("e1", Piece(kind: .king, side: .white)),
            ("e2", Piece(kind: .pawn, side: .white)),
            ("e7", Piece(kind: .pawn, side: .black)),
            ("e8", Piece(kind: .king, side: .black)),
            ("h8", Piece(kind: .rook, side: .black))
        ]
        for (name, piece) in pieces {
            let square = try XCTUnwrap(Square(name))
            XCTAssertEqual(Position.start[square], piece, name)
        }
        let empty = try XCTUnwrap(Square("e4"))
        XCTAssertNil(Position.start[empty])
        XCTAssertEqual(Position.start.sideToMove, .white)
        XCTAssertEqual(Side.white.opposite, .black)
        XCTAssertEqual(Side.black.opposite, .white)
    }

    func testFENStateRoundTrip() throws {
        let fens = [
            "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b Kq e3 7 12",
            "rnbqkbnr/pppp1ppp/8/4p3/8/8/PPPPPPPP/RNBQKBNR w Qk e6 99 42",
            "7k/8/8/8/8/8/8/K7 b - - 0 1"
        ]
        for fen in fens {
            XCTAssertEqual(Position(fen: fen)?.fen, fen)
        }
        var position = try XCTUnwrap(Position(fen: fens[0]))
        XCTAssertEqual(position.sideToMove, .black)
        position.sideToMove = .white
        XCTAssertEqual(position.fen, "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR w Kq e3 7 12")
    }

    func testInvalidFENFieldsRejected() {
        let invalid = [
            "",
            "8/8/8/8/8/8/8/8 w - - 0",
            "8/8/8/8/8/8/8/8 w - - 0 1 extra",
            "8/8/8/8/8/8/8/9 w - - 0 1",
            "8/8/8/8/8/8/8/7 w - - 0 1",
            "8/8/8/8/8/8/8/8P w - - 0 1",
            "8/8/8/8/8/8/8/7X w - - 0 1",
            "8/8/8/8/8/8/8/08 w - - 0 1",
            "8/8/8/8/8/8//8 w - - 0 1",
            "8/8/8/8/8/8/8/8 x - - 0 1",
            "8/8/8/8/8/8/8/8 w KK - 0 1",
            "8/8/8/8/8/8/8/8 w Kx - 0 1",
            "8/8/8/8/8/8/8/8 w K- - 0 1",
            "8/8/8/8/8/8/8/8 w - i3 0 1",
            "8/8/8/8/8/8/8/8 w - e4 0 1",
            "8/8/8/8/8/8/8/8 w - - -1 1",
            "8/8/8/8/8/8/8/8 w - - x 1",
            "8/8/8/8/8/8/8/8 w - - 0 0",
            "8/8/8/8/8/8/8/8 w - - 0 +1"
        ]
        for fen in invalid {
            XCTAssertNil(Position(fen: fen), fen)
        }
    }

    func testSquareBoundsAndInvalidNames() {
        XCTAssertEqual(Square("a1")?.file, 0)
        XCTAssertEqual(Square("a1")?.rank, 0)
        XCTAssertEqual(Square("h8")?.file, 7)
        XCTAssertEqual(Square("h8")?.rank, 7)
        XCTAssertEqual(Square("e4")?.algebraic, "e4")
        for name in ["", "a0", "a9", "a10", "A1", "e4e5", "é4", "e４"] {
            XCTAssertNil(Square(name), name)
        }
    }

    func testMovePromotionKindsAndInvalidUCI() {
        let promotions: [(String, PieceKind)] = [
            ("a7a8q", .queen), ("a7a8r", .rook),
            ("a7a8b", .bishop), ("a7a8n", .knight)
        ]
        for (uci, kind) in promotions {
            XCTAssertEqual(Move(uci: uci)?.promotion, kind)
            XCTAssertEqual(Move(uci: uci)?.uci, uci)
        }
        XCTAssertEqual(Move(uci: "e2e4")?.from.algebraic, "e2")
        XCTAssertEqual(Move(uci: "e2e4")?.to.algebraic, "e4")
        XCTAssertNil(Move(uci: "e2e4")?.promotion)
        for uci in ["", "e2", "e2e", "e2e4qq", "i2e4", "e2e9", "e7e8p", "e7e8k", "e7e8Q", "0000"] {
            XCTAssertNil(Move(uci: uci), uci)
        }
    }
}
