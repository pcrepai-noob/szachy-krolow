import ChessCore
import simd
import XCTest
@testable import GameFlow

@MainActor
final class GrunwaldMotionTests: XCTestCase {
    private let shield = "1nr2rk1/pb3ppp/1p6/3p4/8/3R4/PPQ2PPP/4R1K1 w - - 0 21"
    private let horse = "7k/8/8/3p4/2K5/2N5/8/8 w - - 0 1"

    private func plan(_ fen: String, _ uci: String, _ pace: GamePace = .match,
                      forced: Int? = nil, reduced: Bool = false, look: GrunwaldLook = .oversized) -> GrunwaldMotion {
        let move = Move(uci: uci)!, before = Position(fen: fen)!
        var history = MotionHistory(look: look)
        let role = before[move.from]!.kind
        let assets: [PieceKind: (String, Double)] = [
            .rook: ("pavise_pl", 2.2), .knight: ("charger_pl", 32.0 / 24),
            .queen: ("royal_pl", 40.0 / 24), .king: ("king_pl", 2.8),
            .bishop: ("bishop_pl", 1.8334), .pawn: ("soldier_pl", 2.8)
        ]
        let (name, duration) = assets[role]!
        return history.plan(move, before: before, ply: 0, pace: pace, reduced: reduced,
                            asset: name, attackDuration: duration, forced: forced)
    }

    private func checkBudget(_ p: GrunwaldMotion) {
        let range: ClosedRange<Double> = switch p.pace {
        case .match: 1.6...2.6
        case .cinematic: 3...4.8
        case .fast: 0.001...1.5
        }
        XCTAssertTrue(range.contains(p.unlock), "\(p.move.uci) \(p.pace) \(p.unlock)")
        XCTAssertEqual(p.phases.last?.end, p.unlock)
        XCTAssertLessThanOrEqual(p.shot?.end ?? 0, p.unlock)
        XCTAssertNil(p.frame(at: p.unlock).camera)
        XCTAssertFalse(p.frame(at: p.unlock).victimVisible)
    }

    func testFullCaptureTimeAndShieldOrder() {
        for (pace, seconds) in zip(GamePace.allCases, [2.32, 3.86, 1.30]) {
            let p = plan(shield, "d3d5", pace)
            checkBudget(p)
            XCTAssertEqual(p.unlock, seconds, accuracy: 0.0001)
            XCTAssertEqual(p.phases.map(\.kind), [.approach, .prepare, .contact, .reaction, .fade, .occupy])
            let hit = p.phases[2].start
            let windup = p.frame(at: hit - p.phases[1].duration * 0.3)
            let contact = p.frame(at: hit)
            // Local front at the measured wind-up and impact frames of pavise_pl.
            let travel = windup.position.z - contact.position.z + 0.608 - 0.271
            XCTAssertGreaterThanOrEqual(travel, 0.28)
            XCTAssertEqual(windup.attackTime ?? 0, 2.2 * 21 / 53, accuracy: 0.001)
            XCTAssertEqual(contact.attackTime ?? -1, 2.2 * 30 / 53, accuracy: 0.001)
            XCTAssertEqual(contact.victim, SIMD3(-0.5, 0, -0.5))
            XCTAssertGreaterThan(contact.victim.z, p.frame(at: p.phases[4].start).victim.z)
            let entry = p.frame(at: p.phases[5].start)
            XCTAssertFalse(entry.victimVisible)
            XCTAssertEqual(entry.position, p.stance)
            XCTAssertEqual(p.frame(at: p.unlock).position, SIMD3(-0.5, 0, -0.5))
        }
    }

    func testLegacyDThrustHitsWithBothShieldClipsAndWithoutAnimation() {
        for (fen, move, asset, fronts) in [
            (shield, "d3d5", "pavise_pl", [Float(0.5048), 0.7533, 0.4988]),
            ("4k3/8/3r4/8/3P4/8/8/4K3 b - - 0 1", "d6d4", "pavise_tk", [0.4965, 0.7455, 0.4786])
        ] {
            for i in 1...3 {
                var history = MotionHistory(look: .legacyD)
                let p = history.plan(Move(uci: move)!, before: Position(fen: fen)!, ply: i, pace: .match,
                                     asset: asset, attackDuration: 2.2, forced: i)
                let contact = p.frame(at: p.phases[2].start)
                XCTAssertEqual(contact.attackTime ?? 0, 2.2 * 30 / 53, accuracy: 0.001)
                XCTAssertEqual(simd_distance(contact.position, contact.victim),
                               fronts[i - 1] + 0.2995, accuracy: 0.001)
                XCTAssertEqual(contact.foot, p.stance)
            }
        }
        var history = MotionHistory(look: .legacyD)
        let p = history.plan(Move(uci: "d3d5")!, before: Position(fen: shield)!, ply: 0, pace: .match)
        let hit = p.frame(at: p.phases[2].start)
        XCTAssertNil(hit.attackTime)
        XCTAssertLessThan(hit.position.z, p.stance.z - 0.10)
    }

