import ChessCore
import Foundation

/// MotionPlayback supplies the clock. Only the current committed ply can consume cues.
public struct SoundQueue {
    private let grunwald: Bool
    private let player: Side?
    private var ply: Int
    private var piece: Piece?
    private var capture = false
    private var tookQueen = false
    private var promotion = false
    private var emitted = Set<MotionEvent>()
    private var lastCrowd = -Double.infinity
    private var stopped = false

    /// A shared phone has no single player's perspective.
    public init(grunwald: Bool = true, player: Side? = nil, played: Int = 0) {
        self.grunwald = grunwald
        self.player = player
        ply = played
    }

    public var opening: [SoundCue] {
        ply == 0 ? [.ambienceWind, .hornStart] : [.ambienceWind]
    }

    public func selection(_ square: Square?, in position: Position) -> [SoundCue] {
        guard !stopped, grunwald, let square, position[square]?.side == position.sideToMove else { return [] }
        return [.select]
    }

    public mutating func begin(_ move: Move, before: Position, ply: Int) {
        guard !stopped, ply > self.ply else { return }
        self.ply = ply
        piece = before[move.from]
        capture = BoardLayout.isCapture(from: move.from, to: move.to, position: before)
        tookQueen = before[move.to]?.kind == .queen
        promotion = move.promotion != nil
        emitted.removeAll(keepingCapacity: true)
    }

    public var impacts: [SoundCue] {
        var preview = self
        return preview.motion(.landing, ply: ply) + preview.motion(.contact, ply: ply)
    }

    public mutating func motion(_ event: MotionEvent, ply: Int) -> [SoundCue] {
        guard self.ply == ply, let piece else { return [] }
        let first = emitted.isEmpty
        guard emitted.insert(event).inserted || event == .step else { return [] }
        switch event {
        case .step, .takeoff:
            guard grunwald else { return [.footstepsArmor] }
            let heavy = piece.kind == .rook
            let foot: SoundCue = piece.kind == .knight ? .hoof : heavy ? .plate : .step
            // Accent only the first weight shift, never every footfall.
            if first, ply.isMultiple(of: 5) { return [foot, heavy || piece.kind == .knight ? .mail : .cloth] }
            return [foot]
        case .landing:
            return piece.kind == .knight && grunwald ? [.landing] : []
        case .contact:
            guard capture else { return [] }
            guard grunwald else { return [.steelClash] }
            return [piece.kind == .rook ? .pavise : .contact]
        case .fade:
            return capture ? [grunwald ? .embers : .bodyFall] : []
        }
    }

    /// A flat board changes squares in one frame. Do not replay an entire walk at once.
    public mutating func instant(ply: Int) -> [SoundCue] {
        guard self.ply == ply, let piece, emitted.isEmpty else { return [] }
        var cues = [SoundCue]()
        if grunwald, piece.kind == .knight { cues += motion(.landing, ply: ply) }
        if capture { cues += motion(.contact, ply: ply) }
        if cues.isEmpty { cues += motion(.step, ply: ply).prefix(1) }
        return cues
    }

    public mutating func finish(ply: Int, status: GameStatus, inCheck: Bool, at time: TimeInterval) -> [SoundCue] {
        guard self.ply == ply, let piece else { return [] }
        cancel()
        var cues: [SoundCue] = grunwald && promotion ? [.promote] : []
        let crowd: SoundCue
        switch status {
        case .checkmate(let winner):
            guard player == nil || player == winner else { return cues }
            cues.append(.hornVictory)
            crowd = .cheerCrowd
        case .draw:
            return cues
        case .ongoing:
            if inCheck { cues.append(grunwald ? .check : .drumCheck) }
            guard promotion || tookQueen, player == nil || player == piece.side else { return cues }
            crowd = promotion ? .cheerCrowd : .crowdIdle
        }
        if time - lastCrowd >= 20 {
            lastCrowd = time
            cues.append(crowd)
        }
        return cues
    }

    public mutating func cancel() { piece = nil }

    public mutating func stop() {
        stopped = true
        cancel()
    }
}
