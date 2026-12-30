import ChessCore
import ChronicleKit
import SwiftUI

/// Reading and puzzles without starting a match. Everything is local and offline;
/// source links open only when the reader taps them.
struct LibraryView: View {
    enum Tab: Hashable, Identifiable { case chapters, paths, puzzles; var id: Self { self } }
    let book: Chronicle
    @State var tab: Tab = .chapters
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chronicle.reading.v1") private var stored = Data()
    @State private var debugPuzzle: String?
    private var log: ReadingLog { ReadingStore.decode(stored) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Kronika", selection: $tab) {
                        Text("Rozdziały").tag(Tab.chapters)
                        Text("Ścieżki").tag(Tab.paths)
                        Text("Zadania").tag(Tab.puzzles)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                switch tab {
                case .chapters: chapters
                case .paths: paths
                case .puzzles: puzzles
                }
            }
            .scrollContentBackground(.hidden)
            .background(Royal.night.ignoresSafeArea())
            .navigationTitle("Kronika")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Zamknij") { dismiss() } } }
            .navigationDestination(item: $debugPuzzle) { id in
                if let chapter = book.chapter(id) { PuzzleScreen(chapter: chapter) }
            }
        }
        #if DEBUG
        .onAppear {
            // Dev only: `-openLibrary puzzles -openPuzzle <chapterID> [-puzzleMoves a7a8q,...]`.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-openPuzzle"), i + 1 < args.count { debugPuzzle = args[i + 1] }
        }
        #endif
        .preferredColorScheme(.dark)
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
    }

    @ViewBuilder private var chapters: some View {
        ForEach(book.eras) { era in
            Section(era.title) {
                ForEach(book.chapters.filter { $0.eraID == era.id }) { chapter in
                    NavigationLink {
                        ChapterReader(chapter: chapter, game: nil, side: .white, embedded: true)
                    } label: {
                        row(title: "\(chapter.place) · \(chapter.year)", detail: chapter.ruler + " · " + chapter.hook,
                            count: chapter.cards.filter { log.read.contains($0.id) }.count, of: chapter.cards.count)
                    }
                }
            }
        }
    }

    @ViewBuilder private var paths: some View {
        ForEach(book.paths) { path in
            NavigationLink {
                PathReader(book: book, path: path)
            } label: {
                row(title: path.title, detail: path.lead, count: log.progress(of: path), of: path.cards.count)
            }
        }
    }

    @ViewBuilder private var puzzles: some View {
        ForEach(book.chapters) { chapter in
            NavigationLink {
                PuzzleScreen(chapter: chapter)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: chapter.puzzle.name).font(.system(.headline, design: .serif))
                        Text(verbatim: "\(chapter.place) · \(chapter.year) · \(L.text("mat w")) \(chapter.puzzle.mateIn) · "
                             + L.text(chapter.puzzle.fen.contains(" w ") ? "Grają białe" : "Grają czarne"))
                            .font(.caption).foregroundStyle(Royal.quiet)
                    }
                    Spacer()
                    if log.solved.contains(chapter.id) {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Royal.brass)
                            .accessibilityLabel("Rozwiązane")
                    }
                }
            }
        }
    }

    private func row(title: String, detail: String, count: Int, of total: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: title).font(.system(.headline, design: .serif))
                Spacer()
                Text(verbatim: "\(count)/\(total)").font(.caption.monospacedDigit()).foregroundStyle(Royal.brass)
                    .accessibilityLabel(Text(verbatim: L.text("Przeczytane") + " \(count)/\(total)"))
            }
            Text(verbatim: detail).font(.caption).foregroundStyle(Royal.quiet).lineLimit(2)
        }
        .padding(.vertical, 3)
    }
}

/// One place to read and write the shared log, so every screen keeps the same format.
enum ReadingStore {
    static func decode(_ data: Data) -> ReadingLog {
        (try? JSONDecoder().decode(ReadingLog.self, from: data)) ?? ReadingLog()
    }
    static func update(_ data: inout Data, _ change: (inout ReadingLog) -> Void) {
        var log = decode(data)
        change(&log)
        if let bytes = try? JSONEncoder().encode(log) { data = bytes }
    }
}

/// A button the reader presses; showing the card on screen never marks it.
struct MarkReadButton: View {
    let cardID: String
    @AppStorage("chronicle.reading.v1") private var stored = Data()
    var body: some View {
        let done = ReadingStore.decode(stored).read.contains(cardID)
        Button {
            ReadingStore.update(&stored) { $0.markRead(cardID) }
        } label: {
            Label(done ? "Przeczytane" : "Oznacz jako przeczytane",
                  systemImage: done ? "checkmark.circle.fill" : "circle")
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Royal.brass)
        .disabled(done)
    }
}

/// Reads a path card by card, across eras, and remembers the place.
struct PathReader: View {
    let book: Chronicle
    let path: ReadingPath
    @AppStorage("chronicle.reading.v1") private var stored = Data()
    @State private var index: Int?

    var body: some View {
        let current = index ?? ReadingStore.decode(stored).resumeIndex(in: path)
        let id = path.cards[current]
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: path.lead).font(.callout).foregroundStyle(Royal.quiet)
                Text(verbatim: L.text("Karta") + " \(current + 1)/\(path.cards.count)")
                    .font(.caption.bold()).tracking(1.5).foregroundStyle(Royal.brass)
                if let card = book.card(id), let chapter = book.chapter(owning: id) {
                    Text(verbatim: "\(chapter.place) · \(chapter.year) · \(card.when)")
                        .font(.caption).foregroundStyle(Royal.quiet)
                    Text(verbatim: card.title).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(verbatim: card.kind).font(.caption.weight(.semibold)).foregroundStyle(Royal.brass)
                    Text(verbatim: card.body)
                    SourceLinks(refs: book.references(card.refs))
                    MarkReadButton(cardID: id)
                }
                HStack {
                    Button { go(current - 1) } label: { Label("Poprzednia", systemImage: "chevron.left") }
                        .disabled(current == 0)
                    Spacer()
                    Button { go(current + 1) } label: { Label("Następna", systemImage: "chevron.right") }
                        .disabled(current + 1 >= path.cards.count)
                }
                .frame(minHeight: 44)
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .background(Royal.night.ignoresSafeArea())
        .navigationTitle(path.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { go(current) }
    }

    private func go(_ next: Int) {
        guard path.cards.indices.contains(next) else { return }
        index = next
        ReadingStore.update(&stored) { $0.open(path, at: next) }
    }
}

struct SourceLinks: View {
    let refs: [Reference]
    var body: some View {
        if !refs.isEmpty {
            DisclosureGroup("Źródła") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(refs) { ref in
                        Link(destination: ref.url) {
                            Text(verbatim: ref.publisher + " · " + ref.title).font(.footnote)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Text("Link otwiera stronę w przeglądarce. Tekst karty działa bez internetu.")
                        .font(.caption2).foregroundStyle(Royal.quiet)
                }
                .padding(.top, 6)
            }
            .font(.subheadline)
        }
    }
}