    func testArenaImpactOnSkinnedSurfacesWithoutRetiming() throws {
        // USD samples are in the attacker's local coordinates, relative to the soles.
        for (fen, move, asset, duration, distance, height) in [
            (shield, "d3d5", "pavise_pl", 2.2, Float(1.053), Float(0.82)),
            ("4k3/8/3r4/8/3P4/8/8/4K3 b - - 0 1", "d6d4", "pavise_tk", 2.2, 1.288, 0.84),
            ("7k/8/8/3p4/4K3/8/8/8 w - - 0 1", "e4d5", "king_pl", 2.8, 1.604, 1.37),
            ("7k/8/8/3p4/4P3/8/8/K7 w - - 0 1", "e4d5", "soldier_pl", 2.8, 1.556, 0.99),
            ("7k/8/8/3p4/4B3/8/8/K7 w - - 0 1", "e4d5", "bishop_pl", 1.8334, 0.813, 0.95),
            ("7k/8/8/3p4/4Q3/8/8/K7 w - - 0 1", "e4d5", "royal_pl", 40.0 / 24, 1.211, 1.28)
        ] {
            for variant in 1...3 {
                var history = MotionHistory(), legacy = MotionHistory(look: .legacyD)
                let before = Position(fen: fen)!, move = Move(uci: move)!
                let p = history.plan(move, before: before, ply: 0, pace: .match, asset: asset,
                                     attackDuration: duration, forced: variant)
                let d = legacy.plan(move, before: before, ply: 0, pace: .match, asset: asset,
                                    attackDuration: duration, forced: variant)
                let hit = try XCTUnwrap(p.segment(.contact) ?? p.segment(.reaction)).start
                let frame = p.frame(at: hit)
                XCTAssertEqual(p.unlock, d.unlock)
                XCTAssertEqual(frame.attackTime, d.frame(at: hit).attackTime)
                let gap = simd_distance(frame.position, frame.victim) - distance
                XCTAssertTrue((-0.03...0.00001).contains(gap), "\(asset) v\(variant) gap \(gap)")
                XCTAssertEqual(p.contactPoint.y, height, accuracy: 0.01)
            }
        }
    }

    func testTwoCapturesOnTrialBoardRespectWindowAndAlternate() async throws {
        for pace in GamePace.allCases {
            let board = GrunwaldTrial.twoCaptures.makeBoard(human: .white)
            var history = MotionHistory(), plans = [GrunwaldMotion]()
            board.onMoveApplied = { move, before in
                let p = history.plan(move, before: before, ply: board.game.moves.count - 1, pace: pace)
                if p.capturedSquare != nil { plans.append(p) }
            }
            board.enable()
            _ = try await GrunwaldTrial.twoCaptures.play(on: board)
            board.stop()
            XCTAssertEqual(plans.map(\.move.uci), ["e4d5", "d8d5"])
            for p in plans { checkBudget(p) }
            XCTAssertNotEqual(plans.first?.variant, plans.last?.variant)
            XCTAssertEqual(plans[0].shot != nil, pace != .fast)
            XCTAssertEqual(plans[1].shot != nil, pace == .cinematic)
            XCTAssertEqual(board.game.position.fen, "rnb1kbnr/ppp1pppp/8/3q4/8/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3")
        }
    }

    func testDefaultPaceCutsToContactThenReturnsForOccupation() throws {
        let pace = try XCTUnwrap(PaceSettings(saved: nil, fast: nil, closeups: nil)
            .options(for: "grunwald-1410").pace)
        XCTAssertEqual(pace, .match)
        for (fen, move) in [(shield, "d3d5"), ("7k/8/8/3p4/4P3/8/8/K7 w - - 0 1", "e4d5"),
                            ("7k/8/8/3p4/8/3Q4/8/K7 w - - 0 1", "d3d5"),
                            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2", "e5d6")] {
            let p = plan(fen, move, pace)
            let begin = try XCTUnwrap(p.segment(.prepare)).start
            let hit = try XCTUnwrap(p.segment(.contact) ?? p.segment(.reaction)).start
            let back = try XCTUnwrap(p.segment(.occupy)).start
            XCTAssertNil(p.frame(at: begin - 0.001).camera)
            XCTAssertNotNil(p.frame(at: begin).camera)
            XCTAssertNotNil(p.frame(at: hit).camera)
            XCTAssertNotNil(p.frame(at: back - 0.001).camera)
            XCTAssertNil(p.frame(at: back).camera)
            XCTAssertLessThanOrEqual(p.unlock, 2.6)
        }
        let quiet = plan(Position.start.fen, "e2e4", pace)
        XCTAssertNil(quiet.shot)
    }

    func testKnightCaptureBudgetAndLanding() {
        for (pace, seconds) in zip(GamePace.allCases, [2.18, 3.52, 1.43]) {
            let p = plan(horse, "c3d5", pace)
            checkBudget(p)
            XCTAssertEqual(p.unlock, seconds, accuracy: 0.0001)
            XCTAssertEqual(p.phases.map(\.kind), [.crouch, .flight, .land, .contact, .reaction, .fade, .occupy])
            let touch = p.frame(at: p.phases[2].start)
            XCTAssertEqual(touch.position.y, 0)
            XCTAssertGreaterThanOrEqual(simd_distance(touch.position, touch.victim), 1)
            XCTAssertNotEqual(touch.position, SIMD3(-1.5, 0, 0.5))
            XCTAssertEqual(p.frame(at: seconds + 0.001).position, SIMD3(-0.5, 0, -0.5))
        }
    }

