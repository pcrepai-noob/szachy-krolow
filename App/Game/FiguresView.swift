import ChessCore
import ChronicleKit
import SwiftUI

struct FiguresView: View {
    let chapter: Chapter?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFigure: FigureInfo?
    @ScaledMetric(relativeTo: .body) private var portraitWidth: CGFloat = 48
    private let roles: [PieceKind] = [.king, .queen, .bishop, .knight, .rook, .pawn]

    var body: some View {
        NavigationStack {
            List {
                armySection(side: .white, title: "figures.poland")
                armySection(side: .black, title: "figures.teutonicOrder")
            }
            .overlay {
                if !hasFigures {
                    ContentUnavailableView("figures.title", systemImage: "person.3",
                                           description: Text("figures.unavailable"))
                }
            }
            .navigationTitle("figures.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("figure.close") { dismiss() }
                }
            }
            .sheet(item: $selectedFigure) { figure in
                FigureDetailView(figure: figure)
            }
        }
        .tint(.white)
        .preferredColorScheme(.dark)
    }

    private func armySection(side: Side, title: LocalizedStringKey) -> some View {
        Section {
            ForEach(roles, id: \.self) { role in
                let piece = Piece(kind: role, side: side)
                if let figure = FigureInfo.lookup(piece: piece, chapterID: chapter?.id) {
                    Button {
                        selectedFigure = figure
                    } label: {
                        HStack(spacing: 16) {
                            FigurePortrait(figure: figure, width: portraitWidth, height: portraitWidth * 4 / 3)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(figure.name)
                                    .font(.system(.body, design: .serif, weight: .semibold))
                                Text(PieceNames.label(for: piece))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(Text("figure.openHint"))
                }
            }
        } header: {
            if let chapter { Text(verbatim: chapter.army(side).name) } else { Text(title) }
        }
    }

    private var hasFigures: Bool {
        [Side.white, .black].contains { side in
            roles.contains { FigureInfo.lookup(piece: Piece(kind: $0, side: side), chapterID: chapter?.id) != nil }
        }
    }
}
