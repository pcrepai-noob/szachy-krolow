import ChronicleKit
import ChessCore
import GameFlow
import StockfishKit
import SwiftUI

struct GameScreen: View {
    let vm: GameViewModel
    let level: EngineLevel
    let engine: Engine
    let chapter: Chapter?
    let campaign: Bool
    @State private var load3D: Bool

    init(vm: GameViewModel, level: EngineLevel, engine: Engine, chapter: Chapter?, startIn2D: Bool,
         campaign: Bool = false) {
        self.campaign = campaign
        self.vm = vm
        self.level = level
        self.engine = engine
        self.chapter = chapter
        _tactical = State(initialValue: startIn2D)
        _load3D = State(initialValue: !startIn2D)
    }

    #if DEBUG
    @State private var opened = ContinuousClock.now
    @State private var reportedReady = false
    #endif
    @State private var showChapter = false
    @State private var boardAudio = SoundBoard()
    @State private var pace = PaceSettings.read().selection
    @AppStorage("showOpponentMoves") private var showOpponentMoves = false
    @AppStorage("chronicle.reading.v1") private var readingBytes = Data()
    private var reading: ReadingLog {
        (try? JSONDecoder().decode(ReadingLog.self, from: readingBytes)) ?? ReadingLog()
    }
    @State private var only2D = false
    @ViewBuilder private func armyTitle(_ color: Side) -> some View {
        if let chapter { Text(verbatim: chapter.army(color).name) }
        else { Text(Royal.faction(color)) }
    }
    @AppStorage("pieceNamesEnabled") private var pieceNamesEnabled = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var turn: Task<Void, Never>?
    @AppStorage(SoundSettings.enabledKey) private var soundEnabled = true
    @State private var confirmLeaving = false
    @State private var tactical = false
    @State private var recenter = 0
    @State private var isLeaving = false
    @State private var boardIsReady = false
    @State private var cinematic = CinematicDirector()
    @State private var inspectedPiece: Piece?
    @State private var pieceNameRequest = UUID()
    @State private var selectedFigure: FigureInfo?

    private var look: GrunwaldLook { BoardView.playerLook(for: chapter?.id) }
    private var closeBoard: Bool {
        !tactical && !only2D && look.usesBoardLens
    }

    private var isDuel: Bool { cinematic.isControllingCamera && !cinematic.isVictoryTour }
    private var leaveTitle: LocalizedStringKey { campaign ? "campaign.back" : "royal.leave" }
    private var duelCaption: CinematicDirector.DuelCaption? { isDuel ? cinematic.duelCaption : nil }