    func testKnightLandsAtStrikingRangeWithoutSlidingBack() throws {
        for victim in ["p", "n", "r", "q", "b"] {
            let p = plan("7k/8/8/3\(victim)4/8/2N5/8/K7 w - - 0 1", "c3d5")
            let land = try XCTUnwrap(p.segment(.land))
            let distance = simd_distance(p.stance, p.victimOrigin)
            XCTAssertEqual(distance, try XCTUnwrap(p.impact).point.x, accuracy: 0.001)
            for i in 0...12 {
                let f = p.frame(at: land.start + land.duration * Double(i) / 12)
                XCTAssertEqual(simd_distance(f.position, p.stance), 0, accuracy: 0.001)
            }
        }
        // d3 is directly behind the preferred d4 landing site.
        let crowded = plan("7k/8/8/3n4/8/2NP4/8/K7 w - - 0 1", "c3d5")
        let guardPoint = GrunwaldMotion.world(Square("d3")!)
        XCTAssertGreaterThan(simd_distance(crowded.stance, guardPoint), 0.84)
        XCTAssertEqual(simd_distance(crowded.stance, crowded.victimOrigin), 1.58, accuracy: 0.001)
    }

    func testContactIgnoresBootsAndHemOfQueensGown() {
        for team in [Side.white, .black] {
            for role in [PieceKind.pawn, .rook, .knight, .bishop, .queen, .king] {
                for target in [PieceKind.pawn, .rook, .knight, .bishop, .queen] {
                    let hit = GrunwaldMotion.Impact(attacker: Piece(kind: role, side: team),
                        defender: Piece(kind: target, side: team == .white ? .black : .white))
                    XCTAssertGreaterThanOrEqual(hit.point.z, 0.26, "\(team) \(role) against \(target)")
                }
            }
        }
    }

    func testKnightCapturesFromAboveWhenAllLandingSquaresAreOccupied() throws {
        let fen = "7k/8/2ppp3/2prp3/2ppp3/2N5/8/K7 w - - 0 1"
        XCTAssertTrue(Position(fen: fen)!.legalMoves().contains(Move(uci: "c3d5")!))
        let top = OversizedPiece.size(.rook, side: .black).y
        for pace in GamePace.allCases {
            let p = plan(fen, "c3d5", pace)
            checkBudget(p)
            let flight = try XCTUnwrap(p.segment(.flight))
            let peak = p.frame(at: flight.start + flight.duration / 2)
            XCTAssertGreaterThan(peak.position.y, top)
            for phase in p.phases where phase.start >= flight.end {
                let f = p.frame(at: phase.start)
                XCTAssertEqual(f.position.x, p.destination.x)
                XCTAssertEqual(f.position.z, p.destination.z)
                XCTAssertGreaterThanOrEqual(f.position.y, top)
            }
            XCTAssertEqual(p.contactPoint.y, top)
            XCTAssertEqual(p.frame(at: p.unlock).position, p.destination)
        }
    }

    func testAllOtherRolesAndSpecialMoves() {
        for (fen, move) in [
            ("7k/8/8/3p4/4K3/8/8/8 w - - 0 1", "e4d5"),
            ("7k/8/8/3p4/8/8/B7/4K3 w - - 0 1", "a2d5"),
            ("1r5k/P7/8/8/8/8/8/K7 w - - 0 1", "a7b8q"),
            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2", "e5d6")
        ] {
            for pace in GamePace.allCases {
                let p = plan(fen, move, pace)
                checkBudget(p)
                if move == "e5d6" { XCTAssertEqual(p.capturedSquare, Square("d5")) }
            }
        }
    }

    func testLegacyDAttackDoesNotPlaceWeaponInsidePawnAtImpact() throws {
        for (row, move, reach) in [("4K3", "e4d5", Float(1.02633)), ("4P3", "e4d5", 0.65912),
                                   ("4B3", "e4d5", 0.36729), ("4Q3", "e4d5", 0.95024)] {
            let last = row == "4K3" ? "8" : "K7"
            let p = plan("7k/8/8/3p4/\(row)/8/8/\(last) w - - 0 1", move, look: .legacyD)
            let hit = try XCTUnwrap(p.phases.first { $0.kind == .reaction })
            let frame = p.frame(at: hit.start)
            let gap = simd_distance(frame.position, frame.victim) - reach - 0.2995
            XCTAssertTrue((-0.00001...0.001).contains(gap), "\(row) \(gap)")
        }
    }

    func testJumpClearsKingAndReturnsToSquare() {
        for (row, expected) in [("2K5", Float(2.47)), ("2P5", 1.707), ("8", 0.90)] {
            let last = row == "2K5" ? "8" : "K7"
            let p = plan("7k/8/8/8/\(row)/2N5/8/\(last) w - - 0 1", "c3d5")
            let top = p.frame(at: 0.22 + 0.31)
            XCTAssertEqual(top.position.y, expected, accuracy: 0.001)
            let end = p.frame(at: 1.06)
            XCTAssertEqual(end.position, SIMD3(-0.5, 0, -0.5))
            XCTAssertEqual(end.compression, 1)
            XCTAssertEqual(top.shadow?.opacity ?? 0, 0.2, accuracy: 0.001)
            XCTAssertGreaterThan(top.shadow?.offset ?? 0, 0)
            XCTAssertEqual(p.dust?.count, 12)
        }
    }

