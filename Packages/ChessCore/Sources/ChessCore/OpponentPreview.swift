import Foundation

/// A read-only answer to "where could that piece go if it had the turn here?".
/// It carries squares, never playable moves. The real game and its repetition history stay untouched.
public struct OpponentPreview: Equatable, Sendable {
    public let origin: Square
    public let targets: Set<Square>
    public let captures: Set<Square>
    public let mustResolveCheck: Bool

    public init?(game: Game, inspecting square: Square, enabled: Bool, replacing old: Self? = nil) {
        guard enabled, old?.origin != square, let piece = game.position[square],
              piece.side != game.position.sideToMove, game.status == .ongoing else { return nil }
        origin = square
        mustResolveCheck = game.position.isInCheck
        // A hypothetical pass while checked would produce an impossible position.
        if mustResolveCheck {
            targets = []
            captures = []
            return
        }
        var copy = game.position
        copy.sideToMove = piece.side
        copy.enPassant = nil
        let squares = Set(copy.legalMoves().lazy.filter { $0.from == square }.map(\.to))
        targets = squares
        captures = squares.filter { copy[$0] != nil }
    }
}
