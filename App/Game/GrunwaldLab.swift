#if DEBUG
import ChessCore
import ChronicleKit
import GameFlow
import SwiftUI
import simd

struct GrunwaldChooser: View {
    let open: () -> Void
    @AppStorage("grunwald.motionVariant") private var variant = 0

    var body: some View {
        VStack(spacing: 10) {
            Picker(selection: $variant) {
                Text(verbatim: "Automatycznie").tag(0)
                ForEach(1...3, id: \.self) { i in Text(verbatim: "T\(i) / S\(i)").tag(i) }
            } label: { Text(verbatim: "Wariant ruchu") }
            .pickerStyle(.menu)
            Button(action: open) {
                Label("Próba Grunwaldu", systemImage: "figure.fencing")
            }.buttonStyle(.bordered)
        }
    }
}

private extension GrunwaldTrial {
    var title: String {
        switch self {
        case .jump: "Skok"
        case .shieldBearer: "Tarczownik"
        case .twoCaptures: "Dwa bicia"
        case .mate: "Mat"
        }
    }
}

struct GrunwaldLab: View {
    let chapter: Chapter
    private let look = GrunwaldLook.oversized
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var activity
    @State private var index = 0
    @State private var side = Side.white
    @State private var phase = Phase.browse
    @State private var sample: Sample
    @State private var ready = false
    @State private var failed = false
    @State private var kind: PieceKind?
    @State private var attempts: [RecognitionAttempt] = []
    @State private var result = ""
    @State private var summary = false

    init(chapter: Chapter, trial: GrunwaldTrial?) {
        self.chapter = chapter
        _sample = State(initialValue: Sample(side: .white, trial: trial))
    }

    private enum Phase { case browse, cue, exposure, answer }

    @MainActor private struct Sample {
        let id = UUID()
        let start = ContinuousClock.now
        let board: ConfirmedBoard
        let camera = CinematicDirector()
        let sound = SoundBoard()
        let target: Square?
        let trial: GrunwaldTrial?

        init(side: Side, index: Int = 0, quiz: Bool = false, trial: GrunwaldTrial? = nil) {
            self.trial = trial
            let position = quiz ? TrialPositions.unseen() : TrialPositions.fixed[index]
            board = trial?.makeBoard(human: side) ?? ConfirmedBoard(game: Game(start: position), human: side)
            target = quiz ? (0..<64).compactMap { Square(file: $0 % 8, rank: $0 / 8) }
                .filter { position[$0] != nil }.randomElement() : nil
        }