    func testVariantRotationAndOverrideChangeActualPoses() {
        var history = MotionHistory()
        let before = Position(fen: shield)!
        let ids = (0..<9).map { history.plan(Move(uci: "d3d5")!, before: before, ply: $0 * 3, pace: .match).variant }
        XCTAssertTrue(zip(ids, ids.dropFirst()).allSatisfy { $0 != $1 })
        for (fen, move, t) in [(horse, "c3d5", 0.4), (shield, "d3d5", 1.11)] {
            let angles = (1...3).map { forced in
                let p = plan(fen, move, forced: forced)
                XCTAssertEqual(p.variant, forced)
                return p.frame(at: t).tilt
            }
            XCTAssertEqual(Set(angles).count, 3)
        }
    }

    func testStableCameraDuringShieldStrike() throws {
        for pace in [GamePace.match, .cinematic] {
            for variant in 1...3 {
                let p = plan(shield, "d3d5", pace, forced: variant)
                let start = try XCTUnwrap(p.segment(.prepare)).start
                let end = try XCTUnwrap(p.segment(.fade)).end
                let distances = try (0..<80).map { i in
                    let camera = try XCTUnwrap(p.frame(at: start + (end - start) * Double(i) / 80).camera)
                    return simd_distance(camera.eye, camera.target)
                }
                XCTAssertLessThanOrEqual(distances.max()! / distances.min()!, 1.02)
            }
        }
    }

    func testHorseRisesAndDipsInAllArenaVariants() throws {
        for variant in 1...3 {
            let p = plan("7k/8/8/8/8/2N5/8/K7 w - - 0 1", "c3d5", forced: variant)
            let flight = try XCTUnwrap(p.segment(.flight))
            let rise = p.frame(at: flight.start + flight.duration / 4)
            let landing = p.frame(at: flight.end)
            XCTAssertLessThanOrEqual(rise.tilt.x * 180 / .pi, -13.99)
            XCTAssertGreaterThanOrEqual(landing.tilt.x * 180 / .pi, 5.99)
            let recovery = p.frame(at: flight.end + 0.04)
            XCTAssertGreaterThan(try XCTUnwrap(recovery.jumpFraction), 0.80)
            XCTAssertEqual(recovery.compression, 1)
        }
    }

    func testVictimKeepsMaterialAndFallsAtContact() throws {
        for pace in GamePace.allCases {
            for (fen, move) in [(shield, "d3d5"), (horse, "c3d5"), ("7k/8/8/3p4/4P3/8/8/K7 w - - 0 1", "e4d5")] {
                let p = plan(fen, move, pace)
                let contact = try XCTUnwrap(p.segment(.contact) ?? p.segment(.reaction)).start
                let end = try XCTUnwrap(p.segment(.fade)).end
                XCTAssertNil(p.frame(at: contact - 0.0001).deathFraction)
                let first = p.frame(at: contact)
                XCTAssertEqual(first.flash, 1)
                XCTAssertEqual(try XCTUnwrap(first.deathFraction), 0.38, accuracy: 0.001)
                XCTAssertGreaterThan(try XCTUnwrap(p.frame(at: contact + 0.01).deathFraction), 0.38)
                let fallen = p.frame(at: end - 0.05)
                XCTAssertEqual(try XCTUnwrap(fallen.deathFraction), 0.83, accuracy: 0.001)
                XCTAssertEqual(fallen.heat, 0)
                XCTAssertNotNil(p.frame(at: end + 0.05).walkCycle)
                XCTAssertTrue(fallen.victimVisible)
                XCTAssertFalse(p.frame(at: end).victimVisible)
            }
        }
    }

    func testDefenderFallsAwayFromOccupiedFile() throws {
        let p = plan("7k/8/3p4/3p4/8/3R4/8/K7 w - - 0 1", "d3d5")
        let fall = try XCTUnwrap(p.fall)
        XCTAssertFalse(fall.confined)
        let axis = simd_normalize(fall.push)
        let obstacle = GrunwaldMotion.world(Square("d6")!)
        for i in 0...16 {
            XCTAssertGreaterThan(simd_distance(p.victimOrigin + axis * Float(i) / 10, obstacle), 0.8)
        }
        let reduced = plan(shield, "d3d5", reduced: true)
        XCTAssertNil(reduced.frame(at: 1.4).deathFraction)
        XCTAssertEqual(reduced.frame(at: 1.4).sparks, 0)
    }

