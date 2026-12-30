import SwiftUI

struct FigureDetailView: View {
    let figure: FigureInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    FigurePortrait(figure: figure, width: 180, height: 240)
                        .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(figure.name)
                            .font(.system(.largeTitle, design: .serif, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(figure.title)
                            .font(.headline)
                        if !figure.years.isEmpty {
                            Text(figure.years)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if figure.historical {
                            Label("figure.historical", systemImage: "checkmark.seal")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.white.opacity(0.1), in: Capsule())
                        }
                    }

                    Text(figure.bio)
                        .font(.body)

                    VStack(alignment: .leading, spacing: 10) {
                        Text(figure.isQueen ? LocalizedStringKey("queen.play") : LocalizedStringKey("figure.atBattle"))
                            .font(.system(.title2, design: .serif, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text(figure.battle)
                            .font(.body)
                    }
                }
                .padding(24)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemBackground))
            .foregroundStyle(.primary)
            .navigationTitle("figures.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("figure.close") { dismiss() }
                }
            }
        }
        .tint(.white)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct FigurePortrait: View {
    let figure: FigureInfo
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Group {
            if let url = figure.portraitURL, let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.rectangle")
                    .resizable()
                    .scaledToFit()
                    .padding(12)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: height)
        .background(.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