        func stop() {
            sound.stopGame()
            board.stop()
            camera.detach()
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Zamknij") { dismiss() }
                Spacer()
                Text("Grunwald · Arena").bold()
                Spacer()
                Button("Wyniki (\(attempts.count))") { summary = true }
                    .disabled(phase != .browse || sample.trial != nil)
            }.font(.subheadline).padding(.horizontal)
            if phase == .browse {
                VStack(spacing: 6) {
                    if let trial = sample.trial {
                        Text(verbatim: result.isEmpty ? trial.title : result)
                            .font(.subheadline.monospacedDigit()).frame(minHeight: 32)
                    } else {
                        Picker("Pozycja", selection: $index) {
                            Text("Start").tag(0)
                            Text("Środek I").tag(1)
                            Text("Środek II").tag(2)
                        }
                    }
                    Picker("Kamera", selection: $side) {
                        Text("Białe na dole").tag(Side.white)
                        Text("Czarne na dole").tag(Side.black)
                    }
                }.pickerStyle(.segmented).padding(.horizontal)
                .disabled(!ready && !failed)
                .onChange(of: index) { reset() }
                .onChange(of: side) { load(.browse, trial: sample.trial) }
            }
            GeometryReader { area in
                stage(sample)
                    .frame(width: min(area.size.width, area.size.height / 1.04))
                    .frame(maxWidth: .infinity)
            }
            if phase == .browse {
                trialControls
            } else {
                Button("Pokaż na sekundę") { phase = .exposure }.buttonStyle(.borderedProminent)
                    .opacity(phase == .cue && ready ? 1 : 0)
                    .disabled(phase != .cue || !ready)
                Button("Wróć do planszy") { reset() }.disabled(phase == .exposure)
            }
        }
        .padding(.vertical, 8)
        .background(Royal.night.ignoresSafeArea())
        .tint(Royal.brass)
        .preferredColorScheme(.dark)
        .onChange(of: activity) { previous, _ in
            if previous == .active, phase != .browse || sample.trial != nil { reset() }
        }
        .onDisappear { sample.stop() }
        .sheet(isPresented: $summary) { scores }
        .task(id: phase) {
            guard phase == .exposure else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            if phase == .exposure { phase = .answer }
        }
    }

    private var trialControls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(GrunwaldTrial.allCases, id: \.self) { trial in
                    Button(trial.title) { load(.browse, trial: trial) }
                        .tint(sample.trial == trial ? Royal.brass : Royal.panel)
                        .foregroundStyle(sample.trial == trial ? Royal.night : Royal.parchment)
                        .accessibilityAddTraits(sample.trial == trial ? .isSelected : [])
                }
            }
            HStack {
                if sample.trial == nil {
                    Button("Próba 1 s") { load(.cue) }.disabled(!ready)
                } else {
                    Button("Wróć do planszy") { reset() }.buttonStyle(.bordered)
                }
                Button("Powtórz") { load(.browse, trial: sample.trial) }
                    .disabled(sample.trial == nil)
            }
        }
        .buttonStyle(.borderedProminent)
        .font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 8)
        .disabled(!ready && !failed)
    }

    private func stage(_ item: Sample) -> some View {
        ZStack {
            BoardView(vm: item.board, cinematic: item.camera, sound: item.sound, tactical: .constant(false), recenter: 0,
                      chapter: chapter, onFailure: {
                if item.id == sample.id { failed = true }
            }, onTap: { _ in }, onReady: {
                guard item.id == sample.id else { return }
                if item.trial != nil { item.sound.startGame(item.board.game, chapterID: chapter.id, player: nil) }
                item.board.enable()
                ready = true
                print("START lab \(look.rawValue) ready=\(item.start.duration(to: .now))")
            }, trialLook: look, animateTrial: item.trial != nil)
            .modifier(BoardAudio(sound: item.sound))
            .id(item.id)
            .accessibilityHidden(true)
            .allowsHitTesting(item.camera.isVictoryTour)
            .overlay(alignment: .topTrailing) { SkipMotionButton(cinematic: item.camera) }
            if !ready || phase == .answer || phase == .cue {
                Royal.night
                if failed { Text("Nie udało się wczytać sceny 3D.") }
                else if !ready { ProgressView("Przygotowuję planszę…") }
                else if phase == .cue, let square = item.target {
                    cue(square)
                } else if phase == .answer { answers }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: ready && activity == .active ? item.id : nil) {
            guard ready, activity == .active, let trial = item.trial, item.id == sample.id else { return }
            await play(trial, on: item)
        }
    }

    private func load(_ next: Phase, trial: GrunwaldTrial? = nil) {
        sample.stop()
        ready = false
        failed = false
        kind = nil
        result = ""
        phase = next
        sample = Sample(side: side, index: index, quiz: next == .cue, trial: trial)
    }

    private func reset() { load(.browse) }

    private func cue(_ square: Square) -> some View {
        let camera = OrbitCamera.initial(human: side, look: look)
        let rotation = simd_quatf(angle: camera.yaw, axis: [0,1,0]) * simd_quatf(angle: -camera.pitch, axis: [1,0,0])
        let lens = look.lens(orbit: camera.distance, pitch: camera.pitch, yaw: camera.yaw,
                             position: sample.board.game.position)
        let origin = camera.target + rotation.act([0,0,lens.distance]) + [lens.offsetX, 0, 0]
        return Canvas { context, size in
            let projection = BoardProjection(origin: origin, rotation: rotation, width: Float(size.width),
                                             height: Float(size.height), horizontalFOV: lens.fov)
            func point(_ file: Int, _ rank: Int) -> CGPoint {
                let p = projection.project([Float(file) - 4, 0, 4 - Float(rank)])!
                return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            for rank in 0..<8 {
                for file in 0..<8 {
                    var path = Path()
                    path.addLines([point(file, rank), point(file + 1, rank), point(file + 1, rank + 1),
                                   point(file, rank + 1)])
                    path.closeSubpath()
                    if file == square.file && rank == square.rank { context.fill(path, with: .color(.white)) }
                    context.stroke(path, with: .color(.gray), lineWidth: 0.8)
                }
            }
        }
    }

    private var answers: some View {
        VStack(spacing: 20) {
            Text("Jaka figura stała na wskazanym polu?")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                ForEach(PieceKind.allCases, id: \.self) { role in
                    Button(roleName(role)) { kind = role }
                        .tint(kind == role ? .green : Royal.brass)
                }
            }
            HStack {
                Button("Białe") { submit(.white) }
                Button("Czarne") { submit(.black) }
            }.disabled(kind == nil)
        }.padding().buttonStyle(.bordered)
    }

    private func submit(_ color: Side) {
        guard let kind, let square = sample.target, let target = sample.board.game.position[square] else { return }
        attempts.append(RecognitionAttempt(look: look, target: target, rank: square.rank + 1,
                                           answer: Piece(kind: kind, side: color)))
        reset()
    }

    private func roleName(_ kind: PieceKind) -> String {
        PieceNames.label(for: Piece(kind: kind, side: .white))
    }

    private var scores: some View {
        NavigationStack {
            List {
                Text("Wyniki tej sesji znikną po zamknięciu próby. Cel to 95% poprawnych par. Wiersze podają liczbę błędów na liczbę prób.")
                if !attempts.isEmpty {
                    let correct = attempts.filter(\.correct).count
                    Section("Arena · \(correct)/\(attempts.count) poprawnych · \(100 * correct / attempts.count)%") {
                        ForEach(PieceKind.allCases, id: \.self) { role in
                            tally(roleName(role), attempts.filter { $0.target.kind == role })
                        }
                        ForEach(1...8, id: \.self) { rank in
                            tally("Rząd \(rank)", attempts.filter { $0.rank == rank })
                        }
                    }
                }
            }.navigationTitle("Rozpoznawanie")
                .toolbar { Button("Gotowe") { summary = false } }
        }
    }

    private func tally(_ label: String, _ group: [RecognitionAttempt]) -> some View {
        LabeledContent(label, value: "\(group.filter { !$0.correct }.count) / \(group.count)")
    }

    private func play(_ trial: GrunwaldTrial, on item: Sample) async {
        do {
            // Leave a short still frame for the recording after the scene is ready.
            SimulatorPreview.ready()
            try await Task.sleep(for: .milliseconds(800))
            guard item.id == sample.id else { return }
            let opening = item.board.game.position
            let timings = try await trial.play(on: item.board)
            guard item.id == sample.id, !Task.isCancelled else { return }
            let game = item.board.game
            let values = timings.map { uci, elapsed in
                print("START lab lock \(uci) elapsed=\(elapsed)")
                return "\(uci)  \(elapsed.formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: 2))))"
            }
            if trial == .twoCaptures {
                result = values.joined(separator: "  ·  ")
            } else if let move = game.moves.last {
                let san = opening.san(move).replacingOccurrences(of: "R", with: "W")
                    .replacingOccurrences(of: "N", with: "S").replacingOccurrences(of: "Q", with: "H")
                result = "\(trial.title) · \(san)" + (game.resultMarker == "*" ? "" : " · \(game.resultMarker)")
            }
            print("START lab FEN \(game.position.fen)")
        } catch is CancellationError {
            return
        } catch {
            if item.id == sample.id, !Task.isCancelled { result = "Próba przerwana" }
        }
    }
}
#endif
