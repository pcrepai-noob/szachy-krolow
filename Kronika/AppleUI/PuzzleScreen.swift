import ChessCore
import ChronicleKit
import SwiftUI

/// A self-contained puzzle. It has its own PuzzleSession, never touches a match or its PGN.
struct PuzzleScreen: View {
    let chapter: Chapter
    @AppStorage("chronicle.reading.v1") private var stored = Data()
    @State private var session: PuzzleSession?
    @State private var selected: Square?
    @State private var message = ""
    @State private var promotion: [Move] = []
    @State private var showHint = false
    @State private var defence = 0
    /// Step-by-step solution, independent from the attempt.
    @State private var demo: (line: [String], step: Int)?

    private var problem: Problem { chapter.puzzle }
    private var position: Position {
        if let demo { return Self.position(problem, line: demo.line, steps: demo.step) }
        return session?.game.position ?? Position(fen: problem.fen) ?? .start
    }
    private var human: Side { session?.human ?? .white }
    private var targets: Set<Square> {
        guard demo == nil, let selected else { return [] }
        return Set(position.legalMoves().filter { $0.from == selected }.map(\.to))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: "\(chapter.place) · \(chapter.year) · \(L.text("mat w")) \(problem.mateIn)")
                    .font(.caption.bold()).tracking(1.4).foregroundStyle(Royal.brass)
                Text(verbatim: L.text(human == .white ? "Grają białe" : "Grają czarne") + " · "
                     + chapter.army(human).name)
                    .font(.system(.headline, design: .serif))
                PuzzleBoard(position: position, orientation: human, selected: demo == nil ? selected : nil,
                            targets: targets, last: lastMove, action: tap)
                    .allowsHitTesting(demo == nil && session?.solved != true)
                Text(verbatim: demo != nil ? L.text("Rozwiązanie krok po kroku. Twoja próba czeka bez zmian.")
                     : message.isEmpty ? L.text("Wybierz figurę, potem pole docelowe.") : L.text(message))
                    .font(.callout.weight(.medium)).foregroundStyle(Royal.brass)
                    .accessibilityAddTraits(.updatesFrequently)
                controls
                if showHint { Text(verbatim: problem.hint).font(.callout) }
                if session?.solved == true || demo != nil {
                    Text("Dlaczego to działa").font(.headline)
                    Text(verbatim: problem.why).font(.callout)
                }
            }
            .padding(18)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Royal.night.ignoresSafeArea())
        .foregroundStyle(Royal.parchment)
        .navigationTitle(problem.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { !promotion.isEmpty }, set: { if !$0 { promotion = [] } })) {
            PromotionView { kind in
                let move = promotion.first { $0.promotion == kind }
                promotion = []
                if let move { submit(move) }
            }
            .preferredColorScheme(.light).presentationDetents([.medium])
        }
        .onAppear { if session == nil { restart() } }
        #if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            guard let i = args.firstIndex(of: "-puzzleMoves"), i + 1 < args.count else {
                if args.contains("-openPuzzle") { try? await Task.sleep(for: .seconds(1)); SimulatorPreview.ready() }
                return
            }
            try? await Task.sleep(for: .seconds(1))
            for uci in args[i + 1].split(separator: ",") {
                if uci == "hint" { showHint = true; continue }
                if uci == "demo" { demo = (problem.lines[0], problem.lines[0].count); continue }
                if let move = Move(uci: String(uci)) { submit(move) }
                try? await Task.sleep(for: .seconds(1))
            }
            SimulatorPreview.ready()
        }
        #endif
    }

    @ViewBuilder private var controls: some View {
        if let demo {
            HStack {
                Button { self.demo = (demo.line, max(0, demo.step - 1)) } label: { Label("Wstecz", systemImage: "chevron.left") }
                    .disabled(demo.step == 0)
                Spacer()
                Text(verbatim: L.text("Ruch") + " \(demo.step)/\(demo.line.count)").font(.caption.monospacedDigit())
                Spacer()
                Button { self.demo = (demo.line, min(demo.line.count, demo.step + 1)) } label: { Label("Dalej", systemImage: "chevron.right") }
                    .disabled(demo.step == demo.line.count)
            }
            .frame(minHeight: 44)
            if problem.lines.count > 1 {
                Button("Inna obrona w rozwiązaniu") {
                    let next = ((problem.lines.firstIndex(of: demo.line) ?? 0) + 1) % problem.lines.count
                    self.demo = (problem.lines[next], 0)
                }
                .frame(minHeight: 44)
            }
            Button("Wróć do próby") { self.demo = nil }.buttonStyle(RoyalButton())
        } else {
            HStack(spacing: 10) {
                Button(showHint ? "Ukryj podpowiedź" : "Podpowiedź") { showHint.toggle() }
                Spacer()
                Button("Od nowa") { restart() }
                Spacer()
                Button("Pokaż rozwiązanie") { demo = (problem.lines[defence % problem.lines.count], 0) }
            }
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44)
            if session?.solved == true, problem.lines.count > 1 {
                Button("Rozwiąż przy innej obronie") {
                    defence = (defence + 1) % problem.lines.count
                    restart(keepDefence: true)
                }
                .buttonStyle(RoyalButton())
            }
        }
    }

    private var lastMove: Move? {
        if let demo {
            return demo.step > 0 ? Move(uci: demo.line[demo.step - 1]) : nil
        }
        return session?.game.moves.last
    }

    private func restart(keepDefence: Bool = false) {
        selected = nil
        promotion = []
        demo = nil
        if !keepDefence { defence = 0 }
        do {
            session = try PuzzleSession(problem)
            message = ""
        } catch {
            session = nil
            message = "Dane zadania są uszkodzone."
        }
    }

    private func tap(_ square: Square) {
        guard demo == nil, let session, !session.solved else { return }
        if let from = selected, targets.contains(square) {
            let options = position.legalMoves().filter { $0.from == from && $0.to == square }
            selected = nil
            if options.count > 1 { promotion = options; return }
            if let move = options.first { submit(move) }
            return
        }
        selected = position[square]?.side == human && selected != square ? square : nil
    }

    private func submit(_ move: Move) {
        guard var next = session else { return }
        let result = next.submit(move, line: defence)
        session = next
        switch result {
        case .illegal: message = "Ten ruch jest niedozwolony."
        case .tryAgain: message = "To nie prowadzi do mata. Pozycja wraca do stanu sprzed ruchu."
        case .replied(let reply): message = L.text("Odpowiedź przeciwnika") + " · " + reply.from.algebraic + " → " + reply.to.algebraic
        case .solved:
            message = "Mat. Zadanie rozwiązane."
            ReadingStore.update(&stored) { $0.solved.insert(chapter.id) }
        case .finished: message = "Zadanie jest już rozwiązane."
        case .invalidData: message = "Dane zadania są uszkodzone."
        }
    }

    static func position(_ problem: Problem, line: [String], steps: Int) -> Position {
        var game = Game(start: Position(fen: problem.fen) ?? .start)
        for uci in line.prefix(steps) {
            guard let move = Move(uci: uci) else { break }
            try? game.play(move)
        }
        return game.position
    }
}

