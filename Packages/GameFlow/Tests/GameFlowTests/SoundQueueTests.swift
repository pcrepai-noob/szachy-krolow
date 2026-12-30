import ChessCore
import Foundation
import XCTest
@testable import GameFlow

@MainActor
final class SoundQueueTests: XCTestCase {
    private let shield = Position(fen: "1nr2rk1/pb3ppp/1p6/3p4/8/3R4/PPQ2PPP/4R1K1 w - - 0 21")!
    private let horse = Position(fen: "7k/8/8/3p4/2K5/2N5/8/8 w - - 0 1")!
    private let promotion = Position(fen: "7k/P7/8/8/8/8/8/K7 w - - 0 1")!
    private let manifest = Data("""
        {"files":[
          {"file":"sk_step_01.m4a","group":"step","gain":0.31},
          {"file":"sk_step_02.m4a","group":"step","gain":0.31},
          {"file":"sk_step_03.m4a","group":"step","gain":0.31},
          {"file":"sk_step_03.m4a","group":"step","gain":0.31},
          {"file":"sk_../bad.m4a","group":"step","gain":0.31}
        ]}
        """.utf8)

    func testThirtyStepsUseAllThreeFilesPerCycleWithoutRepeatingAcrossCycles() throws {
        var bank = CueBank(manifest: manifest) { _ in true }
        var last: String?
        for _ in 0..<10 {
            var files = Set<String>()
            for _ in 0..<3 {
                let track = try XCTUnwrap(bank.next(.step, at: 0))
                XCTAssertNotEqual(last, track.file)
                XCTAssertEqual(track.gain, 0.31)
                files.insert(track.file)
                last = track.file
            }
            XCTAssertEqual(files, ["sk_step_01.m4a", "sk_step_02.m4a", "sk_step_03.m4a"])
        }
    }

    func testMissingFilesUseRemainingPoolThenThrottleSingletonOrFallBack() {
        var two = CueBank(manifest: manifest) { !$0.contains("02") }
        let files = (0..<24).compactMap { two.next(.step, at: Double($0))?.file }
        XCTAssertEqual(files.count, 24)
        XCTAssertEqual(Set(files), ["sk_step_01.m4a", "sk_step_03.m4a"])
        XCTAssertTrue(zip(files, files.dropFirst()).allSatisfy(!=))
        var one = CueBank(manifest: manifest) { $0 == "sk_step_02.m4a" }
        XCTAssertEqual(one.next(.step, at: 1)?.file, "sk_step_02.m4a")
        XCTAssertNil(one.next(.step, at: 1.1))
        XCTAssertEqual(one.next(.step, at: 3)?.file, "sk_step_02.m4a")
        for data in [nil, Data("bad".utf8), manifest] {
            var bank = CueBank(manifest: data) { _ in false }
            XCTAssertNil(bank.next(.select, at: 0))
            XCTAssertEqual(bank.next(.pavise, at: 0)?.file, "steel_clash.m4a")
            XCTAssertNil(bank.next(.contact, at: 0.1))
            XCTAssertEqual(bank.next(.contact, at: 2)?.file, "steel_clash.m4a")
        }
    }

    func testPreparingACancelledMoveDoesNotConsumeOrRepeatTheNextSample() throws {
        var bank = CueBank(manifest: manifest) { _ in true }
        var last: String?
        for _ in 0..<24 {
            let prepared = try XCTUnwrap(bank.preview(.step))
            XCTAssertEqual(bank.preview(.step)?.file, prepared.file)
            XCTAssertEqual(bank.next(.step, at: 0)?.file, prepared.file)
            XCTAssertNotEqual(last, prepared.file)
            last = prepared.file
        }
    }

    func testMissingLandingTrackDoesNotInterruptConfirmedMove() async throws {
        let board = GrunwaldTrial.jump.makeBoard(human: .white)
        var queue = SoundQueue()
        var bank = CueBank(manifest: nil) { _ in false }
        var files = [String]()
        board.onMoveApplied = { move, before in
            queue.begin(move, before: before, ply: 1)
            files = queue.instant(ply: 1).compactMap { bank.next($0, at: 1)?.file }
        }
        board.enable()
        _ = try await GrunwaldTrial.jump.play(on: board)
        XCTAssertEqual(files, ["footsteps_armor.m4a"])
        XCTAssertEqual(board.game.moves.map(\.uci), ["c3d5"])
        XCTAssertEqual(board.game.position[Square("d5")!], Piece(kind: .knight, side: .white))
        XCTAssertFalse(board.animating)
        board.stop()
    }

