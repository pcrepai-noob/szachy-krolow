import ChessCore
import GameFlow
import SwiftUI

/// The same position, selection and promotion flow as the 3D board. No second game.
struct TacticalBoard: View {
    let vm: GameViewModel
    let onTap: (Square?) -> Void

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / 8
            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            if let square = BoardLayout.square(column: col, row: row, human: vm.human) {
                                tile(square, row: row, col: col, size: cell)
                            }
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(Rectangle().strokeBorder(Royal.brass.opacity(0.9), lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("board.title"))
    }

    private func tile(_ square: Square, row: Int, col: Int, size: CGFloat) -> some View {
        let position = vm.game.position
        let piece = position[square]
        let last = vm.game.moves.last
        let selected = vm.selected == square
        let target = vm.targets.contains(square)
        let dark = (square.rank + square.file).isMultiple(of: 2)
        let capture = vm.selected.map { BoardLayout.isCapture(from: $0, to: square, position: position) } ?? false
        return Button {
            onTap(square)
        } label: {
            ZStack {
                (dark ? Color(red: 0.252, green: 0.356, blue: 0.36) : Color(red: 0.87, green: 0.819, blue: 0.715))
                if selected { Color.orange.opacity(0.61) }
                else if square == last?.to || square == last?.from { Color.yellow.opacity(0.30) }
                if let piece {
                    TacticalGlyph(piece: piece)
                        .padding(size * 0.06)
                }
                if target {
                    if capture {
                        Circle().strokeBorder(Color(red: 0.86, green: 0.24, blue: 0.14), lineWidth: size * 0.072)
                    } else {
                        Circle().fill(Royal.night.opacity(0.67)).frame(width: size*0.31, height: size*0.31)
                            .overlay(Circle().strokeBorder(Royal.brass, lineWidth: 1.5))
                    }
                }
                if let preview = vm.opponentPreview {
                    OpponentOverlay(preview: preview, square: square, cell: size).allowsHitTesting(false)
                }
                if selected { Rectangle().strokeBorder(Royal.brass, lineWidth: 2) }
            }
            .frame(width: size, height: size)
            .overlay(alignment: .topLeading) {
                if col == 0 { Text(verbatim: String(square.rank + 1)).padding(1) }
            }
            .overlay(alignment: .bottomTrailing) {
                if row == 7 { Text(verbatim: String(square.algebraic.prefix(1))).padding(1) }
            }
            .font(.system(size: max(8, size * 0.21), weight: .semibold))
            .foregroundStyle(dark ? Royal.parchment : Royal.night)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(vm.isInputLocked || vm.game.status != .ongoing)
        .accessibilityLabel(label(square, piece: piece))
        .accessibilityHint(target ? Text("board.legalTarget") : Text("board.selectHint"))
        .accessibilityValue(Text(verbatim: vm.opponentPreview?.markerName(on: square) ?? ""))
        .accessibilityAddTraits(selected || vm.opponentPreview?.origin == square ? .isSelected : [])
    }

    private func label(_ square: Square, piece: Piece?) -> Text {
        guard let piece else { return Text("board.empty \(square.algebraic)") }
        let side = L.text(piece.side == .white ? "side.white" : "side.black")
        return Text("board.piece \(square.algebraic) \(PieceNames.label(for: piece)) \(side)")
    }
}

/// A small set of custom vector silhouettes. The outlines keep each side legible on either tile.
struct TacticalGlyph: View {
    let piece: Piece

    var body: some View {
        Canvas { context, size in
            let ink = Color(red: 0.066, green: 0.093, blue: 0.116)
            let fill = piece.side == .white ? Royal.parchment : ink
            let stroke = piece.side == .white ? ink : Royal.parchment
            context.scaleBy(x: size.width/48, y: size.height/48)
            func paint(_ path: Path) {
                context.fill(path, with: .color(fill))
                context.stroke(path, with: .color(stroke), style: StrokeStyle(lineWidth: 1.45, lineJoin: .round))
            }
            func polygon(_ points: [(CGFloat,CGFloat)]) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                paint(path)
            }
            func line(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, width: CGFloat = 1.65) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: u, y: v))
                context.stroke(path, with: .color(stroke), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            func ball(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                paint(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2)))
            }
            switch piece.kind {
            case .pawn:
                polygon([(13,38),(19,29),(19,24),(29,24),(29,29),(35,38)])
                ball(24,18,8)
                line(18,27,30,27)
            case .rook:
                polygon([(11,9),(17,9),(17,14),(21,14),(21,9),(27,9),(27,14),(31,14),(31,9),
                         (37,9),(37,19),(33,23),(33,32),(36,38),(12,38),(15,32),(15,23),(11,19)])
                line(12,19,36,19)
                line(15,23,33,23)
                line(15,32,33,32)
            case .knight:
                var horse = Path()
                horse.move(to: CGPoint(x: 12, y: 38))
                horse.addQuadCurve(to: CGPoint(x: 24,y: 22), control: CGPoint(x: 23,y: 32))
                horse.addLines([CGPoint(x: 24,y: 22),CGPoint(x: 12,y: 28),CGPoint(x: 7,y: 23),
                                CGPoint(x: 16,y: 12),CGPoint(x: 15,y: 5),CGPoint(x: 22,y: 10)])
                horse.addCurve(to: CGPoint(x: 37,y: 38), control1: CGPoint(x: 36,y: 8), control2: CGPoint(x: 37,y: 24))
                horse.closeSubpath()
                paint(horse)
                line(18,16,19,16,width: 2.4)
                line(11,23,12,22)
                line(28,15,32,22)
            case .bishop:
                polygon([(11,38),(18,31),(16,27),(12,21),(14,15),(24,5),(34,15),(36,21),
                         (32,27),(30,31),(37,38)])
                line(30,12,23,21,width: 2.5)
                line(17,28,31,28)
                line(17,32,31,32)
                ball(24,6,3)
            case .queen:
                polygon([(14,37),(15,30),(6,13),(17,22),(15,9),(22,18),(24,6),(26,18),
                         (33,9),(31,22),(42,13),(33,30),(34,37)])
                for x in [6,15,24,33,42] { ball(CGFloat(x), CGFloat(6 + abs(x-24)/3), 2.6) }
                line(15,29,33,29)
                line(15,33,33,33)
            case .king:
                polygon([(22,17),(22,11),(17,11),(17,7),(22,7),(22,3),(26,3),(26,7),
                         (31,7),(31,11),(26,11),(26,17)])
                var crown = Path()
                crown.move(to: CGPoint(x: 24,y: 20))
                crown.addCurve(to: CGPoint(x: 14,y: 31), control1: CGPoint(x: 13,y: 6), control2: CGPoint(x: 1,y: 20))
                crown.addLines([CGPoint(x: 14,y: 31),CGPoint(x: 13,y: 38),CGPoint(x: 35,y: 38),CGPoint(x: 34,y: 31)])
                crown.addCurve(to: CGPoint(x: 24,y: 20), control1: CGPoint(x: 47,y: 20), control2: CGPoint(x: 35,y: 6))
                crown.closeSubpath()
                paint(crown)
                line(24,20,24,31)
                line(14,31,34,31)
            }
            let inset: CGFloat = piece.kind == .pawn ? 3 : 0
            polygon([(9+inset,37),(39-inset,37),(41-inset,43),(7+inset,43)])
        }
        .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
    }
}