    func testArenaFillsLowerThirdAtContact() throws {
        for aspect: Float in [1.30, 2.17] {
            var history = MotionHistory()
            let p = history.plan(Move(uci: "d3d5")!, before: Position(fen: shield)!, ply: 0,
                                 pace: .cinematic, asset: "pavise_pl", attackDuration: 2.2, aspect: aspect)
            let frame = p.frame(at: try XCTUnwrap(p.segment(.contact)).start)
            let camera = try XCTUnwrap(frame.camera)
            let back = simd_normalize(camera.eye - camera.target)
            let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
            let rotation = simd_quatf(simd_float3x3(columns: (right, simd_cross(back, right), back)))
            let projection = BoardProjection(origin: camera.eye, rotation: rotation, width: 1,
                                             height: aspect, horizontalFOV: camera.fov)
            for foot in [frame.position, frame.victim] {
                XCTAssertGreaterThan(try XCTUnwrap(projection.project(foot)).y / aspect, 2 / 3)
            }
        }
    }

    func testEventsOnceAcrossMissedFramesAndDoubleFinish() {
        for (fen, move, expected) in [
            (shield, "d3d5", [MotionEvent.step, .step, .contact, .fade, .step]),
            (horse, "c3d5", [.takeoff, .landing, .contact, .fade, .step])
        ] {
            let p = plan(fen, move)
            var events = [MotionEvent](), endings = 0
            let run = MotionPlayback(p, emit: { events.append($0) }, render: { if $0.finished { endings += 1 } })
            for time in [0.0, 0.11, 0.11, p.unlock, p.unlock + 1] { run.advance(to: time) }
            run.finish(.skip)
            XCTAssertEqual(events, expected)
            XCTAssertEqual(endings, 1)
        }
    }

    func testLateUpdateShowsExactContactAndKeepsDeadline() {
        let p = plan(shield, "d3d5", .fast)
        var frames = [GrunwaldMotion.Frame](), contacts = 0
        let run = MotionPlayback(p, emit: { if $0 == .contact { contacts += 1 } }, render: { frames.append($0) })
        run.advance(to: 0.53)
        run.advance(to: 0.67) // missed all of the flash from 0.55 to 0.65
        XCTAssertEqual(frames.last?.flash, 1)
        XCTAssertEqual(frames.last?.attackTime ?? 0, 2.2 * 30 / 53, accuracy: 0.001)
        run.advance(to: 0.69)
        XCTAssertEqual(frames.last?.flash, 0)
        run.advance(to: 1.30)
        XCTAssertTrue(frames.last?.finished == true)
        XCTAssertEqual(contacts, 1)
    }

    func testLongRookCaptureCutsAfterTheMarchInBothPaces() {
        let fen = "7k/3p4/8/8/8/8/8/K2R4 w - - 0 1"
        let match = plan(fen, "d1d7")
        XCTAssertNil(match.frame(at: 0).camera)
        XCTAssertEqual(match.frame(at: 0).foot, match.origin)
        XCTAssertNotNil(match.frame(at: match.segment(.prepare)!.start).camera)
        let movie = plan(fen, "d1d7", .cinematic)
        XCTAssertNil(movie.frame(at: 0).camera)
        XCTAssertNotNil(movie.frame(at: movie.segment(.prepare)!.start).camera)
        let fast = plan(fen, "d1d7", .fast)
        XCTAssertEqual(fast.frame(at: 0).foot, fast.origin)
        XCTAssertNil(fast.frame(at: 0).camera)
    }

    func testSkipAndCancelEveryPhaseCommitOnlyOnce() throws {
        for (fen, uci) in [(shield, "d3d5"), (horse, "c3d5"),
                           ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2", "e5d6"),
                           ("1r5k/P7/8/8/8/8/8/K7 w - - 0 1", "a7b8q"),
                           ("4k3/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1")] {
            let p = plan(fen, uci)
            var game = Game(start: Position(fen: fen)!)
            try game.play(p.move)
            let committed = game.position.fen
            let squares = (0..<64).map { Square(file: $0 % 8, rank: $0 / 8)! }
            let initial = Position(fen: fen)!
            for phase in p.phases {
                for reason in [MotionPlayback.End.skip, .cancel] {
                    var displayed: [Square: Piece] = [:]
                    for square in squares { displayed[square] = initial[square] }
                    let promoted = p.move.promotion.map { Piece(kind: $0, side: p.piece.side) }
                    let actors = p.place(in: &displayed, promoted: promoted)
                    XCTAssertEqual(actors.victim, p.victimPiece)
                    var endings = 0, events = [MotionEvent]()
                    let run = MotionPlayback(p, emit: { events.append($0) }, render: { frame in
                        guard frame.finished else { return }
                        endings += 1
                        XCTAssertNil(frame.camera)
                        XCTAssertFalse(frame.victimVisible)
                        XCTAssertEqual(frame.position, GrunwaldMotion.world(p.move.to))
                        if let rook = p.castlingRook { XCTAssertEqual(frame.rookPosition, GrunwaldMotion.world(rook.to)) }
                        for square in squares {
                            XCTAssertEqual(displayed[square], game.position[square], "\(uci) \(square.algebraic)")
                        }
                    })
                    run.advance(to: phase.start + phase.duration / 2)
                    let count = events.count
                    run.finish(reason)
                    run.finish(.skip)
                    run.advance(to: p.unlock)
                    XCTAssertEqual(endings, 1)
                    XCTAssertEqual(events.count, count)
                    XCTAssertEqual(run.end, reason)
                    XCTAssertEqual(game.position.fen, committed)
                }
            }
        }
    }

