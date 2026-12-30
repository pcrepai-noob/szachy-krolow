import ChessCore
import Observation

@MainActor @Observable
public final class GameViewModel {
    public private(set) var game: Game
    public private(set) var selected: Square?
    public private(set) var opponentPreview: OpponentPreview?
    public private(set) var targets: Set<Square> = []
    public private(set) var isInputLocked = false
    public private(set) var pendingPromotion: (from: Square, to: Square)?
    public private(set) var opponentFailed = false
    public let human: Side
    public var onMoveApplied: (@MainActor (Move, Position) async -> Void)?
    public var onCommit: (@MainActor (Game) throws -> Void)?
    public private(set) var saveFailed = false
    public let clock: MatchClock
    public private(set) var savingClock: ClockState?
    private var suspended = false
    private var animating = false
    private var closed = false
    private let opponent: any MoveSource

    public convenience init(human: Side, opponent: any MoveSource, start: Position = .start) {
        self.init(human: human, opponent: opponent, restoring: Game(start: start))
    }

    public init(human: Side, opponent: any MoveSource, restoring game: Game, clock: MatchClock = MatchClock()) {
        self.clock = clock
        self.human = human
        self.opponent = opponent
        self.game = clock.annotated(game)
    }

    // Each presentation owns one model. Closing invalidates even a non-cooperative search.
    public func close() {
        suspend()
        closed = true
        onCommit = nil
    }

    public func suspend() {
        suspended = true
        guard clock.active != nil else { return }
        clock.pause()
        checkpoint()
    }

    public func resume() {
        suspended = false
        startClock()
    }

    private func startClock() {
        guard !closed, !suspended, !animating, !opponentFailed, game.resultMarker == "*" else { return }
        clock.start(game.position.sideToMove)
    }

    public func checkTimeout() {
        clock.check()
        if clock.flagged != nil, game.resultMarker == "*" { checkpoint() }
    }

    private func checkpoint() {
        if clock.flagged != nil {
            game = clock.annotated(game)
            pendingPromotion = nil
            clearSelection()
            dismissOpponentPreview()
            isInputLocked = false
            opponentFailed = false
        }
        savingClock = clock.state
        do {
            try onCommit?(game)
            saveFailed = false
        } catch { saveFailed = true }
    }

    /// Also resumes an opponent turn after an interrupted search.
    public func start() async {
        startClock()
        guard !closed, !suspended, !isInputLocked, game.resultMarker == "*",
              game.position.sideToMove != human else { return }
        await playTurn()
    }

    public func tap(_ square: Square, previewOpponent: Bool = false) async {
        guard !closed, !suspended, !isInputLocked, game.resultMarker == "*",
              game.position.sideToMove == human else { return }

        checkTimeout()
        guard clock.flagged == nil else { return }
        let previous = opponentPreview
        dismissOpponentPreview()
        if let from = selected, targets.contains(square) {
            let candidates = game.position.legalMoves().filter { $0.from == from && $0.to == square }
            clearSelection()
            if candidates.contains(where: { $0.promotion != nil }) {
                pendingPromotion = (from, square)
                isInputLocked = true
            } else if let move = candidates.first {
                await playTurn(move)
            }
        } else if game.position[square]?.side == human, selected != square {
            selected = square
            targets = Set(game.position.legalMoves().filter { $0.from == square }.map(\.to))
        } else {
            clearSelection()
            opponentPreview = OpponentPreview(game: game, inspecting: square,
                                              enabled: previewOpponent, replacing: previous)
        }
    }

    public func dismissOpponentPreview() { opponentPreview = nil }

    public func choosePromotion(_ kind: PieceKind) async {
        checkTimeout()
        guard !closed, !suspended, let pending = pendingPromotion,
              let move = game.position.legalMoves().first(where: {
                  $0.from == pending.from && $0.to == pending.to && $0.promotion == kind
              }) else { return }
        pendingPromotion = nil
        await playTurn(move)
    }

    private func clearSelection() {
        selected = nil
        targets = []
    }

    private func playTurn(_ humanMove: Move? = nil) async {
        isInputLocked = true
        opponentFailed = false
        defer { isInputLocked = false }
        do {
            if let humanMove { try await apply(humanMove) }
            guard !closed, !suspended, game.resultMarker == "*", game.position.sideToMove != human else { return }
            try Task.checkCancellation()
            startClock()
            let ply = game.moves.count
            #if DEBUG
            let started = ContinuousClock.now
            #endif
            let reply = try await opponent.move(for: game)
            #if DEBUG
            print("START engine ply=\(ply) elapsed=\(started.duration(to: .now))")
            #endif
            try Task.checkCancellation()
            guard !closed, !suspended, game.resultMarker == "*", game.moves.count == ply else { return }
            try await apply(reply)
        } catch {
            // Keep the position intact; start() can retry only the outstanding reply.
            checkTimeout()
            opponentFailed = !closed && game.resultMarker == "*" && game.position.sideToMove != human
            if opponentFailed { clock.pause() }
        }
    }

    private func apply(_ move: Move) async throws {
        let before = game.position
        var next = game
        try next.play(move)
        do {
            try clock.commit(before.sideToMove) { proposed in
                savingClock = proposed
                try onCommit?(next)
            }
            saveFailed = false
        } catch {
            if clock.flagged == nil { saveFailed = true }
            throw error
        }
        game = next
        animating = true
        await onMoveApplied?(move, before)
        animating = false
        startClock()
    }
}