    func testSelectionAndRareLayersDoNotFireForPreviewOrEveryStep() {
        var queue = SoundQueue()
        XCTAssertEqual(queue.selection(Square("e2"), in: .start), [.select])
        for square in [nil, Square("e7"), Square("e4")] {
            XCTAssertEqual(queue.selection(square, in: .start), [])
        }
        queue.begin(Move(uci: "d3d5")!, before: shield, ply: 5)
        XCTAssertEqual(queue.impacts, [.pavise])
        XCTAssertEqual(queue.motion(.step, ply: 5), [.plate, .mail])
        XCTAssertEqual(queue.motion(.step, ply: 5), [.plate])
        queue.begin(Move(uci: "c3d5")!, before: horse, ply: 6)
        XCTAssertEqual(queue.impacts, [.landing, .contact])
        XCTAssertEqual(queue.motion(.takeoff, ply: 6), [.hoof])
        queue.begin(Move(uci: "e2e4")!, before: .start, ply: 10)
        XCTAssertEqual(queue.motion(.step, ply: 10), [.step, .cloth])
        queue.stop()
        XCTAssertTrue(queue.selection(Square("e2"), in: .start).isEmpty)
    }

    func testLegacyPlaybackRetainsOriginalRecordingsWithoutAutomaticCheering() {
        var queue = SoundQueue(grunwald: false)
        XCTAssertTrue(queue.selection(Square("d3"), in: shield).isEmpty)
        queue.begin(Move(uci: "d3d5")!, before: shield, ply: 5)
        XCTAssertEqual(queue.motion(.step, ply: 5), [.footstepsArmor])
        XCTAssertEqual(queue.motion(.contact, ply: 5), [.steelClash])
        XCTAssertEqual(queue.motion(.fade, ply: 5), [.bodyFall])
        XCTAssertEqual(queue.finish(ply: 5, status: .ongoing, inCheck: true, at: 0), [.drumCheck])
    }

    func testResumingStartsOnlyWindAndIgnoresAlreadyCommittedPlies() {
        var queue = SoundQueue(played: 4)
        XCTAssertEqual(queue.opening, [.ambienceWind])
        queue.begin(Move(uci: "d3d5")!, before: shield, ply: 4)
        XCTAssertTrue(queue.motion(.contact, ply: 4).isEmpty)
        XCTAssertTrue(queue.finish(ply: 4, status: .checkmate(winner: .white), inCheck: true, at: 0).isEmpty)
        queue.begin(Move(uci: "d3d5")!, before: shield, ply: 5)
        XCTAssertEqual(queue.motion(.contact, ply: 5), [.pavise])
        XCTAssertEqual(SoundQueue().opening, [.ambienceWind, .hornStart])
    }

    func testPlaybackEmitsOneAudibleImpactAndLandingAtTheirVisiblePhases() {
        for pace in GamePace.allCases {
            for (position, uci, expected) in [(shield, "d3d5", [SoundCue.pavise]),
                                               (horse, "c3d5", [.landing, .contact])] {
                var history = MotionHistory(), queue = SoundQueue()
                let move = Move(uci: uci)!
                let plan = history.plan(move, before: position, ply: 0, pace: pace)
                queue.begin(move, before: position, ply: 1)
                var heard = [SoundCue]()
                let run = MotionPlayback(plan, emit: { event in
                    heard += queue.motion(event, ply: 1)
                }, render: { _ in })
                for phase in plan.phases {
                    run.advance(to: phase.start)
                    run.advance(to: phase.start)
                    if phase.kind == .land { XCTAssertEqual(heard.last, .landing) }
                    if phase.kind == .contact { XCTAssertEqual(heard.last, expected.last) }
                    if phase.kind == .fade { XCTAssertEqual(heard.last, .embers) }
                }
                run.completeImmediately()
                XCTAssertEqual(heard.filter { [.landing, .contact, .pavise].contains($0) }, expected)
                XCTAssertEqual(heard.filter { $0 == .embers }.count, 1)
                XCTAssertTrue(heard.contains(uci == "c3d5" ? .hoof : .plate))
                XCTAssertFalse(heard.contains(where: \.isCrowd))
            }
        }
    }

