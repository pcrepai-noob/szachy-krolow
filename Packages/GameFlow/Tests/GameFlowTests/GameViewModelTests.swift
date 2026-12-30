import ChessCore
import XCTest
@testable import GameFlow

private func waitForSignal(_ signal: XCTestExpectation, file: StaticString = #filePath, line: UInt = #line) async {
    let result = await XCTWaiter.fulfillment(of: [signal], timeout: 2)
    XCTAssertEqual(result, .completed, file: file, line: line)
}

@MainActor
final class GameViewModelTests: XCTestCase {
    func testHumanMoveThenEngineReplies() async {
        let source = StubMoveSource(["e7e5"])
        let vm = GameViewModel(human: .white, opponent: source)
        var animated: [String] = []
        vm.onMoveApplied = { move, before in
            XCTAssertNotNil(before[move.from])
            XCTAssertEqual(vm.game.moves.last, move)
            XCTAssertTrue(vm.isInputLocked)
            animated.append(move.uci)
        }

        await vm.tap(square("e2"))
        XCTAssertEqual(vm.targets, Set([square("e3"), square("e4")]))
        await vm.tap(square("e4"))

        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4", "e7e5"])
        XCTAssertEqual(animated, ["e2e4", "e7e5"])
        XCTAssertEqual(source.positions.first?.sideToMove, .black)
        XCTAssertEqual(source.positions.first?[square("e4")], Piece(kind: .pawn, side: .white))
        XCTAssertFalse(vm.isInputLocked)
        XCTAssertNil(vm.selected)
        XCTAssertTrue(vm.targets.isEmpty)
    }

    func testInputLockedWhileOpponentThinks() async {
        let animationStarted = expectation(description: "Human animation started")
        let engineStarted = expectation(description: "Engine search started")
        let animationGate = Gate()
        let engineGate = Gate()
        let source = StubMoveSource(["e7e5"])
        source.beforeReply = {
            engineStarted.fulfill()
            await engineGate.wait()
        }
        let vm = GameViewModel(human: .white, opponent: source)
        vm.onMoveApplied = { move, _ in
            if move.uci == "e2e4" {
                animationStarted.fulfill()
                await animationGate.wait()
            }
        }
        await vm.tap(square("e2"))
        let turn = Task { await vm.tap(square("e4")) }
        await waitForSignal(animationStarted)

        XCTAssertTrue(vm.isInputLocked)
        XCTAssertEqual(source.calls, 0, "The engine must wait for onMoveApplied")
        await vm.tap(square("d2"))
        await vm.tap(square("d4"))
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4"])
        XCTAssertNil(vm.selected)

        animationGate.open()
        await waitForSignal(engineStarted)
        XCTAssertTrue(vm.isInputLocked)
        await vm.start()
        await vm.tap(square("g1"))
        await vm.tap(square("f3"))
        XCTAssertEqual(source.calls, 1, "Resuming must not start a second search")
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4"])

        engineGate.open()
        await turn.value
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4", "e7e5"])
        XCTAssertFalse(vm.isInputLocked)
    }

    func testCaptureReplyWaitsForDuelIncludingEnPassantAndPromotion() async {
        for (fen, uci, victim) in [
            ("4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", "e4d5", "d5"),
            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6", "d5"),
            ("1r2k3/P7/8/8/8/8/8/4K3 w - - 0 1", "a7b8q", "b8")
        ] {
            let duelStarted = expectation(description: "Duel started: \(uci)")
            let duelGate = Gate()
            let source = StubMoveSource(["e8f7"])
            let vm = GameViewModel(human: .white, opponent: source, start: position(fen))
            let capture = Move(uci: uci)!
            vm.onMoveApplied = { move, before in
                if move == capture {
                    XCTAssertEqual(before[self.square(victim)]?.side, .black)
                    duelStarted.fulfill()
                    await duelGate.wait()
                }
            }
            await vm.tap(capture.from)
            let turn = Task {
                await vm.tap(capture.to)
                if let promotion = capture.promotion { await vm.choosePromotion(promotion) }
            }
            await waitForSignal(duelStarted)
            XCTAssertTrue(vm.isInputLocked)
            XCTAssertEqual(source.calls, 0, "The engine must wait for the entire duel")
            await vm.start()
            await vm.tap(square("e1"))
            XCTAssertNil(vm.selected)
            XCTAssertEqual(vm.game.moves, [capture])
            duelGate.open()
            await turn.value
            XCTAssertEqual(vm.game.moves.map(\.uci), [uci, "e8f7"])
            XCTAssertFalse(vm.isInputLocked)
        }
    }

