import ChessCore
import XCTest
@testable import GameFlow

final class MovePlanTests: XCTestCase {
    func testKingWalksOneSecond() {
        XCTAssertEqual(MovePlan.make(move: Move(uci: "e1e2")!,
                                     piece: Piece(kind: .king, side: .white), fast: false),
                       MovePlan(duration: 1.0, style: .walk))
    }

    func testFastPlaySlides() {
        for side in [Side.white, .black] {
            for kind in PieceKind.allCases {
                XCTAssertEqual(MovePlan.make(move: Move(uci: "e1g1")!,
                                             piece: Piece(kind: kind, side: side), fast: true),
                               MovePlan(duration: 0.25, style: .slide))
            }
        }
    }

    func testAnimatedPiecesAndGateGuardsWalk() {
        for side in [Side.white, .black] {
            for kind in [PieceKind.pawn, .bishop, .queen] {
                XCTAssertEqual(MovePlan.make(move: Move(uci: "d2d4")!,
                                             piece: Piece(kind: kind, side: side), fast: false),
                               MovePlan(duration: 2.0, style: .walk))
            }
            XCTAssertEqual(MovePlan.make(move: Move(uci: "a1a4")!,
                                         piece: Piece(kind: .rook, side: side), fast: false),
                           MovePlan(duration: 2.0, style: .walk))
        }
    }

    func testKnightsJump() {
        for side in [Side.white, .black] {
            XCTAssertEqual(MovePlan.make(move: Move(uci: "g1f3")!,
                                         piece: Piece(kind: .knight, side: side), fast: false),
                           MovePlan(duration: 1.2, style: .jump))
        }
    }

    func testGuardCirclesBehindTheKingOnBothCastlingSides() {
        for rank in [0, 7] {
            for short in [false, true] {
                for step in 0...48 {
                    let t = Float(step) / 48
                    let king = 4 + (short ? 2 : -2) * t
                    let f = MovePlan.castlingFileProgress(t)
                    let guardFile: Float = short ? 7 - 2 * f : 3 * f
                    let dz = MovePlan.castlingOffset(rank: rank, progress: t)
                    if step == 0 || step == 48 { XCTAssertEqual(dz, 0) }
                    else { XCTAssertTrue(rank == 0 ? dz > 0 : dz < 0) }
                    let dx = king - guardFile
                    XCTAssertGreaterThan(dx * dx + dz * dz, 0.50)
                }
            }
        }
    }

    func testCastlingWalksTwoSeconds() {
        for (uci, side) in [("e1g1", Side.white), ("e1c1", .white),
                            ("e8g8", .black), ("e8c8", .black)] {
            XCTAssertEqual(MovePlan.make(move: Move(uci: uci)!,
                                         piece: Piece(kind: .king, side: side), fast: false),
                           MovePlan(duration: 2.0, style: .walk))
        }
    }

    func testDiagonalKingMoveTakesOneSecond() {
        XCTAssertEqual(MovePlan.make(move: Move(uci: "e8d7")!,
                                     piece: Piece(kind: .king, side: .black), fast: false),
                       MovePlan(duration: 1.0, style: .walk))
    }
}
