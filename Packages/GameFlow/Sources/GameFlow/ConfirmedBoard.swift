import ChessCore
import Observation

@MainActor
public protocol BoardPresentation: AnyObject {
    var game: Game { get }
    var human: Side { get }
    var selected: Square? { get }
    var targets: Set<Square> { get }
    var opponentPreview: OpponentPreview? { get }
    var isInputLocked: Bool { get }
    var onMoveApplied: (@MainActor (Move, Position) async -> Void)? { get set }
}

extension GameViewModel: BoardPresentation {}

/// A display-only mirror. The local table or Game Center validates and commits
/// every move first. This type has neither a network client nor a chess engine.
@MainActor @Observable
public final class ConfirmedBoard: BoardPresentation {
    public private(set) var game: Game
    public private(set) var human: Side
    public private(set) var selected: Square?
    public private(set) var targets = Set<Square>()
    public private(set) var opponentPreview: OpponentPreview?
    public private(set) var ready = false
    public private(set) var animating = false
    public private(set) var failed = false
    public private(set) var blocked = true
    public var isInputLocked: Bool { !ready || blocked || animating || failed }
    public var onMoveApplied: (@MainActor (Move, Position) async -> Void)?
    @ObservationIgnored private var confirmed: Game
    @ObservationIgnored private var driver: Task<Void, Never>?

    public init(game: Game, human: Side) {
        self.game = game
        self.confirmed = game
        self.human = human
    }

    public func enable() {
        ready = true
        drain()
    }

    public func receive(_ next: Game, human: Side, selected: Square?,
                        preview: OpponentPreview?, playable: Bool, handoff: Bool) {
        guard !failed else { return }
        guard next.moves.starts(with: confirmed.moves) else { fail(); return }
        confirmed = next
        blocked = !playable || handoff
        if !handoff { self.human = human }
        let clear = blocked || animating || game.moves.count != next.moves.count
        self.selected = clear ? nil : selected
        opponentPreview = clear ? nil : preview
        if let source = self.selected {
            targets = Set(next.position.legalMoves().filter { $0.from == source }.map(\.to))
        } else { targets.removeAll() }
        drain()
    }

    private func drain() {
        guard ready, !failed, !animating, game.moves.count < confirmed.moves.count else { return }
        animating = true
        driver = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.animating = false; self.driver = nil }
            while !Task.isCancelled, self.game.moves.count < self.confirmed.moves.count {
                let move = self.confirmed.moves[self.game.moves.count]
                let before = self.game.position
                do { try self.game.play(move) } catch { self.fail(); return }
                await self.onMoveApplied?(move, before)
            }
        }
    }

    public func fail() {
        failed = true
        stop()
    }

    public func stop() {
        ready = false
        driver?.cancel()
        onMoveApplied = nil
    }

    #if DEBUG || os(macOS)
    func waitForAnimation() async {
        await driver?.value
    }
    #endif
}