private struct PuzzleBoard: View {
    let position: Position
    let orientation: Side
    let selected: Square?
    let targets: Set<Square>
    let last: Move?
    let action: (Square) -> Void

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / 8
            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            let file = orientation == .white ? col : 7 - col
                            let rank = orientation == .white ? 7 - row : row
                            if let square = Square(file: file, rank: rank) {
                                tile(square, cell: cell, row: row, col: col)
                            }
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(Rectangle().strokeBorder(Royal.brass.opacity(0.8)).allowsHitTesting(false))
    }

    private func tile(_ s: Square, cell: CGFloat, row: Int, col: Int) -> some View {
        let dark = (s.file + s.rank).isMultiple(of: 2)
        let piece = position[s]
        let target = targets.contains(s)
        let label = piece.map { L.text($0.side == .white ? "Białe" : "Czarne") + " " + PieceNames.label(for: $0) } ?? L.text("puste")
        return Button { action(s) } label: {
            ZStack {
                dark ? Color(red: 0.25, green: 0.36, blue: 0.36) : Color(red: 0.87, green: 0.82, blue: 0.71)
                if selected == s { Color.orange.opacity(0.64) }
                else if last?.from == s || last?.to == s { Color.yellow.opacity(0.32) }
                if let piece { TacticalGlyph(piece: piece).padding(cell * 0.06) }
                if target {
                    if piece != nil {
                        Circle().strokeBorder(Color.red.opacity(0.8), lineWidth: cell * 0.075)
                    } else {
                        Circle().fill(Royal.night.opacity(0.55)).frame(width: cell * 0.32, height: cell * 0.32)
                    }
                }
            }
            .frame(width: cell, height: cell)
            .overlay(alignment: .topLeading) { if col == 0 { Text(verbatim: String(s.rank + 1)).padding(1) } }
            .overlay(alignment: .bottomTrailing) { if row == 7 { Text(verbatim: String(s.algebraic.prefix(1))).padding(1) } }
            .font(.system(size: max(8, cell * 0.21), weight: .semibold))
            .foregroundStyle(dark ? Royal.parchment : Royal.night)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: s.algebraic + " · " + label + (target ? " · " + L.text("możliwy ruch") : "")))
        .accessibilityAddTraits(selected == s ? .isSelected : [])
    }
}