    func testTapCastlingMovesRook() async {
        let source = StubMoveSource(["e8d7"])
        let vm = GameViewModel(human: .white, opponent: source,
                               start: position("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
        await vm.tap(square("e1"))
        XCTAssertTrue(vm.targets.contains(square("g1")))
        await vm.tap(square("g1"))

        XCTAssertEqual(vm.game.position[square("g1")], Piece(kind: .king, side: .white))
        XCTAssertEqual(vm.game.position[square("f1")], Piece(kind: .rook, side: .white))
        XCTAssertNil(vm.game.position[square("e1")])
        XCTAssertNil(vm.game.position[square("h1")])
    }

    func testEnPassantRemovesCapturedPawn() async {
        let vm = GameViewModel(human: .white, opponent: StubMoveSource(["h8g8"]),
                               start: position("7k/8/8/3pP3/8/8/8/K7 w - d6 0 1"))
        await vm.tap(square("e5"))
        await vm.tap(square("d6"))

        XCTAssertEqual(vm.game.position[square("d6")], Piece(kind: .pawn, side: .white))
        XCTAssertNil(vm.game.position[square("d5")])
        XCTAssertNil(vm.game.position[square("e5")])
    }

    func testHumanPromotionRequiresChoice() async {
        let source = StubMoveSource(["h8h7"])
        let vm = GameViewModel(human: .white, opponent: source,
                               start: position("7k/P7/8/8/8/8/8/K7 w - - 0 1"))
        await vm.tap(square("a7"))
        await vm.tap(square("a8"))

        XCTAssertEqual(vm.pendingPromotion?.from, square("a7"))
        XCTAssertEqual(vm.pendingPromotion?.to, square("a8"))
        XCTAssertTrue(vm.game.moves.isEmpty)
        XCTAssertTrue(vm.isInputLocked)
        XCTAssertEqual(source.calls, 0)
        await vm.tap(square("a1"))
        await vm.choosePromotion(.king)
        XCTAssertNotNil(vm.pendingPromotion)
        XCTAssertTrue(vm.game.moves.isEmpty)

        await vm.choosePromotion(.queen)
        XCTAssertNil(vm.pendingPromotion)
        XCTAssertEqual(vm.game.moves.map(\.uci), ["a7a8q", "h8h7"])
        XCTAssertEqual(vm.game.position[square("a8")], Piece(kind: .queen, side: .white))
        XCTAssertFalse(vm.isInputLocked)
    }

    func testEngineNotAskedAfterMate() async {
        let source = StubMoveSource([])
        let vm = GameViewModel(human: .white, opponent: source,
                               start: position("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
        await vm.tap(square("d1"))
        await vm.tap(square("d8"))
        await vm.start()
        await vm.tap(square("g1"))

        XCTAssertEqual(vm.game.status, .checkmate(winner: .white))
        XCTAssertEqual(vm.game.moves.map(\.uci), ["d1d8"])
        XCTAssertEqual(source.calls, 0)
        XCTAssertNil(vm.selected)
    }

    func testIllegalTargetDeselects() async {
        let source = StubMoveSource([])
        let vm = GameViewModel(human: .white, opponent: source)
        await vm.tap(square("e2"))
        XCTAssertEqual(vm.selected, square("e2"))
        await vm.tap(square("e5"))

        XCTAssertNil(vm.selected)
        XCTAssertTrue(vm.targets.isEmpty)
        XCTAssertTrue(vm.game.moves.isEmpty)
        XCTAssertFalse(vm.isInputLocked)
        XCTAssertEqual(source.calls, 0)
    }

    func testBlackSideStartsWithOpponentMove() async {
        let source = StubMoveSource(["e2e4"])
        let vm = GameViewModel(human: .black, opponent: source)
        await vm.tap(square("e7"))
        XCTAssertNil(vm.selected)
        await vm.start()
        await vm.start()

        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4"])
        XCTAssertEqual(source.calls, 1)
        XCTAssertFalse(vm.isInputLocked)
        await vm.tap(square("e7"))
        XCTAssertEqual(vm.selected, square("e7"))
    }

    func testEnginePromotionIsAppliedWithoutHumanChoice() async {
        let vm = GameViewModel(human: .white, opponent: StubMoveSource(["a2a1n"]),
                               start: position("7k/8/8/8/8/8/p7/7K b - - 0 1"))
        await vm.start()

        XCTAssertEqual(vm.game.position[square("a1")], Piece(kind: .knight, side: .black))
        XCTAssertNil(vm.pendingPromotion)
        XCTAssertEqual(vm.game.moves.map(\.uci), ["a2a1n"])
    }

    func testInterruptedReplyCanBeRetriedWithoutRepeatingHumanMove() async {
        let source = StubMoveSource(["e7e5"])
        source.failure = CancellationError()
        let vm = GameViewModel(human: .white, opponent: source)
        await vm.tap(square("e2"))
        await vm.tap(square("e4"))

        XCTAssertTrue(vm.opponentFailed)
        XCTAssertFalse(vm.isInputLocked)
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4"])
        await vm.tap(square("d2"))
        XCTAssertNil(vm.selected)

        source.failure = nil
        await vm.start()
        XCTAssertFalse(vm.opponentFailed)
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e2e4", "e7e5"])
        XCTAssertEqual(source.calls, 2)
    }

    func testEngineNotAskedInDrawnPosition() async {
        let source = StubMoveSource([])
        for fen in ["7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", "7k/8/8/8/8/8/8/K7 b - - 0 1"] {
            let vm = GameViewModel(human: .white, opponent: source, start: position(fen))
            await vm.start()
            XCTAssertTrue(vm.game.moves.isEmpty)
            XCTAssertFalse(vm.opponentFailed)
        }
        XCTAssertEqual(source.calls, 0)
    }

    func testPreviewIsOptInReadOnlyAndDismissible() async {
        let engine = StubMoveSource([])
        let vm = GameViewModel(human: .white, opponent: engine)
        let before = vm.game.position.fen
        await vm.tap(square("g8"))
        XCTAssertNil(vm.opponentPreview)
        await vm.tap(square("g8"), previewOpponent: true)
        XCTAssertEqual(vm.opponentPreview?.targets, Set([square("f6"), square("h6")]))
        XCTAssertTrue(vm.opponentPreview?.captures.isEmpty == true)
        XCTAssertNil(vm.selected)
        XCTAssertTrue(vm.targets.isEmpty)
        await vm.tap(square("f6"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        await vm.tap(square("e7"), previewOpponent: true)
        await vm.tap(square("g8"), previewOpponent: true)
        XCTAssertEqual(vm.opponentPreview?.origin, square("g8"))
        await vm.tap(square("g8"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        await vm.tap(square("a8"), previewOpponent: true)
        XCTAssertTrue(vm.opponentPreview?.targets.isEmpty == true)
        vm.dismissOpponentPreview()
        XCTAssertNil(vm.opponentPreview)
        XCTAssertTrue(vm.game.moves.isEmpty)
        XCTAssertEqual(vm.game.position.fen, before)
        XCTAssertEqual(engine.calls, 0)
    }

    func testActualCaptureWinsOverInspectionAndSwitchesToOwnSelection() async {
        let p = Position(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1")!
        let vm = GameViewModel(human: .white, opponent: StubMoveSource(["e8e7"]), start: p)
        await vm.tap(square("d5"), previewOpponent: true)
        XCTAssertEqual(vm.opponentPreview?.captures, Set([square("e4")]))
        XCTAssertEqual(vm.opponentPreview?.targets, Set([square("e4"), square("d4")]))
        await vm.tap(square("e4"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        XCTAssertEqual(vm.selected, square("e4"))
        await vm.tap(square("d5"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        XCTAssertEqual(vm.game.moves.map(\.uci), ["e4d5", "e8e7"])
    }

    func testPreviewRespectsPinsAndBlockedPawns() {
        let p = Position(fen: "4k3/4r3/8/2p5/2P5/8/8/K3R3 w - - 0 1")!
        let pinned = OpponentPreview(game: Game(start: p), inspecting: square("e7"), enabled: true)!
        XCTAssertEqual(pinned.captures, Set([square("e1")]))
        XCTAssertTrue(pinned.targets.allSatisfy { $0.file == 4 })
        let blocked = OpponentPreview(game: Game(start: p), inspecting: square("c5"), enabled: true)!
        XCTAssertTrue(blocked.targets.isEmpty)
    }

    func testBlackCanInspectWhiteCastlingButNotThroughCheck() {
        for (row, valid) in [("8", true), ("5r2", false)] {
            let p = Position(fen: "4k3/8/8/8/\(row)/8/8/4K2R b K - 0 1")!
            let peek = OpponentPreview(game: Game(start: p), inspecting: square("e1"), enabled: true)!
            XCTAssertEqual(peek.targets.contains(square("g1")), valid)
        }
    }

    func testPromotionDestinationsAreUniqueAndCaptureCanStillPromote() async {
        let p = Position(fen: "1r5k/P7/8/8/8/8/8/4K3 b - - 0 1")!
        let peek = OpponentPreview(game: Game(start: p), inspecting: square("a7"), enabled: true)!
        XCTAssertEqual(peek.targets, Set([square("a8"), square("b8")]))
        XCTAssertEqual(peek.captures, Set([square("b8")]))
        let q = Position(fen: "1r5k/P7/8/8/8/8/8/4K3 w - - 0 1")!
        let vm = GameViewModel(human: .white, opponent: StubMoveSource([]), start: q)
        await vm.tap(square("a7"), previewOpponent: true)
        await vm.tap(square("b8"), previewOpponent: true)
        XCTAssertEqual(vm.pendingPromotion?.to, square("b8"))
        await vm.tap(square("h8"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        XCTAssertTrue(vm.game.moves.isEmpty)
    }

    func testOpponentPreviewPreservesRealEnPassantRights() async {
        let p = Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2")!
        let vm = GameViewModel(human: .white, opponent: StubMoveSource(["e8f7"]), start: p)
        await vm.tap(square("d5"), previewOpponent: true)
        XCTAssertEqual(vm.opponentPreview?.targets, Set([square("d4")]))
        await vm.tap(square("e5"), previewOpponent: true)
        XCTAssertTrue(vm.targets.contains(square("d6")))
        await vm.tap(square("d6"), previewOpponent: true)
        XCTAssertNil(vm.game.position[square("d5")])
        XCTAssertEqual(vm.game.moves.first?.uci, "e5d6")
    }

    func testNoHypotheticalPassInCheckOrAfterMate() {
        let p = Position(fen: "4k3/8/8/8/8/8/4r3/4K3 w - - 0 1")!
        let peek = OpponentPreview(game: Game(start: p), inspecting: square("e2"), enabled: true)!
        XCTAssertTrue(peek.mustResolveCheck)
        XCTAssertTrue(peek.targets.isEmpty)
        let q = Position(fen: "7k/6Q1/6K1/8/8/8/8/8 b - - 0 1")!
        XCTAssertNil(OpponentPreview(game: Game(start: q), inspecting: square("g7"), enabled: true))
    }

    private func square(_ name: String) -> Square { Square(name)! }
    private func position(_ fen: String) -> Position { Position(fen: fen)! }
}

@MainActor
final class StubMoveSource: MoveSource {
    private var replies: [Move]
    private(set) var calls = 0
    private(set) var positions: [Position] = []
    var beforeReply: (() async -> Void)?
    var failure: (any Error)?

    init(_ moves: [String]) { replies = moves.map { Move(uci: $0)! } }

    func move(for game: Game) async throws -> Move {
        calls += 1
        positions.append(game.position)
        await beforeReply?()
        if let failure { throw failure }
        guard !replies.isEmpty else { throw StubError.noReply }
        return replies.removeFirst()
    }

    private enum StubError: Error { case noReply }
}

@MainActor
private final class Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        let continuations = waiting
        waiting.removeAll()
        for continuation in continuations { continuation.resume() }
    }
}
