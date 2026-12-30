import ChessCore
import XCTest
@testable import GameFlow

final class CapturePlanTests: XCTestCase {
    func testCaptureKeepsVictimSquareUntilDuelFinishes() throws {
        let before = Position(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1")!
        let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: "e4d5")!, before: before, fast: false))
        XCTAssertEqual(plan.capturedSquare, Square("d5")!)
        XCTAssertNotNil(before[plan.capturedSquare])
        XCTAssertEqual(plan.approachDuration, 0.6, accuracy: 0.001)
        // The last 0.25 s of the swing and first 0.35 s of the fall run at 35% speed.
        XCTAssertEqual(plan.impactDelay, 0.964285714, accuracy: 0.001)
        XCTAssertEqual(plan.fallDuration, 1.2, accuracy: 0.001)
        XCTAssertEqual(plan.holdDuration, 0.6, accuracy: 0.001)
        XCTAssertEqual(plan.fadeDuration, 0.8, accuracy: 0.001)
        let duration = plan.approachDuration + plan.turnDuration + plan.impactDelay
            + plan.fallDuration + plan.holdDuration + plan.fadeDuration + plan.advanceDuration
        XCTAssertEqual(duration, 4.514285714, accuracy: 0.001)
    }

    func testFastCaptureUsesNormalPlaybackAndScalesEveryStage() throws {
        let before = Position(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1")!
        let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: "e4d5")!, before: before, fast: true))
        let duration = plan.approachDuration + plan.turnDuration + plan.impactDelay
            + plan.fallDuration + plan.holdDuration + plan.fadeDuration + plan.advanceDuration
        XCTAssertEqual(plan.approachDuration, 0.24, accuracy: 0.001)
        XCTAssertEqual(plan.impactDelay, 0.2, accuracy: 0.001)
        XCTAssertEqual(plan.fallDuration, 0.22, accuracy: 0.001)
        XCTAssertEqual(duration, 1.36, accuracy: 0.001)
        XCTAssertGreaterThan(plan.holdDuration, 0)
        XCTAssertGreaterThan(plan.fadeDuration, 0)
    }

    func testSlowMotionOnlyStretchesWindowAroundImpact() throws {
        let before = Position(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1")!
        let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: "e4d5")!, before: before, fast: false))
        XCTAssertEqual(plan.windupDuration, 0.25, accuracy: 0.001)
        XCTAssertEqual(plan.slowWindupDuration, 0.714285714, accuracy: 0.001)
        XCTAssertEqual(plan.slowFallDuration, 1, accuracy: 0.001)
        XCTAssertEqual(plan.normalFallDuration, 0.2, accuracy: 0.001)
        // Clip time advances by the same amount as the corresponding root movement.
        XCTAssertEqual(plan.slowWindupDuration * plan.slowMotionRate, 0.25, accuracy: 0.001)
        XCTAssertEqual(plan.slowFallDuration * plan.slowMotionRate, 0.35, accuracy: 0.001)
        XCTAssertEqual(plan.duration, 4.514285714, accuracy: 0.001)
    }

    func testReducedMotionDoesNotStretchCombatTiming() throws {
        let before = Position(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1")!
        let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: "e4d5")!, before: before,
                                                  fast: false, reducedMotion: true))
        XCTAssertEqual(plan.impactDelay, 0.5, accuracy: 0.001)
        XCTAssertEqual(plan.fallDuration, 0.55, accuracy: 0.001)
        XCTAssertEqual(plan.duration, 3.4, accuracy: 0.001)
    }

    func testEnPassantDuelTargetsPawnBesideDestinationForBothSides() throws {
        for (fen, uci, victim) in [
            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6", "d5"),
            ("4k3/8/8/8/3Pp3/8/8/4K3 b - d3 0 1", "e4d3", "d4")
        ] {
            let before = Position(fen: fen)!
            let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: uci)!, before: before, fast: false))
            XCTAssertEqual(plan.capturedSquare, Square(victim)!)
            XCTAssertNil(before[Move(uci: uci)!.to])
        }
    }

    func testQuietMoveAndCastlingDoNotStartDuel() {
        XCTAssertNil(CapturePlan.make(move: Move(uci: "e2e4")!, before: .start, fast: false))
        let before = Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")!
        XCTAssertNil(CapturePlan.make(move: Move(uci: "e1g1")!, before: before, fast: false))
    }

    func testPromotionCaptureStillHasVictim() throws {
        let before = Position(fen: "1r2k3/P7/8/8/8/8/8/4K3 w - - 0 1")!
        let plan = try XCTUnwrap(CapturePlan.make(move: Move(uci: "a7b8q")!, before: before, fast: false))
        XCTAssertEqual(plan.capturedSquare, Square("b8")!)
    }
}
