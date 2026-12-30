import ChessCore
import ChronicleKit
import SwiftUI

struct ChapterMenu: View {
    let book: Chronicle
    @Binding var choice: String
    @State private var reading = false
    var body: some View {
        if let page = book.chapter(choice) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(book.eras) { era in
                        Section(era.title) {
                            ForEach(book.chapters.filter { $0.eraID == era.id }) { chapter in
                                Button("\(chapter.place) · \(String(chapter.year))") { choice = chapter.id }
                            }
                        }
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: page.ruler).font(.caption).foregroundStyle(Royal.quiet)
                            Text(verbatim: "\(page.place) · \(page.year)")
                                .font(.system(.title3, design:.serif, weight:.semibold))
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }.frame(minHeight: 48)
                }
                Divider().frame(height: 32)
                Button { reading = true } label: {
                    Image(systemName:"book").frame(width:44,height:44)
                }.accessibilityLabel("Czytaj rozdział")
            }
            .padding(.leading,14).padding(.trailing,4).padding(.vertical,6)
            .background(Royal.panel,in:RoundedRectangle(cornerRadius:12))
            .sheet(isPresented:$reading) { ChapterReader(chapter:page,game:nil,side:.white) }
        }
    }
}

struct ChapterReader: View {
    let chapter: Chapter
    let game: Game?
    let side: Side
    /// Pushed inside the Kronika navigation stack instead of presented as its own sheet.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var book: Chronicle?
    @State private var after: AfterGame?
    @AppStorage("chronicle.reading.v1") private var stored = Data()
    private var reading: ReadingLog { ReadingStore.decode(stored) }

    var body: some View {
        if embedded { page } else {
            NavigationStack {
                page.toolbar { ToolbarItem(placement:.confirmationAction) { Button("Zamknij") { dismiss() } } }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                if let game { result(game) }
                Text(verbatim: chapter.date).font(.caption.bold()).foregroundStyle(Royal.brass)
                Text(verbatim: chapter.ruler).font(.system(.largeTitle,design:.serif))
                Text(verbatim: chapter.title).foregroundStyle(Royal.quiet)
                if game == nil {
                    Text(verbatim: chapter.hook).font(.headline)
                    Text(verbatim: chapter.prologue)
                }
                VStack(alignment:.leading,spacing:10) {
                    Text("W historii").font(.title2.bold())
                    Text(verbatim: chapter.epilogue)
                }
                .padding(14).frame(maxWidth:.infinity,alignment:.leading)
                .background(Royal.panel,in:RoundedRectangle(cornerRadius:12))
                if let main = after?.card {
                    VStack(alignment:.leading,spacing:8) {
                        if let note = after?.note {
                            Text(verbatim: L.text("Twój ruch") + " " + note.label).font(.caption.bold()).foregroundStyle(Royal.brass)
                        }
                        Text(verbatim: main.title).font(.headline)
                        Text(verbatim: main.body)
                        MarkReadButton(cardID: main.id)
                    }
                }
                ForEach(chapter.cards.filter { $0.id != after?.card?.id }) { card in
                    Divider()
                    DisclosureGroup {
                        VStack(alignment:.leading,spacing:8) {
                            Text(verbatim: card.body)
                            MarkReadButton(cardID: card.id)
                        }.padding(.top, 8)
                    } label: {
                        HStack {
                            Text(verbatim: card.title)
                            if reading.read.contains(card.id) {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(Royal.brass)
                                    .accessibilityLabel("Przeczytane")
                            }
                        }
                    }
                }
                DisclosureGroup(chapter.reflection.question) {
                    Text(verbatim: chapter.reflection.answer).padding(.top, 8)
                }
                if game == nil {
                    Text(verbatim: chapter.nextLine).font(.callout.italic()).foregroundStyle(Royal.quiet)
                }
                if let book {
                    let all = chapter.refs + chapter.cards.flatMap(\.refs) + chapter.reflection.refs
                    let ids = all.enumerated().filter { all.firstIndex(of: $0.element) == $0.offset }.map(\.element)
                    SourceLinks(refs: book.references(ids))
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(22)
        }
        .background(Royal.night.ignoresSafeArea())
        .navigationTitle(chapter.place)
        .navigationBarTitleDisplayMode(.inline)
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
        .task {
            let mode = reading.mode
            let seen = reading.read
            let page = chapter, snapshot = game, human = side
            let result = await Task.detached {
                let content = try? L.book()
                let summary = snapshot.flatMap { page.afterGame($0,human:human,start:$0.start,mode:mode,read:seen) }
                return (content, summary)
            }.value
            guard !Task.isCancelled else { return }
            book = result.0
            after = result.1
        }
    }

    /// The chess result, kept apart from the historical outcome below it.
    private func result(_ game: Game) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text("WYNIK PARTII").font(.caption.bold()).tracking(2).foregroundStyle(Royal.brass)
            Text(verbatim: outcome(game)).font(.system(.title2,design:.serif,weight:.semibold))
            Text(verbatim: L.text("Liczba półruchów") + " · \(game.moves.count)").font(.caption).foregroundStyle(Royal.quiet)
        }
        .padding(14).frame(maxWidth:.infinity,alignment:.leading)
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Royal.brass.opacity(0.5)))
    }

    private func outcome(_ game: Game) -> String {
        guard game.tags["Termination"] == "time forfeit" else { return Self.outcome(game.status, human: side) }
        if game.resultMarker == "1/2-1/2" { return L.text("Remis na czas · brak materiału do mata") }
        let won = (game.resultMarker == "1-0") == (side == .white)
        return L.text(won ? "Wygrywasz na czas" : "Przegrywasz na czas")
    }

    static func outcome(_ status: GameStatus, human: Side) -> String {
        switch status {
        case .ongoing: return L.text("Partia trwa")
        case .checkmate(let winner): return L.text(winner == human ? "Mat · wygrywasz" : "Mat · przegrywasz")
        case .draw(let why):
            switch why {
            case .stalemate: return L.text("Remis · pat")
            case .threefold: return L.text("Remis · powtórzenie pozycji")
            case .fiftyMove: return L.text("Remis · 50 posunięć")
            case .insufficientMaterial: return L.text("Remis · brak materiału do mata")
            }
        }
    }
}

struct StoryModeSetting: View {
    @AppStorage("chronicle.reading.v1") private var bytes = Data()
    var body: some View {
        let log = (try? JSONDecoder().decode(ReadingLog.self, from: bytes)) ?? ReadingLog()
        Picker("Opowieści", selection: Binding(get: { log.mode }, set: { choice in
            var next = log
            next.mode = choice
            if let data = try? JSONEncoder().encode(next) { bytes = data }
        })) {
            Text("Wyłączone").tag(StoryMode.silent)
            Text("Krótko").tag(StoryMode.brief)
            Text("Z kartą").tag(StoryMode.full)
        }
    }
}
