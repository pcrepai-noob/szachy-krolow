import ChessCore
import SwiftUI

struct PromotionView: View {
    let onChoose: (PieceKind) -> Void
    @State private var choice = PieceKind.queen
    private let choices: [PieceKind] = [.queen, .rook, .bishop, .knight]

    var body: some View {
        VStack(spacing: 24) {
            Text("promotion.title")
                .font(.system(.title2, design: .serif, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Picker("promotion.title", selection: $choice) {
                ForEach(choices, id: \.self) { kind in
                    Text(LocalizedStringKey(kind.nameKey)).tag(kind)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxHeight: 140)
            Button("promotion.confirm") { onChoose(choice) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GameStyle.parchment)
    }
}

extension PieceKind {
    var nameKey: String {
        switch self {
        case .pawn: "piece.pawn"
        case .knight: "piece.knight"
        case .bishop: "piece.bishop"
        case .rook: "piece.rook"
        case .queen: "piece.queen"
        case .king: "piece.king"
        }
    }
}
