import Foundation

extension Position {
    public func san(_ move: Move) -> String {
        let legal = legalMoves()
        guard legal.contains(move) else { return "" }
        return san(move, legalMoves: legal)
    }

    public func move(san: String) -> Move? {
        let notation = normalizedSAN(san)
        guard !notation.isEmpty else { return nil }
        let legal = legalMoves()
        let matches = legal.filter { normalizedSAN(self.san($0, legalMoves: legal)) == notation }
        return matches.count == 1 ? matches[0] : nil
    }

    private func san(_ move: Move, legalMoves: [Move]) -> String {
        let piece = self[move.from]!
        var notation = ""
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            notation = move.to.file == 6 ? "O-O" : "O-O-O"
        } else {
            let capture = self[move.to] != nil || (piece.kind == .pawn && move.from.file != move.to.file)
            if piece.kind == .pawn {
                if capture { notation += String(move.from.algebraic.prefix(1)) }
            } else {
                notation += piece.kind.sanSymbol
                let alternatives = legalMoves.filter {
                    $0.from != move.from && $0.to == move.to && self[$0.from] == piece
                }
                if !alternatives.isEmpty {
                    if alternatives.allSatisfy({ $0.from.file != move.from.file }) {
                        notation += String(move.from.algebraic.prefix(1))
                    } else if alternatives.allSatisfy({ $0.from.rank != move.from.rank }) {
                        notation += String(move.from.algebraic.suffix(1))
                    } else {
                        notation += move.from.algebraic
                    }
                }
            }
            if capture { notation += "x" }
            notation += move.to.algebraic
            if let promotion = move.promotion { notation += "=" + promotion.sanSymbol }
        }
        let next = applyingUnchecked(move)
        if next.isInCheck { notation += next.legalMoves().isEmpty ? "#" : "+" }
        return notation
    }
}

private extension PieceKind {
    var sanSymbol: String {
        String(decoding: [fenSymbol - 32], as: UTF8.self)
    }
}

private func normalizedSAN(_ san: String) -> String {
    var notation = san.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "0", with: "O")
    while let last = notation.last, "+#!?".contains(last) { notation.removeLast() }
    return notation
}
