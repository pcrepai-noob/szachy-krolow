import ChessCore

/// Row 0 is the top edge of the screen. The player's back rank is always at the bottom.
public enum BoardLayout {
    public static func square(column: Int, row: Int, human: Side) -> Square? {
        guard (0..<8).contains(column), (0..<8).contains(row) else { return nil }
        return Square(file: human == .white ? column : 7-column, rank: human == .white ? 7-row : row)
    }

    public static func isCapture(from: Square, to: Square, position: Position) -> Bool {
        // Called only for legal targets, including en passant.
        position[to] != nil || (position[from]?.kind == .pawn && from.file != to.file)
    }
}
