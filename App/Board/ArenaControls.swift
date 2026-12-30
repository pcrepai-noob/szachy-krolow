import GameFlow
import SwiftUI

private struct ArenaFiguresPicker: View {
    @AppStorage("arenaFigures") private var figures = ArenaFigures.initial

    var body: some View {
        Picker("board.figures", selection: $figures) {
            Text("board.paired").tag(ArenaFigures.paired)
            Text("board.soft3D").tag(ArenaFigures.soft3D)
            Text("board.badges").tag(ArenaFigures.badges)
            Text("board.models").tag(ArenaFigures.models)
        }
    }
}

struct ArenaViewPicker: View {
    @Binding var startIn2D: Bool
    @AppStorage("arenaAngled") private var angled = false

    private enum Choice { case overhead, angled, flat }

    var body: some View {
        let selection = Binding<Choice>(
            get: { startIn2D ? .flat : angled ? .angled : .overhead },
            set: { choice in
                if choice != .flat { angled = choice == .angled }
                startIn2D = choice == .flat
            }
        )
        Picker("Widok początkowy", selection: selection) {
            Text("board.overhead").tag(Choice.overhead)
            Text("board.angled").tag(Choice.angled)
            Text("Plansza 2D").tag(Choice.flat)
        }
        .pickerStyle(.segmented)
        if !startIn2D {
            ArenaFiguresPicker()
                .pickerStyle(.menu)
                .tint(Royal.brass)
        }
    }
}

struct ArenaCameraMenu: View {
    @Binding var recenter: Int
    @AppStorage("arenaAngled") private var angled = false
    @AppStorage("arenaFigures") private var figures = ArenaFigures.initial
    @State private var sizing = false

    var body: some View {
        Menu {
            Button {
                angled = false
                recenter += 1
            } label: { Label("board.overhead", systemImage: "square.grid.3x3") }
            Button {
                angled = true
                recenter += 1
            } label: { Label("board.angled", systemImage: "cube") }
            Divider()
            Button {
                figures = .paired
                sizing = true
            } label: { Label("board.sizes", systemImage: "slider.horizontal.3") }
            ArenaFiguresPicker().pickerStyle(.inline)
        } label: {
            RoyalIcon(symbol: "scope")
        }
        .accessibilityLabel(Text("board.camera"))
        .sheet(isPresented: $sizing) {
            ArenaSizes()
        }
    }
}

private struct ArenaSizes: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("arenaModelScale") private var modelScale = ArenaPair.defaultModelScale
    @AppStorage("arenaSymbolWidth") private var symbolWidth = ArenaPair.defaultSymbolWidth
    @AppStorage("arenaModelTransparency") private var transparency = 0.0
    @AppStorage("arenaSymbolTransparency") private var symbolTransparency = 0.0

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Text("board.sizes").font(.headline)
                    Spacer()
                    Button("board.resetSizes") {
                        modelScale = ArenaPair.defaultModelScale
                        symbolWidth = ArenaPair.defaultSymbolWidth
                        transparency = 0
                        symbolTransparency = 0
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    Button { dismiss() } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("figure.close"))
                }
                Grid(horizontalSpacing: 16, verticalSpacing: 0) {
                    GridRow(alignment: .bottom) {
                        control("board.modelSize", $modelScale, in: ArenaPair.sizeRange)
                        control("board.symbolSize", $symbolWidth, in: ArenaPair.sizeRange)
                    }
                    GridRow(alignment: .bottom) {
                        control("board.transparency", $transparency, in: 0...1)
                        control("board.symbolTransparency", $symbolTransparency, in: 0...1)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(198)])
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled)
        .presentationBackground(Royal.night)
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
    }

    private func control(_ title: LocalizedStringKey, _ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(title).lineLimit(2).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(Royal.brass).fixedSize()
            }
            .font(.caption).accessibilityHidden(true)
            Slider(value: value, in: range, step: 0.01) { Text(title) }
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityValue(Text(value.wrappedValue, format: .percent.precision(.fractionLength(0))))
        }
    }
}

struct ArenaBadges: View {
    let badges: [BoardProjection.Badge]

    var body: some View {
        ZStack {
            ForEach(badges, id: \.square) { badge in
                let diameter = CGFloat(badge.diameter)
                TacticalGlyph(piece: badge.piece)
                    .padding(diameter * 0.05)
                    .frame(width: diameter, height: diameter)
                    .background(Royal.uniform(badge.piece.side), in: Circle())
                    .overlay(Circle().strokeBorder(Royal.brass, lineWidth: 0.8))
                    .position(x: CGFloat(badge.center.x), y: CGFloat(badge.center.y))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