    func testMotionRestrictionsAndOcclusion() {
        for pace in GamePace.allCases {
            let reduced = plan(horse, "c3d5", pace, reduced: true)
            XCTAssertNil(reduced.shot)
            XCTAssertFalse(reduced.shake)
            XCTAssertFalse(reduced.flash)
            XCTAssertNil(reduced.dust)
            XCTAssertNil(reduced.frame(at: 0.5).shadow)
            let blocked = plan("7k/8/8/2ppp3/2p1p3/3R4/8/4K3 w - - 0 1", "d3d5", pace)
            XCTAssertEqual(blocked.shot != nil, pace != .fast)
            if pace != .fast { XCTAssertFalse(blocked.shot?.dimmed.isEmpty ?? true) }
            let legacy = plan("7k/8/8/2ppp3/2p1p3/3R4/8/4K3 w - - 0 1", "d3d5", pace, look: .legacyD)
            XCTAssertNil(legacy.shot)
            let clear = plan(shield, "d3d5", pace)
            XCTAssertEqual(clear.shot != nil, pace != .fast)
            let capture = plan(horse, "c3d5", pace)
            XCTAssertEqual(capture.shot != nil, pace != .fast)
        }
    }

    func testPaceMigration() {
        for (fast, close, expected) in [(true, false, GamePace.fast), (true, true, .fast),
                                        (false, true, .cinematic), (false, false, .match)] {
            let preferences = PaceSettings(saved: nil, fast: fast, closeups: close)
            XCTAssertEqual(preferences.selection, expected)
        }
    }

    func testMissingPreferenceUsesMatchInEveryChapterWithoutSaving() {
        let suite = "PaceTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PaceSettings.read(defaults)
        XCTAssertEqual(preferences.selection, .match)
        XCTAssertEqual(preferences.options(for: "grunwald-1410").pace, .match)
        XCTAssertEqual(preferences.options(for: "orsza-1514").pace, .match)
        XCTAssertNil(defaults.object(forKey: GamePace.key))
        defaults.set(true, forKey: "fastPlay")
        XCTAssertEqual(PaceSettings.read(defaults).selection, .fast)
        for choice in GamePace.allCases {
            choice.save(defaults)
            let flags = PaceSettings.read(defaults).options(for: "cedynia-972")
            XCTAssertEqual(flags.fastPlay, choice == .fast)
            XCTAssertEqual(flags.duelCloseups, choice == .cinematic)
            XCTAssertEqual(PaceSettings.read(defaults).selection, choice)
        }
    }

    func testAllChapterPacesUseTheSameCaptureAndQuietMoveRules() throws {
        let m = Move(uci: "d3d5")!, before = Position(fen: shield)!
        for chapter in ["cedynia-972", "niemcza-1017", "krakow-1345", "grunwald-1410", "orsza-1514", "wieden-1683"] {
            for choice in GamePace.allCases {
                let settings = PaceSettings(saved: choice, fast: nil, closeups: nil)
                let pace = try XCTUnwrap(settings.options(for: chapter).pace, chapter)
                XCTAssertEqual(pace, choice)
                var history = MotionHistory(look: GrunwaldLook.forChapter(chapter))
                let quiet = history.plan(Move(uci: "g1f3")!, before: .start, ply: 0, pace: pace)
                XCTAssertNil(quiet.shot)
                let capture = history.plan(m, before: before, ply: 1, pace: pace,
                                           asset: chapter + "_pavise_pl", attackDuration: 2.2)
                XCTAssertEqual(capture.clipImpact, 2.2 * 30 / 53, accuracy: 0.001)
                XCTAssertEqual(capture.shot != nil, choice != .fast)
            }
        }
    }
}

extension GrunwaldMotionTests {
    func testArenaCloseupProjectionAndBoardReturn() throws {
        for pace in [GamePace.match, .cinematic] {
            for variant in 1...3 {
                for (fen, move) in [(shield, "d3d5"), ("7k/8/8/3q4/8/2N5/8/K7 w - - 0 1", "c3d5"),
                                    ("7k/8/8/3r4/8/8/3Q4/K7 w - - 0 1", "d2d5")] {
                    let p = plan(fen, move, pace, forced: variant)
                    let shot = try XCTUnwrap(p.shot, "\(pace) \(variant) \(move)")
                    let victim = try XCTUnwrap(p.victimPiece)
                    let initialSize = OversizedPiece.size(p.piece.kind, side: p.piece.side)
                    for i in 0..<120 {
                        let time = shot.start + Double(i) / 120 * (shot.end - shot.start)
                        let frame = p.frame(at: time)
                        let camera = try XCTUnwrap(frame.camera)
                        XCTAssertEqual(camera.fov, 42)
                        let back = simd_normalize(camera.eye - camera.target)
                        let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
                        let rotation = simd_quatf(simd_float3x3(columns: (right, simd_cross(back, right), back)))
                        let projection = BoardProjection(origin: camera.eye, rotation: rotation, width: 402,
                                                         height: 535, horizontalFOV: camera.fov)
                        for (center, piece) in [(frame.position, p.piece), (frame.victim, victim)] {
                            if piece == victim && !frame.victimVisible { continue }
                            let size = OversizedPiece.size(piece.kind, side: piece.side)
                            for x in [-size.x / 2, size.x / 2] {
                                for z in [-size.z / 2, size.z / 2] {
                                    for y in [0, size.y + OversizedPiece.baseHeight] {
                                        let point = center + camera.side * x + p.direction * z + SIMD3(0, y, 0)
                                        let screen = try XCTUnwrap(projection.project(point))
                                        XCTAssertTrue((0...402).contains(screen.x) && (0...535).contains(screen.y),
                                                      "\(move) \(time) \(screen)")
                                    }
                                }
                            }
                        }
                    }
                    let final = p.frame(at: p.unlock)
                    XCTAssertEqual(final.position, p.destination)
                    XCTAssertNil(final.camera)
                    XCTAssertEqual(final.tilt, .zero)
                    XCTAssertEqual(final.compression, 1)
                    XCTAssertEqual(initialSize.y * final.compression, initialSize.y)
                }
            }
        }
    }

