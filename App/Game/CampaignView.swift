import ChessCore
import ChronicleKit
import GameFlow
import StockfishKit
import SwiftUI

extension CampaignDifficulty {
    var title: String { L.text("campaign." + rawValue) }

    func opponent(at index: Int) -> EngineLevel {
        let elo: Int?
        switch self {
        case .squire: return .squire(battle: index)
        case .knight: elo = [1320, 1450, 1600, 1750, 1900, 2100][index]
        case .king: elo = [1600, 1900, 2200, 2500, 2800, nil][index]
        }
        let time = EngineLevel.all.first { ($0.elo ?? Int.max) >= (elo ?? Int.max) }?.moveTimeMs
        return EngineLevel(nameKey: "campaign." + rawValue, elo: elo, moveTimeMs: time ?? EngineLevel.full.moveTimeMs)
    }
}

struct CampaignEntry: View {
    let book: Chronicle
    let data: Data
    let open: () -> Void

    var body: some View {
        let count = CampaignProgress.restore(data, order: book.chapters.map(\.id))?.victories.count ?? 0
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill").font(.title2).foregroundStyle(Royal.gilt)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: L.text("campaign.label") + " · " + L.text("campaign.title"))
                        .font(.system(.headline, design: .serif, weight: .semibold))
                    Text(verbatim: String(format: L.text("campaign.progress"), count, book.chapters.count))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Royal.brass)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Royal.brass)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .background(Royal.brass.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Royal.brass.opacity(0.65)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CampaignView: View {
    enum Page: String { case start, map, intro, victory, defeat, draw, finished }

    private struct Battle: Identifiable {
        let id: UUID
        let model: GameViewModel
        let level: EngineLevel
    }

    let book: Chronicle
    let engine: Engine
    private let store: SessionStore?
    @Binding private var data: Data
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("chronicle.reading.v1") private var reading = Data()
    @AppStorage("startIn2D") private var startIn2D = false
    @State private var progress: CampaignProgress
    @State private var selected: Int
    @State private var page: Page
    @State private var saved: SavedMatch?
    @State private var notice: String?
    @State private var session: Battle?
    @State private var outcome: Page?
    @State private var playedLevel = CampaignDifficulty.knight
    @State private var puzzle = false
    @State private var confirmReset = false
    @State private var confirmReplace = false

    init(book: Chronicle, engine: Engine, data: Binding<Data>, store: SessionStore? = .shared) {
        self.book = book
        self.engine = engine
        self.store = store
        _data = data
        let ids = book.chapters.map(\.id)
        let restored = CampaignProgress.restore(data.wrappedValue, order: ids)
        let road = restored ?? CampaignProgress()
        let current = min(road.victories.count, ids.count - 1)
        let slot = store?.read(.campaign) { ids.prefix(current + 1).contains($0.chapterID) }
        let match = slot?.match
        _progress = State(initialValue: road)
        _saved = State(initialValue: match)
        _notice = State(initialValue: slot?.warning)
        _selected = State(initialValue: match.flatMap { ids.firstIndex(of: $0.info.chapterID) } ?? current)
        _page = State(initialValue: restored == nil && match == nil ? .start : .map)
    }

    private var order: [String] { book.chapters.map(\.id) }
    private var chapter: Chapter { book.chapters[selected] }
    private var won: Int { progress.victories.count }
    private var solved: Bool { ReadingStore.decode(reading).solved.contains(chapter.id) }
    private var locked: Bool { selected > won }
    private var resuming: Bool { saved?.info.chapterID == chapter.id }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            ScrollView {
                VStack(spacing: 0) {
                    switch page {
                    case .start:
                        CampaignStart(difficulty: $progress.difficulty, width: width,
                                      top: geo.safeAreaInsets.top, back: { dismiss() }) {
                            persist()
                            page = .map
                        }
                    case .map:
                        map(width: width).padding(.top, geo.safeAreaInsets.top)
                    case .intro, .victory, .defeat, .draw, .finished:
                        story(width: width, top: geo.safeAreaInsets.top)
                    }
                    if let notice {
                        Text(verbatim: L.text(notice)).font(.footnote).foregroundStyle(Royal.quiet)
                            .padding(.horizontal, 22).padding(.vertical, 8)
                    }
                }
                .padding(.bottom, max(12, geo.safeAreaInsets.bottom))
                .frame(width: width)
                .frame(minHeight: height, alignment: .top)
            }
            .id(page)
            .lineLimit(nil)
            .ignoresSafeArea(edges: .vertical)
        }
        .background(Royal.night.ignoresSafeArea())
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
        .preferredColorScheme(.dark)
        .confirmationDialog("campaign.resetQuestion", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("campaign.reset", role: .destructive, action: reset)
            Button("Anuluj", role: .cancel) {}
        } message: { Text("campaign.resetDetail") }
        .confirmationDialog("campaign.replace", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("campaign.fight", role: .destructive, action: newGame)
            Button("Anuluj", role: .cancel) {}
        }
        .sheet(isPresented: $puzzle) {
            NavigationStack {
                PuzzleScreen(chapter: chapter)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Zamknij") { puzzle = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .tint(Royal.brass)
        }
        .fullScreenCover(item: $session, onDismiss: battleClosed) { battle in
            GameScreen(vm: battle.model, level: battle.level, engine: engine, chapter: chapter,
                       startIn2D: startIn2D, campaign: true)
        }
    }

    private func persist() {
        if let bytes = try? JSONEncoder().encode(progress) { data = bytes }
    }

    private func reset() {
        do {
            try store?.resetCampaign()
            saved = nil
            notice = nil
            data = Data()
            progress = CampaignProgress()
            selected = 0
            page = .start
        } catch { notice = "campaign.resetError" }
    }

    private func newGame() {
        guard !locked else { return }
        let info = SessionInfo(id: UUID(), chapterID: chapter.id, campaign: progress.difficulty)
        do {
            let game = Game()
            try store?.save(game, info: info)
            open(info, game: game)
        } catch { notice = "Nie udało się zapisać nowej partii. Sprawdź wolne miejsce." }
    }

    private func open(_ info: SessionInfo, game: Game) {
        guard let difficulty = info.campaignDifficulty, info.chapterID == chapter.id, !locked else { return }
        playedLevel = difficulty
        notice = nil
        let level = difficulty.opponent(at: selected)
        let source = EngineMoveSource(engine: engine, level: level, sessionID: info.id)
        let model = GameViewModel(human: .white, opponent: source, restoring: game)
        model.onCommit = { next in
            try store?.save(next, info: info)
            // Commit the win before the final animation, even if the app is suspended during it.
            switch next.status {
            case .ongoing: return
            case .checkmate(winner: .white):
                progress.record(next.status, chapterID: info.chapterID, order: order)
                persist()
                outcome = .victory
            case .checkmate(winner: .black): outcome = .defeat
            case .draw: outcome = .draw
            }
        }
        session = Battle(id: info.id, model: model, level: level)
    }

    private func battleClosed() {
        let slot = store?.read(.campaign) { order.prefix(won + 1).contains($0.chapterID) }
        saved = slot?.match
        notice = slot?.warning
        page = outcome ?? .map
        outcome = nil
    }

    private func map(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            let title = Text("campaign.title")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(Royal.parchment)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.title3.bold())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Wstecz"))
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize { title }
                Spacer(minLength: 0)
                Menu {
                    Section {
                        Picker("campaign.level", selection: Binding(get: { progress.difficulty }, set: {
                            progress.difficulty = $0
                            persist()
                        })) {
                            ForEach(CampaignDifficulty.allCases, id: \.self) { difficulty in
                                Text(verbatim: difficulty.title).tag(difficulty)
                            }
                        }
                    } header: { Text("campaign.nextGame") }
                    Button("campaign.reset", role: .destructive) { confirmReset = true }
                } label: {
                    Text(verbatim: progress.difficulty.title)
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("campaign.level"))
                .accessibilityValue(Text(verbatim: progress.difficulty.title))
            }
            .foregroundStyle(Royal.brass)
            .padding(.leading, 6).padding(.trailing, 16)
            if typeSize.isAccessibilitySize { title.padding(.horizontal, 16) }

            CampaignMap(chapters: book.chapters, won: won, selected: $selected,
                        resumedID: saved?.info.chapterID, width: width)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    CampaignCaption(text: battleNumber)
                    Text(verbatim: chapter.place)
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 18).padding(.bottom, 6)
                .frame(maxWidth: .infinity, minHeight: width * 0.43, alignment: .bottomLeading)
                .background {
                    RoyalCover(chapterID: chapter.id)
                        .frame(width: width - 24, height: width * 0.82)
                        .clipped()
                        .offset(y: width * 0.05)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.32),
                                                     .init(color: .clear, location: 0.76)],
                                             startPoint: .top, endPoint: .bottom))
                }
                .clipped()
                VStack(alignment: .leading, spacing: 15) {
                    CampaignRulers(chapter: chapter)
                    Text(verbatim: chapter.hook).font(.subheadline)
                    seals(large: false)
                    Button {
                        if resuming, let saved { open(saved.info, game: saved.game) }
                        else { page = .intro }
                    } label: {
                        Text(verbatim: actionLabel)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(RoyalButton())
                    .disabled(locked).opacity(locked ? 0.72 : 1)
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18)
            }
            .background(Royal.panel)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.10)))
            .padding(.horizontal, 12).padding(.top, 6)
        }
    }

    private var battleNumber: String {
        String(format: L.text("campaign.battle"), selected + 1, order.count, chapter.year)
    }

    private var actionLabel: String {
        if locked { return String(format: L.text("campaign.locked"), book.chapters[selected - 1].place) }
        if resuming { return L.text("campaign.resume") }
        return L.text(selected < won ? "campaign.replay" : "campaign.play")
    }

    private func seals(large: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) :
            AnyLayout(HStackLayout(spacing: large ? 38 : 20))
        return layout {
            CampaignSeal(title: L.text("campaign.victory"), earned: selected < won, large: large)
            Button { puzzle = true } label: {
                CampaignSeal(title: L.text("campaign.puzzle"), earned: solved, large: large, puzzle: true)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
        }
        .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
    }

    private func story(width: CGFloat, top: CGFloat) -> some View {
        let finished = page == .finished
        return VStack(spacing: 18) {
            CampaignHero(id: finished ? nil : chapter.id, width: width, top: top,
                         caption: finished ? L.text("campaign.label") : page == .intro ? battleNumber :
                             chapter.place + " · " + String(chapter.year),
                         title: page == .intro ? chapter.place : L.text("campaign." + page.rawValue)) {
                page = .map
            }
            VStack(spacing: 18) {
                switch page {
                case .intro:
                    CampaignRulers(chapter: chapter)
                    Text(verbatim: chapter.prologue).font(.body).lineSpacing(4)
                    Spacer(minLength: 8)
                    Button("campaign.fight") {
                        if saved != nil { confirmReplace = true } else { newGame() }
                    }.buttonStyle(RoyalButton())
                case .victory:
                    seals(large: true)
                    VStack(alignment: .leading, spacing: 8) {
                        CampaignCaption(text: L.text("campaign.history"))
                        Text(verbatim: chapter.epilogue).font(.subheadline).lineSpacing(4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16).background(Royal.panel, in: RoundedRectangle(cornerRadius: 12))
                    Spacer(minLength: 0)
                    victoryActions
                case .defeat, .draw:
                    CampaignRulers(chapter: chapter)
                    Spacer(minLength: 10)
                    Button("campaign.retry") { page = .intro }.buttonStyle(RoyalButton())
                    if let easier = playedLevel.easier {
                        Button {
                            progress.difficulty = easier
                            persist()
                            page = .intro
                        } label: {
                            Text(verbatim: String(format: L.text("campaign.easier"), easier.title))
                                .frame(minHeight: 44)
                        }
                    }
                    Button("campaign.back") { page = .map }.frame(minHeight: 44)
                case .finished:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 180 : 94),
                                                 spacing: 12)], spacing: 20) {
                        ForEach(book.chapters) { battle in
                            CampaignSeal(title: battle.place, earned: true, large: true)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("campaign.back") { page = .map }.buttonStyle(RoyalButton())
                default: EmptyView()
                }
            }
            .padding(.horizontal, 22)
        }
    }

    private var victoryActions: some View {
        VStack(spacing: 6) {
            if selected + 1 < order.count {
                let next = book.chapters[selected + 1]
                Button {
                    selected += 1
                    page = .map
                } label: {
                    Text(verbatim: String(format: L.text("campaign.next"), next.place, next.year))
                        .padding(.horizontal, 10)
                }
                .buttonStyle(RoyalButton())
            } else {
                Button("campaign.finish") { page = .finished }.buttonStyle(RoyalButton())
            }
            Button { puzzle = true } label: {
                Text(verbatim: String(format: L.text("campaign.solve"), chapter.puzzle.name))
                    .frame(minHeight: 44)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    #if DEBUG
    init?(preview engine: Engine) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-campaignPreview"), i + 1 < args.count,
              let book = try? L.book(), book.chapters.count == 6 else { return nil }
        let name = args[i + 1]
        let preview = Page(rawValue: name) ?? .map
        let ids = book.chapters.map(\.id)
        var demo = CampaignProgress()
        let count = preview == .finished ? ids.count : preview == .start ? 0 : 2
        for id in ids.prefix(count) {
            demo.record(.checkmate(winner: .white), chapterID: id, order: ids)
        }
        self.init(book: book, engine: engine, data: .constant(Data()), store: nil)
        _progress = State(initialValue: demo)
        _selected = State(initialValue: name == "locked" ? 3 : preview == .victory ? 1 : min(count, ids.count - 1))
        _page = State(initialValue: preview)
    }
    #endif
}