    var body: some View {
        ZStack {
            if load3D && !only2D {
                BoardView(vm: vm, cinematic: cinematic, sound: boardAudio, tactical: $tactical, recenter: recenter,
                          chapter: chapter, onFailure: { only2D = true }, onTap: handleTap, onReady: {
                    guard !isLeaving else { return }
                    boardAudio.startGame(vm.game, chapterID: chapter?.id, player: vm.human)
                    boardIsReady = true
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-preview2D") { tactical = true }
                    #endif
                    runTurn {
                        await vm.start()
                        #if DEBUG
                        if ProcessInfo.processInfo.arguments.contains("-demoCapture") {
                            try? await Task.sleep(for: .seconds(2))
                            guard !Task.isCancelled else { return }
                            await vm.tap(Square("e4")!)
                            await vm.tap(Square("d5")!)
                        } else if ProcessInfo.processInfo.arguments.contains("-demoMate") {
                            try? await Task.sleep(for: .seconds(2))
                            guard !Task.isCancelled else { return }
                            await vm.tap(Square("d1")!)
                            await vm.tap(Square("d8")!)
                            if ProcessInfo.processInfo.arguments.contains("-openChronicle"), chapter != nil {
                                try? await Task.sleep(for: .seconds(2))
                                showChapter = true
                                try? await Task.sleep(for: .seconds(2))
                                SimulatorPreview.ready()
                            }
                        }
                        #endif
                    }
                })
                .ignoresSafeArea()
                .foregroundStyle(.white)

                .allowsHitTesting(!tactical)
                .accessibilityHidden(tactical)

            }
            if tactical || only2D {
                Royal.night.ignoresSafeArea()
                TacticalBoard(vm: vm, onTap: handleTap)
                    .overlay(alignment: .top) {
                        if only2D {
                            Text("Scena 3D niedostępna · widok 2D").font(.caption)
                                .padding(6).background(Royal.night, in: Capsule())
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: 570)
                    .ignoresSafeArea(edges: .vertical)
                    .task {
                        guard only2D || !load3D, !boardIsReady, !isLeaving else { return }
                        boardIsReady = true
                        boardAudio.startGame(vm.game, chapterID: chapter?.id, player: vm.human)
                        vm.onMoveApplied = { [weak vm, boardAudio] _, before in
                            guard let vm else { return }
                            boardAudio.instant(vm.game, before: before)
                        }
                        runTurn { await vm.start() }
                    }
            }
            if !isDuel {
                if !only2D, !tactical, boardIsReady, look != .oversized {
                    LinearGradient(stops: [
                        .init(color: Royal.night, location: 0),
                        .init(color: Royal.night.opacity(0.90), location: 0.10),
                        .init(color: Royal.night.opacity(0.51), location: 0.20),
                        .init(color: .clear, location: 0.31),
                        .init(color: .clear, location: 0.72),
                        .init(color: Royal.night.opacity(0.70), location: 0.83),
                        .init(color: Royal.night.opacity(0.97), location: 0.92),
                        .init(color: Royal.night, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
                interface
                    .shadow(color: closeBoard ? .black.opacity(0.85) : .clear, radius: 2, y: 1)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !tactical { SkipMotionButton(cinematic: cinematic).padding(.top, isDuel ? 0 : 52) }
        }
        .background(Royal.night.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Royal.brass)
        .foregroundStyle(Royal.parchment)
        .confirmationDialog(LocalizedStringKey(campaign ? "campaign.confirmLeave" : "royal.confirm"),
                            isPresented: $confirmLeaving, titleVisibility: .visible) {
            Button(leaveTitle, role: .destructive, action: leaveGame)
            Button("royal.stay", role: .cancel) { }
        }
        .overlay(alignment: .bottom) {
            if let duelCaption {
                HStack(spacing: 12) {
                    RoyalMedallion(piece: duelCaption.attacker, size: 44, chapterID: chapter?.id)
                    VStack(spacing: 3) {
                        Text(PieceNames.duelLabel(for: duelCaption.attacker, chapterID: chapter?.id))
                        Text("duel.captures").font(.caption).foregroundStyle(Royal.brass)
                        Text(PieceNames.duelLabel(for: duelCaption.victim, chapterID: chapter?.id))
                    }
                    .font(.system(.headline, design: .serif, weight: .medium))
                    .multilineTextAlignment(.center)
                    RoyalMedallion(piece: duelCaption.victim, size: 44, chapterID: chapter?.id)
                }
                .foregroundStyle(Royal.parchment)
                .padding(16)
                .frame(maxWidth: .infinity)
                .shadow(color: closeBoard ? .black : .clear, radius: 2, y: 1)
                .background {
                    if !closeBoard {
                        LinearGradient(colors: [.clear, Royal.night.opacity(0.84), Royal.night],
                                       startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                    }
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            }
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: 0.3), value: duelCaption)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            cinematic.interruptVictoryTour()
        })
        .task(id: pieceNameRequest) {
            guard inspectedPiece != nil else { return }
            let request = pieceNameRequest
            do {
                try await Task.sleep(for: .seconds(2.5))
                guard request == pieceNameRequest else { return }
                inspectedPiece = nil
            } catch { }
        }
        .sheet(isPresented: $showChapter) {
            if let chapter { ChapterReader(chapter:chapter,game:vm.game,side:vm.human) }
        }
        .onChange(of: showOpponentMoves) { _, enabled in
            if !enabled { vm.dismissOpponentPreview() }
        }
        .modifier(BoardAudio(sound: boardAudio))
        .task(id: vm.clock.deadline) {
            if await vm.clock.waitForFlag() {
                vm.checkTimeout()
                #if DEBUG
                print("START clock result=\(vm.game.resultMarker) status=\(L.text(statusKey))")
                #endif
            }
        }
        .onChange(of: boardIsReady) { _, ready in
            if ready && scenePhase == .active { vm.resume() } else { vm.suspend() }
        }
        .onChange(of: pace) { _, value in
            #if DEBUG
            if campaign && ProcessInfo.processInfo.arguments.contains("-campaignPreview") { return }
            #endif
            value.save()
        }
        .onChange(of: vm.selected) { _, square in boardAudio.select(square, game: vm.game) }
        .sheet(item: $selectedFigure) { figure in
            FigureDetailView(figure: figure)
        }
        .sheet(isPresented: Binding(get: { vm.pendingPromotion != nil }, set: { _ in })) {
            PromotionView { kind in
                runTurn { await vm.choosePromotion(kind) }
            }
            .preferredColorScheme(.light)
            .tint(GameStyle.royal)
            .presentationDetents([.medium])
            .interactiveDismissDisabled()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { vm.suspend(); vm.dismissOpponentPreview() }
            if phase == .active, boardIsReady { vm.resume(); runTurn { await vm.start() } }
        }
        .onDisappear {
            turn?.cancel()
            vm.onMoveApplied = nil
        }
    }

    private func handleTap(_ square: Square?) {
        inspectedPiece = pieceNamesEnabled && !only2D && !tactical ? square.flatMap { vm.game.position[$0] } : nil
        pieceNameRequest = UUID()
        guard let square else { return }
        runTurn { await vm.tap(square, previewOpponent: showOpponentMoves) }
    }

    private var interface: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if !only2D { RoyalMedallion(piece: Piece(kind: .king, side: vm.human.opposite), size: closeBoard ? 40 : 48, chapterID: chapter?.id) }
                VStack(alignment: .leading, spacing: 4) {
                    armyTitle(vm.human.opposite)
                        .font(.system(.title3, design: .serif, weight: .medium))
                    HStack(spacing: 6) {
                        Text(LocalizedStringKey(level.nameKey))
                        if !campaign || level.elo != nil || level.nameKey != "campaign.squire" {
                            Text(verbatim: "·")
                            Text(verbatim: level.elo.map { "\($0) Elo" } ?? L.text("royal.full"))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Royal.quiet)
                }
                .lineLimit(2).minimumScaleFactor(0.78).layoutPriority(1)
                Spacer(minLength: 0)
                if vm.clock.enabled { ClockPanel(clock: vm.clock, side: vm.human.opposite) }
                Menu {
                    if look == .oversized, !tactical, !only2D {
                        Picker("pace.title", selection: $pace) {
                            Text("pace.match").tag(GamePace.match)
                            Text("pace.cinematic").tag(GamePace.cinematic)
                            Text("pace.fast").tag(GamePace.fast)
                        }
                        .pickerStyle(.menu)
                    }
                    Toggle("Ruchy przeciwnika", isOn: $showOpponentMoves)
                    Toggle("start.sound", isOn: $soundEnabled)
                    if boardIsReady, !vm.game.moves.isEmpty {
                        ShareLink(item: vm.game.pgn) {
                            Label("royal.share", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button(role: .destructive) {
                        if vm.game.resultMarker == "*", !vm.game.moves.isEmpty { confirmLeaving = true }
                        else { leaveGame() }
                    } label: {
                        Label(leaveTitle, systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .disabled(isLeaving)
                } label: {
                    RoyalIcon(symbol: "ellipsis")
                }
                .accessibilityLabel(Text("royal.menu"))
            }
            if boardIsReady {
                HStack(spacing: 12) {
                    Rectangle().fill(Royal.brass.opacity(0.50)).frame(width: 30, height: 1)
                    Text(LocalizedStringKey(statusKey))
                        .font(.system(.title2, design: .serif, weight: .medium))
                        .foregroundStyle(Royal.parchment)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.72)
                        .accessibilityAddTraits(.updatesFrequently)
                    Rectangle().fill(Royal.brass.opacity(0.50)).frame(width: 30, height: 1)
                }
                .shadow(color: .black, radius: 5)
                .padding(.top, closeBoard ? 6 : 14)
                .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
            if boardIsReady {
                footer
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, closeBoard ? 4 : 8)
        .frame(maxWidth: 570)
        .foregroundStyle(Royal.parchment)
    }

    private var footer: some View {
        VStack(spacing: closeBoard ? 5 : 12) {
            if vm.saveFailed {
                Text("Nie udało się zapisać ruchu. Sprawdź wolne miejsce i ponów próbę.")
                    .font(.footnote).multilineTextAlignment(.center)
            }
            if vm.opponentFailed {
                Button("game.retry") { runTurn { await vm.start() } }
                    .buttonStyle(RoyalButton())
                    .disabled(isLeaving)
            } else if vm.game.resultMarker != "*", !campaign {
                HStack(spacing:12) {
                    if chapter != nil, reading.mode != .silent {
                        Button("Kronika") { showChapter = true }.disabled(isLeaving || vm.isInputLocked)
                    }
                    Button("game.newGame", action: leaveGame)
                        .buttonStyle(RoyalButton()).disabled(isLeaving)
                }
            } else if let preview = vm.opponentPreview {
                HStack(spacing: 5) {
                    if pieceNamesEnabled, !tactical, !only2D, let piece = vm.game.position[preview.origin] {
                        TacticalGlyph(piece: piece).frame(width: 31, height: 31).accessibilityHidden(true)
                    }
                    OpponentCaption(preview: preview)
                    if pieceNamesEnabled, !only2D, let piece = vm.game.position[preview.origin],
                       let figure = FigureInfo.lookup(piece: piece, chapterID: chapter?.id) {
                        Button { selectedFigure = figure } label: {
                            Image(systemName: "info.circle").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Text(verbatim: figure.name))
                    }
                }
            } else if pieceNamesEnabled, let inspectedPiece {
                pieceLabel(for: inspectedPiece)
            } else if let last = vm.game.moves.last {
                HStack(spacing: 9) {
                    Text("royal.last").foregroundStyle(Royal.quiet)
                    Text(verbatim: last.from.algebraic + "  →  " + last.to.algebraic)
                        .foregroundStyle(Royal.brass).fontWeight(.semibold)
                    if let promotion = last.promotion { Text(LocalizedStringKey(promotion.nameKey)) }
                }
                .font(.subheadline)
                .padding(.horizontal, 12).frame(minHeight: 34)
                .background(Royal.night.opacity(0.77), in: Capsule())
                .allowsHitTesting(false)
            } else {
                Text("game.tapHint").font(.subheadline)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 4)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 10) {
                if !only2D { RoyalMedallion(piece: Piece(kind: .king, side: vm.human), size: closeBoard ? 40 : 48, chapterID: chapter?.id) }
                VStack(alignment: .leading, spacing: 4) {
                    armyTitle(vm.human)
                        .font(.system(.title3, design: .serif, weight: .medium))
                    Text(vm.human == .white ? "game.youWhite" : "game.youBlack")
                        .font(.caption).foregroundStyle(Royal.quiet)
                }
                .lineLimit(2).minimumScaleFactor(0.78).layoutPriority(1)
                Spacer(minLength: 0)
                if vm.clock.enabled { ClockPanel(clock: vm.clock, side: vm.human) }
                if !only2D && !tactical {
                    ArenaCameraMenu(recenter: $recenter)
                        .disabled(cinematic.isControllingCamera)
                }
                if !only2D {
                    Button {
                        if !load3D {
                            vm.onMoveApplied = nil
                            boardIsReady = false
                            load3D = true
                        }
                        tactical.toggle()
                        inspectedPiece = nil
                    } label: {
                        Text(verbatim: tactical ? "3D" : "2D")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Royal.brass)
                            .frame(width: 48, height: 44)
                            .background(Royal.brass.opacity(0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder(Royal.brass.opacity(0.53)))
                    }
                    .accessibilityLabel(tactical ? Text("royal.to3D") : Text("royal.to2D"))
                    .disabled((vm.isInputLocked && cinematic.playback == nil) || cinematic.isControllingCamera || isLeaving)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func pieceLabel(for piece: Piece) -> some View {
        let figure = FigureInfo.lookup(piece: piece, chapterID: chapter?.id)
        return Button {
            selectedFigure = figure
        } label: {
            HStack(spacing: 10) {
                RoyalMedallion(piece: piece, size: 36, chapterID: chapter?.id)
                TacticalGlyph(piece: piece).frame(width: 31, height: 31).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(PieceNames.label(for: piece))
                        .font(.system(.subheadline, design: .serif, weight: .semibold))
                    if let figure {
                        Text(figure.nameWithYears)
                            .font(.caption)
                    }
                }
                if figure != nil {
                    Image(systemName: "info.circle")
                        .font(.subheadline)
                        .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Royal.night.opacity(0.88), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(figure == nil || vm.pendingPromotion != nil)
        .allowsHitTesting(figure != nil)
        .accessibilityElement(children: .combine)
        .accessibilityHint(figure == nil ? Text("") : Text("figure.openHint"))
    }

    private var statusKey: String {
        if let flagged = vm.clock.flagged {
            if vm.game.resultMarker == "1/2-1/2" { return "Remis na czas · brak materiału do mata" }
            return flagged == vm.human ? "Przegrywasz na czas" : "Wygrywasz na czas"
        }
        if vm.pendingPromotion != nil { return "promotion.title" }
        if vm.opponentFailed { return "game.engineUnavailable" }
        if vm.isInputLocked {
            return vm.game.position.sideToMove == vm.human ? "game.moving" : "game.thinking"
        }
        switch vm.game.status {
        case .ongoing:
            if vm.game.position.sideToMove != vm.human { return "game.thinking" }
            return vm.game.position.isInCheck ? "game.check" : "game.yourMove"
        case .checkmate(let winner):
            return winner == vm.human ? "result.youWin" : "result.computerWins"
        case .draw(let reason):
            switch reason {
            case .stalemate: return "result.stalemate"
            case .fiftyMove: return "result.fiftyMove"
            case .threefold: return "result.threefold"
            case .insufficientMaterial: return "result.insufficientMaterial"
            }
        }
    }

    private func runTurn(_ action: @escaping @MainActor () async -> Void) {
        guard turn == nil, !isLeaving else { return }
        turn = Task {
            #if DEBUG
            let started = ContinuousClock.now
            let ply = vm.game.moves.count
            #endif
            await action()
            #if DEBUG
            if !reportedReady, boardIsReady, !isLeaving, !Task.isCancelled, !vm.isInputLocked,
               !vm.opponentFailed, !cinematic.isControllingCamera, vm.game.position.sideToMove == vm.human {
                reportedReady = true
                if vm.clock.enabled {
                    if let chapter, let figure = FigureInfo.lookup(piece: Piece(kind: .bishop, side: .white), chapterID: chapter.id) {
                        print("START language chapter=\(chapter.id) army=\(chapter.white.name) figure=\(figure.name)")
                    }
                    print("START clock limit=\(vm.clock.control.moveLimit) lang=\(L.language) bishop=\(L.text("piece.bishop"))")
                }
                print("START board \(tactical || only2D ? "2D" : "3D") playable=\(opened.duration(to: .now))")
                SimulatorPreview.ready()
            }
            if vm.game.moves.count > ply {
                print("START input-lock ply=\(ply) elapsed=\(started.duration(to: .now))")
            }
            #endif
            if !Task.isCancelled, !isLeaving, let chapter, !vm.opponentFailed,
               vm.game.status != .ongoing, !reading.completed.contains(chapter.id) {
                var log = reading
                log.completed.insert(chapter.id)
                if let data = try? JSONEncoder().encode(log) { readingBytes = data }
            }
            turn = nil
            if campaign, !Task.isCancelled, !isLeaving, vm.game.status != .ongoing { leaveGame() }
        }
    }

    private func leaveGame() {
        isLeaving = true
        boardAudio.stopGame()
        cinematic.playback?.finish(.cancel)
        vm.close()
        turn?.cancel()
        Task {
            await engine.stop()
            await turn?.value
            dismiss()
        }
    }
}
