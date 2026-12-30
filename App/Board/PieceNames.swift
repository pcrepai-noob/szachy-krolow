import ChessCore
import Foundation

enum PieceNames {
    /// Chess role only (Król, Królowa, Goniec, Skoczek, Wieża, Pion) — not the historical figure.
    static func label(for piece: Piece) -> String {
        L.text(piece.kind.nameKey)
    }

    static func duelLabel(for piece: Piece, chapterID: String? = nil) -> String {
        guard let info = FigureInfo.lookup(piece: piece, chapterID: chapterID), info.historical else { return label(for: piece) }
        return info.name
    }
}
