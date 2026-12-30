import ChessCore
import Foundation
import Observation

public struct TimeControl: Codable, Equatable, Sendable {
    public let seconds, increment, moveLimit: Int
    public static let unlimited = TimeControl()

    public init(seconds: Int = 0, increment: Int = 0, moveLimit: Int = 0) {
        self.seconds = max(0, min(seconds, 180 * 60))
        self.increment = seconds > 0 ? max(0, min(increment, 120)) : 0
        self.moveLimit = max(0, min(moveLimit, 600))
    }

    public var valid: Bool { self == Self(seconds: seconds, increment: increment, moveLimit: moveLimit) }

    public var pgn: String {
        if seconds == 0 { return moveLimit == 0 ? "-" : "1/\(moveLimit)" }
        return increment == 0 ? "\(seconds)" : "\(seconds)+\(increment)"
    }
}

public struct ClockState: Codable, Equatable, Sendable {
    public let control: TimeControl
    fileprivate var white, black, move: Double

    public init(_ control: TimeControl) {
        self.control = control
        white = Double(control.seconds)
        black = white
        move = Double(control.moveLimit)
    }

    var valid: Bool {
        control.valid && (0...Double(control.moveLimit)).contains(move)
            && [white, black].allSatisfy { $0.isFinite && $0 >= 0 && $0 < 1_000_000 }
    }

    fileprivate subscript(side: Side) -> Double {
        get { side == .white ? white : black }
        set { if side == .white { white = newValue } else { black = newValue } }
    }
}

/// A monotonic reading is only meaningful in this process. Persist remaining seconds only.
@MainActor @Observable
public final class MatchClock {
    public private(set) var state: ClockState
    public private(set) var active: Side?
    public private(set) var flagged: Side?
    private var started = 0.0
    private let now: () -> Double
    public var control: TimeControl { state.control }
    public var enabled: Bool { control != .unlimited }

    public init(state: ClockState? = nil, now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.state = state ?? ClockState(.unlimited)
        self.now = now
    }

    public func start(_ side: Side) {
        guard enabled, flagged == nil, active == nil else { return }
        started = now()
        active = side
    }

    private func elapsed(_ side: Side) -> Double {
        active == side ? max(0, now() - started) : 0
    }

    public func bank(_ side: Side) -> Double {
        max(0, state[side] - elapsed(side))
    }

    public func remaining(_ side: Side) -> Double {
        let turn = active != nil && active != side ? Double(control.moveLimit) : state.move - elapsed(side)
        if control.seconds == 0 { return max(0, turn) }
        return control.moveLimit == 0 ? bank(side) : max(0, min(turn, bank(side)))
    }

    public var deadline: Double? {
        guard let active else { return nil }
        let base = control.seconds == 0 ? state.move : state[active]
        return started + (control.moveLimit == 0 ? base : min(base, state.move))
    }

    public func pause() {
        guard let side = active else { return }
        let spent = elapsed(side)
        active = nil
        if control.seconds > 0 { state[side] = max(0, state[side] - spent) }
        if control.moveLimit > 0 { state.move = max(0, state.move - spent) }
        if remaining(side) <= 0 { flagged = side }
    }

    public func waitForFlag() async -> Bool {
        guard let end = deadline else { return false }
        while !Task.isCancelled, deadline == end {
            let delay = end - now()
            if delay <= 0 { return true }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return false }
        }
        return false
    }

    public func check() {
        if let deadline, now() >= deadline { pause() }
    }

    /// The clock is stopped during persistence, animation and handoff. A failed
    /// save neither resets the move limit nor grants another increment.
    public func commit(_ side: Side, save: (ClockState?) throws -> Void) throws {
        if !enabled { try save(nil); return }
        guard active == side else { throw ClockError.notRunning }
        pause()
        guard flagged == nil else { throw ClockError.expired }
        var next = state
        next[side] += Double(control.increment)
        next.move = Double(control.moveLimit)
        do {
            try save(next)
            state = next
        } catch {
            start(side)
            throw error
        }
    }

    public func annotated(_ game: Game) -> Game {
        guard enabled else { return game }
        var copy = game
        copy.tags["TimeControl"] = control.pgn
        if control.seconds > 0, control.moveLimit > 0 { copy.tags["MoveLimit"] = "\(control.moveLimit)" }
        if let flagged, game.resultMarker == "*" {
            let winner = flagged.opposite
            let pieces = (0..<64).compactMap { game.position[Square(file: $0 % 8, rank: $0 / 8)!] }
                .filter { $0.kind != .king }
            let material = pieces.filter { $0.side == winner }
            let draw = material.isEmpty
                || (material.count == 1 && [.bishop, .knight].contains(material[0].kind))
                || (pieces.count == 2 && material.count == 2 && material.allSatisfy { $0.kind == .knight })
            copy.tags["Result"] = draw ? "1/2-1/2" : winner == .white ? "1-0" : "0-1"
            copy.tags["Termination"] = "time forfeit"
        }
        return copy
    }

    private enum ClockError: Error { case notRunning, expired }
}