    func testQuietKnightJumpsKeepTheBoardCameraAndTheJumpClip() throws {
        let board = GrunwaldTrial.jump.makeBoard(human: .white)
        for pace in GamePace.allCases {
            for (fen, move) in [(board.game.position.fen, "c3d5"), (Position.start.fen, "g1f3")] {
                let p = plan(fen, move, pace)
                XCTAssertNil(p.victimPiece)
                XCTAssertNil(p.shot, "\(move) \(pace)")
                let flight = try XCTUnwrap(p.segment(.flight))
                let midair = p.frame(at: flight.start + flight.duration / 2)
                XCTAssertGreaterThan(midair.foot.y, 0)
                XCTAssertNotNil(midair.jumpFraction)
                XCTAssertTrue((0...60).allSatisfy { p.frame(at: p.unlock * Double($0) / 60).camera == nil })
                XCTAssertEqual(p.frame(at: p.unlock).position, p.destination)
            }
        }
    }

    func testRealClockEndsAndUnlocksWithoutRenderTicks() async throws {
        let trial = GrunwaldTrial.shieldBearer
        let board = trial.makeBoard(human: .white)
        let runPlan = plan(shield, "d3d5", .fast)
        var finished = 0
        let run = MotionPlayback(runPlan, emit: { _ in }, render: { if $0.finished { finished += 1 } })
        board.onMoveApplied = { _, _ in await run.play(from: .now) }
        board.enable()
        let times = try await trial.play(on: board)
        let duration = try XCTUnwrap(times.first?.elapsed)
        print("Wxd5, SwiftPM, Szybki, bez renderowania \(duration)")
        XCTAssertGreaterThanOrEqual(duration, .milliseconds(1300))
        XCTAssertLessThanOrEqual(duration, .milliseconds(1500))
        XCTAssertFalse(board.isInputLocked)
        XCTAssertEqual(run.end, .completed)
        XCTAssertEqual(finished, 1)
        board.stop()
    }

    func testRealSkipAndParentCancellationReleaseOnlyOwnMove() async throws {
        for cancel in [true, false] {
            let trial = GrunwaldTrial.shieldBearer
            let board = trial.makeBoard(human: .white)
            var finished = 0
            let p = plan(shield, "d3d5", .cinematic)
            let run = MotionPlayback(p, emit: { _ in }, render: { if $0.finished { finished += 1 } })
            let started = AsyncStream<Void>.makeStream()
            board.onMoveApplied = { _, _ in
                started.continuation.yield()
                await run.play(from: .now)
            }
            board.enable()
            let driver = Task { try await trial.play(on: board) }
            for await _ in started.stream { break }
            started.continuation.finish()
            XCTAssertTrue(board.animating)
            if cancel { board.stop() }
            else { run.finish(.skip); run.finish(.skip) }
            _ = await driver.result
            if !cancel { XCTAssertFalse(board.isInputLocked) }
            XCTAssertEqual(run.end, cancel ? .cancel : .skip)
            XCTAssertEqual(board.game.position.fen, "1nr2rk1/pb3ppp/1p6/3R4/8/8/PPQ2PPP/4R1K1 b - - 0 21")
            XCTAssertEqual(finished, 1)
            board.stop()
        }
    }
}

extension GrunwaldMotionTests {
    func testLongMarchStaysVisibleAndCameraHoldsThroughoutTheJump() throws {
        for pace in GamePace.allCases {
            let rook = plan("7k/3p4/8/8/8/8/8/K2R4 w - - 0 1", "d1d7", pace)
            XCTAssertEqual(rook.frame(at: 0).position, rook.origin)
            XCTAssertGreaterThan(rook.steps, 5)
            let jump = plan(horse, "c3d5", pace)
            if pace == .fast {
                XCTAssertNil(jump.shot)
                XCTAssertNil(rook.shot)
                continue
            }
            let end = try XCTUnwrap(jump.shot).end
            XCTAssertEqual(end, pace == .match ? jump.segment(.occupy)!.start : jump.unlock)
            let start = try XCTUnwrap(jump.frame(at: 0).camera)
            for i in 1...60 {
                let frame = jump.frame(at: end * Double(i) / 61)
                let camera = try XCTUnwrap(frame.camera)
                XCTAssertLessThan(simd_distance(start.eye, camera.eye), 0.001)
                XCTAssertLessThan(simd_distance(start.target, camera.target), 0.001)
            }
        }
    }

