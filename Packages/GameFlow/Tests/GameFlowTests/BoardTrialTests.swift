import XCTest
import simd
import ChessCore
@testable import GameFlow

final class BoardTrialTests: XCTestCase {
    func testEveryCentreAtBothZoomLevelsAndBothSides() throws {
        for view in GrunwaldLook.allCases {
            for sign: Float in [1, -1] {
                for zoom: Float in [1, 0.43] {
                    let rotation = simd_quatf(angle: sign == 1 ? 0 : .pi, axis: [0,1,0])
                        * simd_quatf(angle: -view.pitch, axis: [1,0,0])
                    let lens = view.lens(orbit: view.orbitDistance * zoom, pitch: view.pitch,
                                         yaw: sign == 1 ? 0 : .pi)
                    let distance = lens.distance
                    let focus = view.initialFocus(yaw: sign == 1 ? 0 : .pi)
                    let fov = lens.fov
                    let camera = BoardProjection(origin: rotation.act([0,0,distance]) + focus,
                                                 rotation: rotation, width: 375, height: 812,
                                                 horizontalFOV: fov)
                    for i in 0..<64 {
                        let square = Square(file: i % 8, rank: i / 8)!
                        let world = SIMD3<Float>(Float(square.file) - 3.5, 0, 3.5 - Float(square.rank))
                        let point = try XCTUnwrap(camera.project(world))
                        if zoom == 1 {
                            XCTAssertTrue((0...375).contains(point.x))
                            XCTAssertTrue((0...812).contains(point.y))
                        }
                        let target = try XCTUnwrap(camera.plane(point))
                        XCTAssertEqual(BoardProjection.centralSquare(target), square)
                    }
                }
            }
        }
        XCTAssertNil(BoardProjection.centralSquare([4.1, 0, 0.5]))
        XCTAssertNil(BoardProjection.centralSquare([0.04, 0, 0.5]))
    }

    func testRecognitionCountsRequireBothAnswers() {
        let target = Piece(kind: .rook, side: .black)
        let answers = [target, Piece(kind: .rook, side: .white), Piece(kind: .pawn, side: .black)]
        let attempts = answers.map { RecognitionAttempt(look: .clear, target: target, rank: 7, answer: $0) }
        XCTAssertEqual(attempts.filter(\.correct).count, 1)
        XCTAssertEqual(attempts.filter { !$0.correct && $0.rank == 7 && $0.target.kind == .rook }.count, 2)
    }

    func testRecognitionBoardsHaveAllRoles() throws {
        for board in TrialPositions.fixed + [TrialPositions.unseen()] {
            for side in [Side.white, .black] {
                let found = Set((0..<64).compactMap { i -> PieceKind? in
                    let piece = board[Square(file: i % 8, rank: i / 8)!]
                    return piece?.side == side ? piece?.kind : nil
                })
                XCTAssertEqual(found, Set(PieceKind.allCases))
            }
            XCTAssertEqual(board.status, .ongoing)
        }
    }

    func testGaitAndJumpLanding() {
        XCTAssertEqual(MotionTiming.walkSpeed("king_pl", seconds: 5.733, travel: 1, distance: 1), 1.43325, accuracy: 0.01)
        XCTAssertLessThan(MotionTiming.walkSpeed("knight_tk", seconds: 0.667, travel: 1.2, distance: 2.236), 1.3)
        XCTAssertEqual(MotionTiming.lift(0), 0)
        XCTAssertEqual(MotionTiming.lift(1), 0)
        XCTAssertGreaterThan(MotionTiming.lift(0.5), 0.5)
        XCTAssertNotEqual(MotionTiming.impact("king_pl"), MotionTiming.impact("bishop_pl"))
    }

    func testAttackReachesContactWithoutAcceleratingTheWholeClip() {
        for name in ["king_pl", "knight_tk", "soldier_tk", "bishop_pl", "queen_pl", "pavise_tk"] {
            let contact = 2.8 * MotionTiming.impact(name)
            for windup in [0.2, 0.5] {
                let timing = MotionTiming.attack(contact: contact, windup: windup)
                XCTAssertGreaterThanOrEqual(timing.offset, 0)
                XCTAssertLessThanOrEqual(timing.speed, 2.5)
                XCTAssertEqual(timing.offset + timing.speed * windup, contact, accuracy: 0.0001)
            }
        }
    }

    func testTwoCaptureBudgetAndPosition() throws {
        var game = Game()
        var durations: [Double] = []
        for uci in ["e2e4", "d7d5", "e4d5", "d8d5"] {
            let move = Move(uci: uci)!
            if let plan = CapturePlan.make(move: move, before: game.position, fast: true) {
                durations.append(plan.duration)
            }
            try game.play(move)
        }
        XCTAssertEqual(game.position.fen,"rnb1kbnr/ppp1pppp/8/3q4/8/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3")
        XCTAssertEqual(durations.count, 2)
        for t in durations { XCTAssertLessThanOrEqual(t, 1.5) }
    }
}