    func testTwoConfirmedCapturesHaveSeparateContactsAndNoCrowd() async throws {
        let board = GrunwaldTrial.twoCaptures.makeBoard(human: .white)
        var queue = SoundQueue(), history = MotionHistory()
        var contacts = [String](), heard = [SoundCue]()
        board.onMoveApplied = { move, before in
            let ply = board.game.moves.count
            queue.begin(move, before: before, ply: ply)
            let plan = history.plan(move, before: before, ply: ply - 1, pace: .match)
            let run = MotionPlayback(plan, emit: { event in
                let cues = queue.motion(event, ply: ply)
                if cues.contains(.contact) { contacts.append(move.uci) }
                heard += cues
            }, render: { _ in })
            run.completeImmediately()
            heard += queue.finish(ply: ply, status: board.game.status, inCheck: false, at: 0)
        }
        board.enable()
        _ = try await GrunwaldTrial.twoCaptures.play(on: board)
        board.stop()
        XCTAssertEqual(contacts, ["e4d5", "d8d5"])
        XCTAssertFalse(heard.contains(where: \.isCrowd))
    }

    func testSkipBeforeContactDoesNotReplayItAtTheDeadline() throws {
        var queue = SoundQueue(), history = MotionHistory()
        let move = Move(uci: "d3d5")!
        queue.begin(move, before: shield, ply: 1)
        let plan = history.plan(move, before: shield, ply: 0, pace: .match)
        var cues = [SoundCue]()
        let playback = MotionPlayback(plan, emit: { cues += queue.motion($0, ply: 1) }, render: { _ in })
        let contact = try XCTUnwrap(plan.segment(.contact))
        playback.advance(to: contact.start - 0.001)
        playback.finish(.skip)
        playback.advance(to: plan.unlock)
        XCTAssertEqual(cues, [.plate, .plate])
        XCTAssertEqual(queue.finish(ply: 1, status: .ongoing, inCheck: true, at: 5), [.check])
        XCTAssertTrue(queue.motion(.contact, ply: 1).isEmpty)
    }

    func testInstantBoardDoesNotStackStepsAndUsesSameLandingOrContact() {
        var queue = SoundQueue()
        for (i, row) in [(Position.start, "e2e4", [SoundCue.step]), (shield, "d3d5", [.pavise]),
                         (Position.start, "b1c3", [.landing]), (horse, "c3d5", [.landing, .contact])].enumerated() {
            queue.begin(Move(uci: row.1)!, before: row.0, ply: i + 1)
            XCTAssertEqual(queue.instant(ply: i + 1), row.2)
        }
    }

    func testMateSuppressesCheckAndOnlyTheWinnerOrSharedTableGetsVictory() throws {
        var game = try Game(pgn: "1. f3 e5 2. g4 *")
        let before = game.position, move = Move(uci: "d8h4")!
        try game.play(move)
        XCTAssertTrue(game.position.isInCheck)
        for player: Side? in [nil, .black, .white] {
            var queue = SoundQueue(player: player)
            queue.begin(move, before: before, ply: 4)
            let heard = queue.finish(ply: 4, status: game.status, inCheck: game.position.isInCheck, at: 9)
            XCTAssertEqual(heard, player == .white ? [] : [.hornVictory, .cheerCrowd])
            XCTAssertEqual(queue.finish(ply: 4, status: game.status, inCheck: true, at: 30), [])
        }
    }

    func testCheckDrawPromotionAndTwentySecondCrowdInterval() {
        var queue = SoundQueue()
        let move = Move(uci: "a7a8q")!
        for (i, time) in [2.0, 21.99, 22.0].enumerated() {
            queue.begin(move, before: promotion, ply: i + 1)
            let sounds = queue.finish(ply: i + 1, status: .ongoing, inCheck: true, at: time)
            XCTAssertEqual(sounds.filter { !$0.isCrowd }, [.promote, .check])
            XCTAssertEqual(sounds.filter(\.isCrowd), i == 1 ? [] : [.cheerCrowd])
        }
        queue.begin(move, before: promotion, ply: 4)
        let draw = queue.finish(ply: 4, status: .draw(.stalemate), inCheck: false, at: 60)
        XCTAssertFalse(draw.contains(.hornVictory) || draw.contains(where: \.isCrowd))
    }