    func testAdjacentCaptureDoesNotStepBackOrSprintOntoTheSquare() throws {
        for uci in ["e4d5", "e4f5"] {
            let p = plan("7k/8/8/3p1p2/4P3/8/8/K7 w - - 0 1", uci)
            let occupy = try XCTUnwrap(p.segment(.occupy))
            XCTAssertGreaterThanOrEqual(occupy.duration, 0.38)
            for i in 0...100 {
                let frame = p.frame(at: p.unlock * Double(i) / 100)
                XCTAssertGreaterThanOrEqual(simd_dot(frame.position - p.origin, p.direction), -0.0001)
            }
        }
    }
}

extension GrunwaldMotionTests {
    func testJumpClipFollowsHoovesWithoutStretchingRider() throws {
        for pace in GamePace.allCases {
            let jump = plan(horse, "c3d5", pace)
            let flight = try XCTUnwrap(jump.segment(.flight))
            for (time, phase) in [(0.0, Float(0)), (flight.start, 0.20),
                                  (flight.start + flight.duration / 2, 0.50), (flight.end, 0.80)] {
                let frame = jump.frame(at: time)
                XCTAssertEqual(try XCTUnwrap(frame.jumpFraction), phase, accuracy: 0.0001)
                XCTAssertNil(frame.walkCycle)
                XCTAssertEqual(frame.compression, 1)
            }
            XCTAssertNil(jump.frame(at: jump.unlock).jumpFraction)
            XCTAssertNil(plan(horse, "c3d5", pace, reduced: true).frame(at: 0.33).jumpFraction)
        }
    }

    func testStrideFollowsDistanceAndFourCycleClips() throws {
        for (role, travel) in [("R", Float(1.28)), ("B", 4 * 1.36), ("Q", 1.24)] {
            let diagonal = role == "B"
            let p = plan("7k/8/8/8/8/8/8/K2" + role + "4 w - - 0 1", diagonal ? "d1h5" : "d1d7")
            let halfway = p.frame(at: p.unlock / 2)
            let cycle = try XCTUnwrap(halfway.walkCycle)
            XCTAssertEqual(cycle * travel, simd_distance(halfway.foot, p.origin), accuracy: 0.01)
        }
    }
}

extension GrunwaldMotionTests {
    func testCastlingGuardTakesOwnStepsAndJumpEndsAtRest() throws {
        let castle = plan("7k/8/8/8/8/8/8/R3K3 w Q - 0 1", "e1c1")
        let middle = castle.frame(at: castle.unlock / 2)
        XCTAssertGreaterThan(try XCTUnwrap(middle.rookCycle), 1.5)
        let jump = plan("7k/8/8/8/8/8/8/1N2K3 w - - 0 1", "b1c3")
        let rest = OversizedPiece.knightRest(at: jump.move.to, side: .white)
        for t in [jump.unlock - 0.001, jump.unlock] {
            let facing = try XCTUnwrap(jump.frame(at: t).knightFacing)
            XCTAssertLessThan(simd_distance(facing.act([0,0,1]), rest.act([0,0,1])), 0.001)
        }
    }
}

extension GrunwaldMotionTests {
    func testQueenRecaptureHasRoomForStepsAndLongAttacksDoNotSlide() throws {
        for (fen, move) in [
            ("3qk3/8/8/3P4/8/8/8/K7 b - - 0 1", "d8d5"),
            ("7k/8/8/8/8/8/K7/1Q5r w - - 0 1", "b1h1")
        ] {
            let p = plan(fen, move)
            let approach = try XCTUnwrap(p.segment(.approach))
            XCTAssertLessThanOrEqual(simd_distance(p.origin, p.stance) / Float(approach.duration), 5.2)
            checkBudget(p)
        }
    }
}

extension GrunwaldMotionTests {
    func testCinematicKeepsFallenHeadAndFeetInFrame() throws {
        for (fen, move) in [
            ("7k/8/8/3p4/8/8/3Q4/K7 w - - 0 1", "d2d5"),
            ("7k/8/8/3p4/8/2N5/8/K7 w - - 0 1", "c3d5"),
            (shield, "d3d5")
        ] {
            let p = plan(fen, move, .cinematic)
            let fall = try XCTUnwrap(p.fall)
            let frame = p.frame(at: try XCTUnwrap(p.segment(.fade)).start + 0.24)
            let camera = try XCTUnwrap(frame.camera)
            let back = simd_normalize(camera.eye - camera.target)
            let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
            let rotation = simd_quatf(simd_float3x3(columns: (right, simd_cross(back, right), back)))
            let lens = BoardProjection(origin: camera.eye, rotation: rotation, width: 402, height: 535, horizontalFOV: camera.fov)
            // Furthest vertex of soldier_tk at the end of its death clip, recentered at the heels.
            let head = frame.victim + simd_normalize(fall.push) * 1.76 + SIMD3(0, 0.22, 0)
            for point in [head, frame.position, frame.victim] {
                let px = try XCTUnwrap(lens.project(point))
                XCTAssertTrue((0...402).contains(px.x) && (0...535).contains(px.y), "\(move) \(px)")
            }
        }
    }
}
