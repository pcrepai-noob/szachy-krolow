import ChronicleKit
import ChessCore
import GameFlow
import StockfishKit
import SwiftUI

struct StartView: View {
    let engine: Engine
    @AppStorage("showOpponentMoves") private var showOpponentMoves = false
    @State private var pace = PaceSettings.read().selection
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("game.language") private var language = "pl"
    @AppStorage(SoundSettings.crowdKey) private var crowd = false
    @AppStorage(SoundSettings.enabledKey) private var soundEnabled = true
    @AppStorage(SoundSettings.effectsKey) private var effectsVolume = 1.0
    @AppStorage(SoundSettings.ambienceKey) private var ambienceVolume = 1.0
    @AppStorage("pieceNamesEnabled") private var pieceNamesEnabled = true
    @State private var level = EngineLevel.all[0]
    @State private var multiplayer = false
    @State private var book: Chronicle?
    @AppStorage("activeChapterID") private var chapterID = "grunwald-1410"
    @AppStorage("chronicle.reading.v1") private var readingBytes = Data()
    @AppStorage("campaign.road.v1") private var campaignBytes = Data()
    @State private var showingCampaign = false
    private var chapter: Chapter? { book?.chapter(chapterID) }
    private var grunwald: Bool { chapter == nil || chapterID == "grunwald-1410" }
    private var storyMode: StoryMode {
        (try? JSONDecoder().decode(ReadingLog.self, from: readingBytes))?.mode ?? .brief
    }
    @State private var side = Side.white
    @AppStorage("startIn2D") private var startIn2D = false
    @State private var saved: SavedMatch?
    @State private var saveNotice: String?
    @State private var replaceSolo = false
    @State private var session: GameSession?
    @State private var showingAbout = false
    @State private var showingFigures = false
    @State private var showingSettings = false
    @State private var library: LibraryView.Tab?
    #if DEBUG
    @State private var launchTrial = GrunwaldTrial(arguments: ProcessInfo.processInfo.arguments)
    @State private var labChapter: Chapter?
    #endif

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, 530)
            ScrollView {
                VStack(spacing: 0) {
                    cover(width: width, top: geo.safeAreaInsets.top)
                    VStack(spacing: 16) {
                        Picker("Tryb gry", selection: $multiplayer) {
                            Text("Jeden gracz").tag(false)
                            Text("Multiplayer").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if !multiplayer {
                            if let book {
                                CampaignEntry(book: book, data: campaignBytes) { showingCampaign = true }
                            }
                            Text("campaign.quick")
                                .font(.system(.title3, design: .serif, weight: .semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                            if let book { ChapterMenu(book: book, choice: $chapterID) }
                            HStack(spacing: 10) {
                                faction(.white)
                                faction(.black)
                            }
                            difficulty
                            TimeControlMenu()
                            if let chapter, !grunwald {
                                Label(L.text(chapter.sceneName), systemImage: "cube.transparent")
                                    .font(.subheadline).foregroundStyle(Royal.brass)
                            }
                            ArenaViewPicker(startIn2D: $startIn2D)
                            if !startIn2D {
                                Text("board.cameraHint")
                                    .font(.footnote).foregroundStyle(Royal.quiet)
                            }
                            if let chapter, storyMode != .silent {
                                DisclosureGroup(chapter.hook) {
                                    Text(verbatim: chapter.prologue).font(.callout).padding(.top, 8)
                                }.font(.subheadline)
                            }
                            if let saveNotice { Text(verbatim: L.text(saveNotice)).font(.footnote) }
                            if let saved {
                                Button {
                                    openSolo(saved.info, game: saved.game, clock: saved.clock)
                                } label: {
                                    Label(L.text("Wznów") + " · " + (book?.chapter(saved.info.chapterID)?.place ?? saved.info.chapterID),
                                          systemImage: "play.fill")
                                }.buttonStyle(RoyalButton())
                            }
                            Button {
                                if saved != nil || saveNotice != nil { replaceSolo = true }
                                else { startGame() }
                            } label: {
                                HStack(spacing: 12) {
                                    Text("royal.play")
                                    Image(systemName: "arrow.right").font(.body)
                                }
                            }
                            .buttonStyle(RoyalButton())
                            .disabled(book == nil)
                            #if DEBUG
                            if let chapter, grunwald { GrunwaldChooser { labChapter = chapter } }
                            #endif
                            Group {
                                Button { showingFigures = true } label: {
                                    Label("figures.title", systemImage: "book")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Royal.brass)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                Button { library = .chapters } label: {
                                    Label("Kronika · ścieżki i zadania", systemImage: "books.vertical")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Royal.brass)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .disabled(book == nil)
                            }
                        } else {
                            DuelLauncher()
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 14)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .background(Royal.night.ignoresSafeArea())
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
        .preferredColorScheme(.dark)
        .task(id: language) {
            let catalog = await Task.detached { try? L.book() }.value
            if Task.isCancelled { return }
            if let catalog, catalog.chapter(chapterID) == nil { chapterID = "grunwald-1410" }
            #if DEBUG
            if book == nil, launchTrial != nil {
                labChapter = catalog?.chapter("grunwald-1410")
            }
            #endif
            book = catalog
            refreshSolo()
            #if DEBUG
            guard launchTrial == nil else { return }
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-autostart") {
                if let n = args.firstIndex(of: "-chapterID"), n + 1 < args.count,
                   catalog?.chapter(args[n + 1]) != nil { chapterID = args[n + 1] }
                if args.contains("-previewBlack") { side = .black } else { side = .white }
                // Preview sessions must never replace a player's saved game.
                session = GameSession(vm: GameViewModel(human: side,
                    opponent: EngineMoveSource(engine: engine, level: level), restoring: Game(),
                    clock: MatchClock(state: ClockState(TimeControlMenu.selected))), level: level, chapter: chapter)
            }
            if args.contains("-demoMate") || args.contains("-demoCapture") {
                if let n = args.firstIndex(of: "-chapterID"), n + 1 < args.count,
                   catalog?.chapter(args[n + 1]) != nil { chapterID = args[n + 1] }
                session = GameSession(vm: GameViewModel(
                    human: .white, opponent: EngineMoveSource(engine: engine, level: level),
                    start: Position(fen: args.contains("-demoMate")
                        ? "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"
                        : "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2")!
                ), level: level, chapter: chapter)
            }
            if args.contains("-duelLocal") { multiplayer = true }
            if args.contains("-storyFull") { ReadingStore.update(&readingBytes) { $0.mode = .full } }
            if let n = args.firstIndex(of: "-openLibrary"), n + 1 < args.count {
                library = ["paths": .paths, "puzzles": .puzzles][args[n + 1]] ?? .chapters
                try? await Task.sleep(for: .seconds(1))
                if !args.contains("-openPuzzle") { SimulatorPreview.ready() }
            }
            #endif
        }
        .sheet(isPresented: $showingAbout) { AboutView().preferredColorScheme(.light).tint(GameStyle.royal) }
        .sheet(isPresented: $showingFigures) { FiguresView(chapter: chapter) }
        .sheet(isPresented: $showingSettings) { settings }
        .sheet(item: $library) { tab in
            if let book { LibraryView(book: book, tab: tab) }
        }
        .fullScreenCover(isPresented: $showingCampaign) {
            if let book {
                CampaignView(book: book, engine: engine, data: $campaignBytes)
            }
        }
        .confirmationDialog("Zastąpić poprzednią partię z komputerem?", isPresented: $replaceSolo, titleVisibility: .visible) {
            Button("Rozpocznij nową partię", role: .destructive, action: startGame)
            Button("Anuluj", role: .cancel) {}
        }
        .fullScreenCover(item: $session, onDismiss: refreshSolo) { session in
            GameScreen(vm: session.vm, level: session.level, engine: engine, chapter: session.chapter,
                       startIn2D: session.vm.onCommit != nil && startIn2D)
        }
        #if DEBUG
        .fullScreenCover(item: $labChapter, onDismiss: { launchTrial = nil }) { chapter in
            GrunwaldLab(chapter: chapter, trial: launchTrial)
        }
        .onAppear {
            guard launchTrial == nil else { return }
            // Dev only: `-autostart` opens a game straight away (screenshots in the simulator).
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-demoMate") || args.contains("-demoCapture") {
                // These need the chapter catalogue loaded by .task.
                return
            } else if args.contains("-demoWalk") {
                // Dev only: kings alone on the board, so the walk can be filmed in the simulator.
                session = GameSession(vm: GameViewModel(
                    human: .white, opponent: EngineMoveSource(engine: engine, level: level),
                    start: Position(fen: "4k3/8/8/8/8/8/8/4K3 w - - 0 1")!
                ), level: level)
            } else if !args.contains("-autostart"), !args.contains("-openLibrary"), !args.contains("-duelLocal") {
                SimulatorPreview.ready()
            }
        }
        #endif
    }

    private func cover(width: CGFloat, top: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Group {
                if !multiplayer { RoyalCover(chapterID: chapter?.id) }
                else {
                    ZStack {
                        RadialGradient(colors: [Royal.brass.opacity(0.23), Royal.panel, Royal.night],
                                       center: .center, startRadius: 4, endRadius: width * 0.62)
                        Image(systemName: multiplayer ? "person.2.fill" : "crown.fill")
                            .font(.system(size: width*0.19, weight:.light))
                            .foregroundStyle(Royal.gilt)
                            .offset(y: -width*0.09)
                            .accessibilityHidden(true)
                    }
                }
            }
                .frame(width: width, height: width)
                .clipped()
                .overlay(LinearGradient(stops: [
                    .init(color: Royal.night.opacity(0.48), location: 0),
                    .init(color: .clear, location: 0.29),
                    .init(color: .clear, location: 0.47),
                    .init(color: Royal.night.opacity(0.82), location: 0.76),
                    .init(color: Royal.night, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            HStack {
                Button { showingAbout = true } label: { RoyalIcon(symbol: "info") }
                    .accessibilityLabel(Text(LocalizedStringKey(AboutInfo.titleKey)))
                Spacer()
                Button { soundEnabled.toggle() } label: {
                    RoyalIcon(symbol: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .accessibilityLabel(Text("start.sound"))
                .accessibilityValue(soundEnabled ? Text("Włączony") : Text("Wyłączony"))
                Button {
                    pace = PaceSettings.read().selection
                    showingSettings = true
                } label: { RoyalIcon(symbol: "slider.horizontal.3") }
                    .accessibilityLabel(Text("royal.settings"))
            }
            .buttonStyle(.plain)
            .padding(.top, max(14, top + 3))
            .padding(.horizontal, 18)
            VStack(spacing: 6) {
                Spacer()
                Group {
                    if multiplayer { Text("POJEDYNEK") }
                    else if let chapter { Text(verbatim: chapter.place.uppercased() + "  ·  " + String(chapter.year)) }
                    else { Text("royal.battle") }
                }
                    .font(.system(size: 11, weight: .semibold)).tracking(3.2)
                    .foregroundStyle(Royal.brass)
                Text("royal.title")
                    .font(.system(size: width * 0.092, weight: .medium, design: .serif))
                    .tracking(0.5).lineLimit(1).minimumScaleFactor(0.76)
                HStack(spacing: 14) {
                    Rectangle().frame(width: 46, height: 1)
                    Text("royal.poland").font(.system(size: 14, weight: .medium, design: .serif)).tracking(5)
                    Rectangle().frame(width: 46, height: 1)
                }
                .foregroundStyle(Royal.brass)
            }
            .shadow(color: .black, radius: 5)
            .padding(.horizontal, 16)
            .padding(.bottom, 25)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("app.title"))
        }
        .frame(width: width, height: width)
    }

    private func faction(_ army: Side) -> some View {
        let active = side == army
        return Button {
            side = army
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    TacticalGlyph(piece: Piece(kind: .pawn, side: army))
                        .frame(width: 20, height: 20).accessibilityHidden(true)
                        .padding(1).background(Royal.uniform(army), in: Circle())
                    Text(army == .white ? "side.white" : "side.black")
                        .font(.caption.weight(.medium)).foregroundStyle(active ? Royal.brass : Royal.quiet)
                    if active { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Royal.brass) }
                }
                Group {
                    if let chapter { Text(verbatim: chapter.army(army).name) }
                    else { Text(Royal.faction(army)) }
                }
                    .font(.system(.body, design: .serif, weight: .semibold))
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.82).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(active ? Royal.brass.opacity(0.12) : Royal.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(active ? Royal.brass : .white.opacity(0.12), lineWidth: active ? 1.4 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var difficulty: some View {
        Menu {
            Picker("royal.strength", selection: $level) {
                ForEach(EngineLevel.all, id: \.self) { option in
                    Text(verbatim: L.text(option.nameKey) + " · " + rating(option))
                        .tag(option)
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown").foregroundStyle(Royal.brass)
                VStack(alignment: .leading, spacing: 3) {
                    Text("royal.strength").font(.caption).foregroundStyle(Royal.quiet)
                    Text(LocalizedStringKey(level.nameKey))
                        .font(.system(.headline, design: .serif, weight: .medium))
                }
                Spacer(minLength: 4)
                Text(verbatim: rating(level)).font(.caption.monospacedDigit()).foregroundStyle(Royal.brass)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Royal.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.1)))
            .foregroundStyle(Royal.parchment)
        }
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Picker("Język", selection: $language) {
                    Text(verbatim: "Polski").tag("pl")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "Nederlands").tag("nl")
                    Text(verbatim: "Deutsch").tag("de")
                }
                StoryModeSetting()
                Section {
                    Toggle("Ruchy przeciwnika", isOn: $showOpponentMoves)
                } footer: {
                    Text("W swojej turze dotknij figury rywala. Zobaczysz, dokąd mogłaby się ruszyć przy obecnym ustawieniu. Małe błękitne kółko oznacza ruch, duże oznacza bicie. Dotknij ponownie, żeby ukryć podgląd.")
                }
                Section("pace.title") {
                    paceRow(.match, "pace.match", "pace.match.detail")
                    paceRow(.cinematic, "pace.cinematic", "pace.cinematic.detail")
                    paceRow(.fast, "pace.fast", "pace.fast.detail")
                }
                Section("Remis automatyczny") {
                    Text("Partia kończy się remisem przy trzecim wystąpieniu tej samej pozycji z tymi samymi możliwościami ruchu albo po 50 ruchach każdej strony bez bicia i ruchu pionem. Mat ma pierwszeństwo.")
                }
                Section {
                    Toggle("start.sound", isOn: $soundEnabled)
                    Toggle("Okrzyki", isOn: $crowd).disabled(!soundEnabled)
                    volume("sound.effects", $effectsVolume)
                    volume("sound.ambience", $ambienceVolume)
                }
                Toggle("start.pieceNames", isOn: $pieceNamesEnabled)
            }
            .scrollContentBackground(.hidden).background(Royal.night)
            .navigationTitle("royal.settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("figure.close") { showingSettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func volume(_ title: LocalizedStringKey, _ level: Binding<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(level.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }.accessibilityHidden(true)
            Slider(value: level, in: 0...1, step: 0.05) { Text(title) }
        }
        .disabled(!soundEnabled)
    }

    private func paceRow(_ choice: GamePace, _ title: LocalizedStringKey,
                         _ detail: LocalizedStringKey) -> some View {
        Button {
            pace = choice
            choice.save()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    if choice == pace, choice != .fast, reducedMotion {
                        Text("pace.reduced").font(.footnote).foregroundStyle(Royal.brass)
                    }
                }
                Spacer()
                if choice == pace { Image(systemName: "checkmark").foregroundStyle(Royal.brass) }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice == pace ? .isSelected : [])
    }

    private func rating(_ option: EngineLevel) -> String {
        option.elo.map { "\($0) Elo" } ?? L.text("royal.full")
    }

    private func refreshSolo() {
        let result = SessionStore.shared.read(.solo) { info in
            book?.chapter(info.chapterID) != nil && EngineLevel.all.contains { $0.nameKey == info.level }
        }
        saved = result.match
        saveNotice = result.warning
    }

    private func startGame() {
        let info = SessionInfo(id: UUID(), chapterID: chapterID, human: side, level: level.nameKey)
        do {
            let control = TimeControlMenu.selected
            let clock = control == .unlimited ? nil : ClockState(control)
            try SessionStore.shared.save(Game(), info: info, clock: clock)
            openSolo(info, game: Game(), clock: clock)
        } catch { saveNotice = "Nie udało się zapisać nowej partii. Sprawdź wolne miejsce." }
    }

    private func openSolo(_ info: SessionInfo, game: Game, clock: ClockState?) {
        guard let level = EngineLevel.all.first(where: { $0.nameKey == info.level }),
              let chapter = book?.chapter(info.chapterID), game.status == .ongoing else { return }
        let source = EngineMoveSource(engine: engine, level: level, sessionID: info.id)
        let model = GameViewModel(human: info.human, opponent: source, restoring: game, clock: MatchClock(state: clock))
        model.onCommit = { [weak model] in try SessionStore.shared.save($0, info: info, clock: model?.savingClock) }
        session = GameSession(vm: model, level: level, chapter: chapter)
    }
}

private struct GameSession: Identifiable {
    let id = UUID()
    let vm: GameViewModel
    let level: EngineLevel
    var chapter: Chapter? = nil
}

extension Chapter {
    @MainActor var sceneName: String {
        BattlefieldEnvironment.themes.first { themes3D.contains($0.id) }?.name ?? place
    }
}