    func testQueenCaptureAndFinaleShareCrowdCooldownButVictoryStillSounds() {
        let position = Position(fen: "7k/8/8/3q4/4P3/8/8/K7 w - - 0 1")!
        var queue = SoundQueue()
        queue.begin(Move(uci: "e4d5")!, before: position, ply: 1)
        XCTAssertEqual(queue.finish(ply: 1, status: .ongoing, inCheck: false, at: 30), [.crowdIdle])
        queue.begin(Move(uci: "d8h4")!, before: .start, ply: 2)
        XCTAssertEqual(queue.finish(ply: 2, status: .checkmate(winner: .black), inCheck: true, at: 39),
                       [.hornVictory])
    }

    func testCancelStopAndLateCallbacksCannotPlayQueuedEvents() {
        var queue = SoundQueue(), history = MotionHistory()
        let move = Move(uci: "d3d5")!
        let plan = history.plan(move, before: shield, ply: 0, pace: .cinematic)
        queue.begin(move, before: shield, ply: 1)
        var sounds = [SoundCue]()
        let run = MotionPlayback(plan, emit: { sounds += queue.motion($0, ply: 1) }, render: { _ in })
        run.advance(to: 0)
        XCTAssertEqual(sounds, [.plate])
        queue.cancel()
        run.completeImmediately()
        XCTAssertEqual(sounds, [.plate])
        queue.begin(move, before: shield, ply: 2)
        XCTAssertTrue(queue.motion(.contact, ply: 1).isEmpty)
        XCTAssertEqual(queue.motion(.contact, ply: 2), [.pavise])
        XCTAssertTrue(queue.motion(.contact, ply: 2).isEmpty)
        queue.stop()
        queue.begin(move, before: shield, ply: 3)
        for ply in 2...3 {
            XCTAssertTrue(queue.motion(.step, ply: ply).isEmpty)
            XCTAssertTrue(queue.finish(ply: ply, status: .checkmate(winner: .white), inCheck: true, at: 21).isEmpty)
        }
    }

    func testChapterOverridesOnlyAvailableGroups() throws {
        let local = Data(#"{"files":[{"file":"sk_step_era.m4a","group":"step","gain":0.55}]}"#.utf8)
        var bank = CueBank(manifest: manifest, chapter: local) { _ in true }
        XCTAssertEqual(bank.next(.step, at: 1)?.file, "sk_step_era.m4a")
        XCTAssertEqual(bank.next(.ambienceWind, at: 1)?.file, "ambience_wind.m4a")
        bank = CueBank(manifest: manifest, chapter: local) { !$0.contains("era") }
        XCTAssertTrue(try XCTUnwrap(bank.next(.step, at: 1)).file.hasPrefix("sk_step_0"))
    }

    func testExistingMuteAndIndependentEffectAndAmbienceLevels() throws {
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        XCTAssertEqual(SoundSettings.read(defaults).level(for: .step), 1)
        XCTAssertNil(defaults.object(forKey: "soundEnabled"))
        defaults.set("NO", forKey: SoundSettings.enabledKey)
        XCTAssertEqual(SoundSettings.read(defaults).level(for: .hornStart), 0)
        defaults.set(false, forKey: "soundEnabled")
        defaults.set(0.25, forKey: SoundSettings.effectsKey)
        defaults.set(0.75, forKey: SoundSettings.ambienceKey)
        let muted = SoundSettings.read(defaults)
        for cue in [SoundCue.step, .hornVictory, .crowdIdle, .ambienceWind, .cheerCrowd] {
            XCTAssertEqual(muted.level(for: cue), 0)
        }
        XCTAssertFalse(defaults.bool(forKey: "soundEnabled"))
        defaults.set(true, forKey: "soundEnabled")
        XCTAssertEqual(SoundSettings.read(defaults).level(for: .cheerCrowd), 0)
        XCTAssertEqual(SoundSettings.read(defaults).level(for: .crowdIdle), 0)
        defaults.set(true, forKey: SoundSettings.crowdKey)
        let settings = SoundSettings.read(defaults)
        XCTAssertEqual(settings.level(for: .landing), 0.25)
        XCTAssertEqual(settings.level(for: .hornVictory), 0.25)
        XCTAssertEqual(settings.level(for: .ambienceWind), 0.75)
        XCTAssertEqual(settings.level(for: .cheerCrowd), 0.75)
        XCTAssertEqual(settings.level(for: .crowdIdle), 0.75)
    }
}
