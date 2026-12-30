import SwiftUI
import ChessCore
import GameFlow
import DuelKit
import ChronicleKit

/// Embedded by StartView when Multiplayer is selected. Stockfish is never a parameter.
struct DuelLauncher: View {
    @State private var open = false
    var body: some View {
        VStack(spacing: 14) {
            Text("Na jednym iPhonie lub przez Game Center")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Royal.quiet)
            Button { open = true } label: { Label("Pojedynek", systemImage: "person.2.fill") }
                .buttonStyle(RoyalButton())
        }
        .fullScreenCover(isPresented: $open) { DuelRoom() }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-duelLocal") { open = true } }
        #endif
    }
}

private struct PromotionRequest: Identifiable {
    let id = UUID()
    let candidates: [Move]
    let ply: Int
    let matchID: String
}

private struct DuelRoom: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var connection = DuelConnection()
    @State private var catalog: Chronicle?
    @State private var issue: String?
    @AppStorage("showOpponentMoves") private var showOpponentMoves = false
    @AppStorage("activeChapterID") private var chapterID = "grunwald-1410"
    @State private var local: SharedTable?
    @State private var clock = MatchClock()
    @AppStorage("duel.days") private var days = 0
    @AppStorage(SoundSettings.enabledKey) private var soundEnabled = true
    @AppStorage("duel.rotate") private var rotate = true
    @State private var selected: Square?
    @State private var preview: OpponentPreview?
    @State private var promotion: PromotionRequest?
    @State private var replaceLocal = false
    @State private var saved: SavedMatch?
    @State private var saveNotice: String?
    @AppStorage("startIn2D") private var startIn2D = false
    @State private var reader: Side = .white
    @AppStorage("chronicle.reading.v1") private var readingBytes = Data()

    private var reading: ReadingLog {
        (try? JSONDecoder().decode(ReadingLog.self, from: readingBytes)) ?? ReadingLog()
    }
    private var duel: Duel? { local?.duel ?? connection.record }
    private var inMatch: Bool { local != nil || connection.activeID != nil }
    private var online: Bool { local == nil }
    private var busy: Bool { online && connection.busy }
    private var finished: Bool {
        guard let duel else { return false }
        return online ? connection.ended : (clock.flagged != nil || duel.game.status != .ongoing)
    }
    private var viewpoint: Side {
        if let local { return local.orientation }
        if let d = duel, let seat = connection.mySeat, let side = try? d.side(for: seat) { return side }
        return .white
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let catalog {
                        if let duel, let chapter = catalog.chapter(duel.chapterID) {
                            table(duel, chapter)
                        } else if connection.activeID != nil {
                            if !connection.busy {
                                Button("Odśwież partię") { connection.reload() }.buttonStyle(RoyalButton())
                            }
                        } else {
                            lobby(catalog)
                        }
                    } else if issue == nil { ProgressView() }
                    if busy { ProgressView("Synchronizacja partii…") }
                    if let issue { Text(verbatim: L.text(issue)).foregroundStyle(Royal.brass) }
                    if online, let message = connection.notice {
                        Text(verbatim: L.text(message)).font(.callout).foregroundStyle(Royal.brass)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 24)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let duel, !finished, local?.waitingForHandoff != true {
                    HStack {
                        if !online, clock.enabled { ClockPanel(clock: clock, side: .white) }
                        VStack(alignment: .leading) {
                            Text(verbatim: status(duel)).font(.headline).accessibilityAddTraits(.updatesFrequently)
                            if online, let end = connection.deadline {
                                Text(end, style: .relative).font(.caption.monospacedDigit())
                            }
                        }.minimumScaleFactor(0.75)
                        Spacer()
                        if !online, clock.enabled { ClockPanel(clock: clock, side: .black) }
                        if online {
                            Button("Odśwież") { connection.reload() }.disabled(busy).frame(minHeight: 44)
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 6).background(Royal.night)
                }
            }
            .background(Royal.night.ignoresSafeArea())
            .navigationTitle(inMatch ? (online ? "Game Center" : "Dwóch graczy") : "Multiplayer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(inMatch ? "Wróć" : "Zamknij") {
                        if inMatch { back() }
                        else { connection.leaveRoom(); dismiss() }
                    }.disabled(busy)
                }
                if inMatch {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Toggle("start.sound", isOn: $soundEnabled)
                            Toggle("Ruchy przeciwnika", isOn: $showOpponentMoves)
                        } label: { Label("Ustawienia", systemImage: "slider.horizontal.3") }
                    }
                }
                if let duel, let chapter = catalog?.chapter(duel.chapterID), duel.ply > 0, local?.waitingForHandoff != true {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: (!online && clock.enabled) ? localPGN(duel, chapter) : duel.pgn(event: "\(chapter.place) \(chapter.year)",
                                                serviceWinner: online ? connection.onlineWinner : nil)) {
                            Label("Udostępnij PGN", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        .foregroundStyle(Royal.parchment)
        .tint(Royal.brass)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .confirmationDialog("Zastąpić poprzednią partię na jednym iPhonie?",
                            isPresented: $replaceLocal, titleVisibility: .visible) {
            Button("Rozpocznij nową partię", role: .destructive) { beginLocal(chapterID) }
            Button("Anuluj", role: .cancel) {}
        }
        .sheet(item: $connection.overlay) { item in
            DuelSystemSheet(presentation: item).interactiveDismissDisabled()
        }
        .sheet(item: $promotion) { request in
            PromotionView { kind in
                promotion = nil
                guard request.ply == duel?.ply, request.matchID == duel?.matchID,
                      let move = request.candidates.first(where: { $0.promotion == kind }) else { return }
                play(move)
            }
            .preferredColorScheme(.light).presentationDetents([.medium])
        }
        .task {
            do {
                let content = try await Task.detached(priority: .userInitiated) { try L.book() }.value
                guard !Task.isCancelled else { return }
                catalog = content
                refreshLocal()
                if content.chapter(chapterID) == nil { chapterID = "grunwald-1410" }
                #if DEBUG
                await debugLocal(content)
                #endif
            } catch { issue = "Nie udało się odczytać rozdziałów. Sprawdź zasoby Kroniki." }
        }
        .task(id: clock.deadline) {
            if await clock.waitForFlag() {
                checkpoint()
                #if DEBUG
                if let duel { print("START local clock result=\(clock.annotated(duel.game).resultMarker)") }
                #endif
            }
        }
        .onChange(of: phase) { _, value in
            if value != .active { preview = nil; checkpoint() }
            if value == .active, online, inMatch, !finished { connection.reload() }
        }
        .onChange(of: showOpponentMoves) { _, enabled in if !enabled { preview = nil } }
        .onChange(of: busy) { _, syncing in if syncing { preview = nil } }
        .onChange(of: duel?.matchID) { _, _ in preview = nil; selected = nil; promotion = nil }
        .onChange(of: duel?.ply) { _, _ in preview = nil; selected = nil; promotion = nil }
        .onChange(of: finished) { _, ended in
            if ended {
                preview = nil
                selected = nil
                promotion = nil
                reader = online ? viewpoint : .white
                if let id = duel?.chapterID {
                    var r = reading
                    r.completed.insert(id)
                    if let bytes = try? JSONEncoder().encode(r) { readingBytes = bytes }
                }
            }
        }
    }

    @ViewBuilder private func lobby(_ content: Chronicle) -> some View {
        if let chapter = content.chapter(chapterID) {
            VStack(spacing: 12) {
                Text("EPOKA I ARMIE").font(.caption.weight(.bold)).tracking(2.5).foregroundStyle(Royal.brass)
                Menu {
                    ForEach(content.eras) { era in
                        Section(era.title) {
                            ForEach(content.chapters.filter { $0.eraID == era.id }) { row in
                                Button("\(row.place) · \(String(row.year))") { chapterID = row.id }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text("\(chapter.place) · \(String(chapter.year))").font(.system(.title,design:.serif))
                        Image(systemName: "chevron.down")
                    }.frame(minHeight: 44)
                }
                RoyalCover(chapterID: chapter.id)
                    .frame(maxWidth: .infinity).frame(height: 148)
                    .clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                Text(verbatim: chapter.ruler).font(.headline)
                Text(verbatim: chapter.white.name + "  /  " + chapter.black.name)
                    .font(.callout).foregroundStyle(Royal.quiet)
                if reading.mode != .silent {
                    Text(verbatim: chapter.prologue).font(.callout).multilineTextAlignment(.center)
                }
            }.multilineTextAlignment(.center).padding(18).frame(maxWidth:.infinity)
                .background(Royal.panel, in: RoundedRectangle(cornerRadius: 16))
            ArenaViewPicker(startIn2D: $startIn2D)
            if let saveNotice { Text(verbatim: L.text(saveNotice)).font(.footnote) }
            if let saved {
                Button {
                    do {
                        connection.leaveRoom()
                        clock = MatchClock(state: saved.clock)
                        local = try SharedTable(restoring: saved.game, id: saved.info.id.uuidString,
                                                chapterID: saved.info.chapterID, rotate: saved.info.rotate,
                                                handoff: saved.handoff)
                    } catch { issue = "Nie udało się wznowić partii lokalnej." }
                } label: {
                    Label(L.text("Wznów") + " · " + (content.chapter(saved.info.chapterID)?.place ?? saved.info.chapterID),
                          systemImage: "play.fill")
                }.buttonStyle(RoyalButton())
            }
            TimeControlMenu()
            Toggle("Obracaj planszę przy przekazaniu", isOn: $rotate)
                .font(.subheadline).tint(Royal.brass)
            Button {
                if saved != nil || saveNotice != nil { replaceLocal = true }
                else { beginLocal(chapterID) }
            } label: {
                Label("Na jednym iPhonie", systemImage:"iphone")
            }.buttonStyle(RoyalButton())
            Divider()
            Text("Game Center · czas na ruch").font(.subheadline)
            Picker("Czas na ruch online", selection: $days) {
                Text("Bez limitu").tag(0)
                Text("1 dzień").tag(1)
                Text("3 dni").tag(3)
                Text("7 dni").tag(7)
            }.pickerStyle(.segmented)
            Button {
                connection.lobby(chapter: chapterID, allowed: Set(content.chapters.map(\.id)), days: days)
            } label: {
                Label("Graj online lub wznów", systemImage: "person.2.fill")
                    .font(.headline).frame(maxWidth:.infinity,minHeight:50)
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(Royal.brass.opacity(0.7)))
            }
            Text("Game Center · dwa iPhone’y. W nowej partii rozpoczynasz białymi. Zaproszenie zostanie wysłane po pierwszym ruchu. Przy wznowieniu obowiązuje rozdział zapisany w meczu.")
                .font(.footnote).foregroundStyle(Royal.quiet)
        }
    }

    @ViewBuilder private func table(_ d: Duel, _ c: Chapter) -> some View {
        let turn = d.game.position.sideToMove
        let canTap = !finished && !busy && (online ? connection.readyToMove : local?.waitingForHandoff == false)
        Text(verbatim: "\(c.place) · \(c.year)").font(.system(.title2, design:.serif)).foregroundStyle(Royal.brass)
        let handoff = local?.waitingForHandoff == true
        army(c, viewpoint.opposite)
        DuelSurface(duel: d, chapter: c, orientation: viewpoint, player: online ? viewpoint : nil, selected: selected,
                    preview: canTap ? preview : nil, playable: canTap, handoff: handoff,
                    recipient: color(turn) + " · " + c.army(turn).name,
                    startIn2D: startIn2D, reveal: { updateLocal { $0.handOver() } },
                    tap: { square in tap(square, in: d) })
            .environment(clock)
            .id(d.matchID)
        if !handoff {
            army(c, viewpoint)
            if finished { Text(verbatim: status(d)).font(.headline).accessibilityAddTraits(.updatesFrequently) }
            if canTap, let preview {
                OpponentCaption(preview: preview)
            } else if let last = d.game.moves.last {
                Text(verbatim: L.text("royal.last") + " · " + last.uci).font(.caption.monospaced()).foregroundStyle(Royal.quiet)
            }
            if finished {
                if online { Button("Wróć do pojedynków") { back() }.buttonStyle(RoyalButton()) }
                else { Button("Rewanż · zamieńcie strony") { beginLocal(c.id) }.buttonStyle(RoyalButton()) }
                if reading.mode != .silent {
                    DisclosureGroup("W historii") {
                        VStack(alignment:.leading,spacing:12) {
                            Text(verbatim:c.epilogue)
                            if reading.mode == .full, d.game.status != .ongoing {
                                if !online {
                                    Picker("Perspektywa",selection:$reader) {
                                        Text("Białe").tag(Side.white)
                                        Text("Czarne").tag(Side.black)
                                    }.pickerStyle(.segmented)
                                }
                                if let result = c.afterGame(d.game,human:online ? viewpoint : reader,
                                                            mode:.full, read:reading.read), let card = result.card {
                                    if let note = result.note {
                                        Text(verbatim: L.text("Z partii") + " · " + note.label).font(.caption.bold()).foregroundStyle(Royal.brass)
                                    }
                                    Text(verbatim: card.title).font(.headline)
                                    Text(verbatim: card.body)
                                    links(card.refs)
                                }
                            }
                            links(c.refs)
                        }.padding(.vertical, 12)
                    }
                }
            } else if online {
                Text("Możesz wrócić do menu i wznowić mecz później w Game Center.")
                    .font(.footnote).foregroundStyle(Royal.quiet)
            }
        }
    }

    private func links(_ ids: [String]) -> some View {
        ForEach(catalog?.references(ids) ?? []) { ref in
            Link(destination: ref.url) { Text(verbatim: ref.title).font(.footnote) }
        }
    }
    private func army(_ c: Chapter, _ side: Side) -> some View {
        HStack {
            TacticalGlyph(piece: Piece(kind: .pawn, side: side))
                .frame(width: 20, height: 20).accessibilityHidden(true)
                .padding(1).background(Royal.uniform(side), in: Circle())
            Text(verbatim: color(side) + " · " + c.army(side).name)
                .font(.subheadline.weight(.medium))
            Spacer()
        }
    }
    private func status(_ d: Duel) -> String {
        if !online, let flagged = clock.flagged {
            if clock.annotated(d.game).resultMarker == "1/2-1/2" { return L.text("Remis na czas · brak materiału do mata") }
            return L.text(flagged == .white ? "Czarne wygrywają na czas" : "Białe wygrywają na czas")
        }
        if busy { return L.text("Sprawdzam pozycję…") }
        if finished, let winner = connection.onlineWinner, online { return L.text(winner == .white ? "Wygrywają białe" : "Wygrywają czarne") }
        switch d.game.status {
        case .checkmate(let winner): return L.text(winner == .white ? "Mat · wygrywają białe" : "Mat · wygrywają czarne")
        case .draw(let why):
            switch why {
            case .stalemate: return L.text("Remis · pat")
            case .threefold: return L.text("Remis · powtórzenie pozycji")
            case .fiftyMove: return L.text("Remis · 50 posunięć")
            case .insufficientMaterial: return L.text("Remis · brak materiału do mata")
            }
        case .ongoing:
            if finished { return L.text("Mecz zakończony w Game Center") }
            if online && connection.notice != nil { return L.text("Sprawdź stan partii") }
            let who = online ? L.text(connection.readyToMove ? "Twój ruch" : "Czekasz na rywala") :
                L.text("Ruch") + " · " + color(d.game.position.sideToMove)
            return who + (d.game.position.isInCheck ? " · " + L.text("szach") : "")
        }
    }
    private func color(_ side: Side) -> String { L.text(side == .white ? "Białe" : "Czarne") }
    private func refreshLocal() {
        let result = SessionStore.shared.read(.local) { catalog?.chapter($0.chapterID) != nil }
        saved = result.match
        saveNotice = result.warning
    }

    private func localPGN(_ duel: Duel, _ chapter: Chapter) -> String {
        var game = clock.annotated(duel.game)
        game.tags["Event"] = "\(chapter.place) \(chapter.year)"
        game.tags["White"] = color(.white)
        game.tags["Black"] = color(.black)
        return game.pgn
    }

    private func checkpoint() {
        guard let local, clock.enabled, local.duel.game.status == .ongoing else { return }
        clock.pause()
        do { try persist(local) } catch { issue = "Nie udało się zapisać czasu." }
    }

    private func persist(_ table: SharedTable, state: ClockState? = nil) throws {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-duelLocal") { return }
        #endif
        guard let id = UUID(uuidString: table.duel.matchID) else { throw DuelIssue.wrongMatch }
        let info = SessionInfo(id: id, chapterID: table.duel.chapterID, rotate: table.rotate)
        try SessionStore.shared.save(clock.annotated(table.duel.game), info: info, handoff: table.waitingForHandoff,
                                     clock: state ?? (clock.enabled ? clock.state : nil))
    }

    private func updateLocal(_ change: (inout SharedTable) throws -> Void) {
        guard var table = local else { return }
        do {
            let before = table.duel
            try change(&table)
            if table.duel.ply > before.ply {
                try clock.commit(before.game.position.sideToMove) { try persist(table, state: $0) }
            } else {
                try persist(table)
            }
            local = table
            issue = nil
        } catch {
            if clock.flagged != nil { checkpoint() }
            else { issue = "Nie udało się zatwierdzić ruchu. Sprawdź wolne miejsce i spróbuj ponownie." }
        }
    }

    private func beginLocal(_ id: String) {
        connection.leaveRoom()
        issue = nil
        preview = nil
        selected = nil
        promotion = nil
        do {
            let table = try SharedTable(chapterID: id, rotate: rotate)
            let control = local == nil ? TimeControlMenu.selected : clock.control
            let nextClock = MatchClock(state: ClockState(control))
            let previous = clock
            clock = nextClock
            do { try persist(table) } catch { clock = previous; throw error }
            local = table
        }
        catch { issue = "Nie udało się rozpocząć partii." }
    }
    #if DEBUG
    /// Dev only: `-duelLocal [-chapterID id] [-duelRotate 0] [-duelMoves e2e4,e7e5] [-duelReveal]`
    /// opens a one-phone table so the handoff and chapter models can be checked in the simulator.
    private func debugLocal(_ content: Chronicle) async {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-duelLocal") else { return }
        func value(_ key: String) -> String? {
            args.firstIndex(of: key).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        }
        if let id = value("-chapterID"), content.chapter(id) != nil { chapterID = id }
        rotate = value("-duelRotate") != "0"
        beginLocal(chapterID)
        try? await Task.sleep(for: .seconds(14))
        for uci in (value("-duelMoves") ?? "").split(separator: ",") {
            guard let move = Move(uci: String(uci)) else { continue }
            if local?.waitingForHandoff == true {
                updateLocal { $0.handOver() }
                try? await Task.sleep(for: .milliseconds(150))
            }
            play(move)
            try? await Task.sleep(for: .seconds(6))
        }
        if args.contains("-duelReveal"), local?.waitingForHandoff == true {
            updateLocal { $0.handOver() }
            try? await Task.sleep(for: .seconds(3))
        }
        SimulatorPreview.ready()
    }
    #endif

    private func back() {
        checkpoint()
        clock = MatchClock()
        preview = nil
        selected = nil
        promotion = nil
        local = nil
        refreshLocal()
        connection.leaveRoom()
        issue = nil
    }
    private func tap(_ square: Square, in d: Duel) {
        guard !busy, !finished, promotion == nil, d.matchID == duel?.matchID, d.ply == duel?.ply,
              (online ? connection.readyToMove : local?.waitingForHandoff == false) else { return }
        let pos = d.game.position
        if let from = selected {
            let options = pos.legalMoves().filter { $0.from == from && $0.to == square }
            if options.count > 1 {
                promotion = PromotionRequest(candidates: options, ply: d.ply, matchID: d.matchID)
                return
            }
            if let one = options.first { play(one); return }
        }
        preview = OpponentPreview(game: d.game, inspecting: square,
                                  enabled: showOpponentMoves, replacing: preview)
        selected = pos[square]?.side == pos.sideToMove && selected != square ? square : nil
    }
    private func play(_ move: Move) {
        preview = nil
        selected = nil
        if online { connection.play(move) }
        else { updateLocal { try $0.play(move) } }
    }
}

private struct DuelGrid: View {
    let position: Position
    let orientation: Side
    let selected: Square?
    let preview: OpponentPreview?
    let last: Move?
    let playable: Bool
    let action: (Square) -> Void

    var body: some View {
        let targets = Set(position.legalMoves().filter { $0.from == selected }.map(\.to))
        GeometryReader { geo in
            let cell = geo.size.width/8
            VStack(spacing:0) {
                ForEach(0..<8, id:\.self) { r in
                    HStack(spacing:0) {
                        ForEach(0..<8, id:\.self) { col in
                            if let sq = BoardLayout.square(column:col,row:r,human:orientation) {
                                tile(sq, cell:cell, target:targets.contains(sq), row:r, col:col)
                            }
                        }
                    }
                }
            }
        }
        .aspectRatio(1,contentMode:.fit)
        .overlay(Rectangle().strokeBorder(Royal.brass.opacity(0.8)).allowsHitTesting(false))
        .disabled(!playable)
    }

    private func tile(_ s: Square, cell: CGFloat, target: Bool, row: Int, col: Int) -> some View {
        let dark = (s.file+s.rank).isMultiple(of:2)
        let piece = position[s]
        let label = piece.map { L.text($0.side == .white ? "Białe" : "Czarne") + " " + PieceNames.label(for:$0) } ?? L.text("puste")
        return Button { action(s) } label: {
            ZStack {
                dark ? Color(red:0.25,green:0.36,blue:0.36) : Color(red:0.87,green:0.82,blue:0.71)
                if selected == s { Color.orange.opacity(0.64) }
                else if last?.from == s || last?.to == s { Color.yellow.opacity(0.32) }
                if let piece { TacticalGlyph(piece:piece).padding(cell*0.06) }
                if let preview {
                    OpponentOverlay(preview: preview, square: s, cell: cell).allowsHitTesting(false)
                }
                if target, let from = selected {
                    if BoardLayout.isCapture(from:from,to:s,position:position) {
                        Circle().strokeBorder(Color.red.opacity(0.8),lineWidth:cell*0.075)
                    } else { Circle().fill(Royal.night.opacity(0.55)).frame(width:cell*0.32,height:cell*0.32) }
                }
            }.frame(width:cell,height:cell)
             .overlay(alignment:.topLeading) {
                 if col == 0 { Text(verbatim:String(s.rank+1)).padding(1) }
             }
             .overlay(alignment:.bottomTrailing) {
                 if row == 7 { Text(verbatim:String(s.algebraic.prefix(1))).padding(1) }
             }
             .font(.system(size:max(8,cell*0.21),weight:.semibold))
             .foregroundStyle(dark ? Royal.parchment : Royal.night)
             .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim:s.algebraic+" · "+label+(target ? " · " + L.text("możliwy ruch") : "")))
        .accessibilityValue(Text(verbatim: preview?.markerName(on: s) ?? ""))
        .accessibilityAddTraits(selected == s || preview?.origin == s ? .isSelected : [])
    }
}


private struct DuelSurface: View {
    private struct Input: Equatable {
        let moves: [Move]
        let orientation: Side
        let selected: Square?
        let preview: OpponentPreview?
        let playable: Bool
        let handoff: Bool
    }

    let duel: Duel
    let chapter: Chapter
    let orientation: Side
    let player: Side?
    let selected: Square?
    let preview: OpponentPreview?
    let playable: Bool
    let handoff: Bool
    let recipient: String
    let reveal: () -> Void
    let tap: (Square) -> Void
    @Environment(MatchClock.self) private var clock
    @Environment(\.scenePhase) private var phase
    @State private var display: ConfirmedBoard
    @State private var cinema = CinematicDirector()
    @State private var sound = SoundBoard()
    @AppStorage("pieceNamesEnabled") private var pieceNamesEnabled = true
    @State private var inspected: Piece?
    @State private var inspection = UUID()
    @State private var flatPosition: Position?
    @State private var tactical: Bool
    @State private var load3D: Bool
    @State private var recenter = 0

    init(duel: Duel, chapter: Chapter, orientation: Side, player: Side?, selected: Square?,
         preview: OpponentPreview?, playable: Bool, handoff: Bool, recipient: String,
         startIn2D: Bool, reveal: @escaping () -> Void, tap: @escaping (Square) -> Void) {
        _tactical = State(initialValue: startIn2D)
        _load3D = State(initialValue: !startIn2D)
        self.duel = duel
        self.chapter = chapter
        self.orientation = orientation
        self.player = player
        self.selected = selected
        self.preview = preview
        self.playable = playable
        self.handoff = handoff
        self.recipient = recipient
        self.reveal = reveal
        self.tap = tap
        _display = State(initialValue: ConfirmedBoard(game: duel.game, human: orientation))
    }

    private var input: Input {
        Input(moves: duel.game.moves, orientation: orientation, selected: selected,
              preview: preview, playable: playable, handoff: handoff)
    }

    private var caughtUp: Bool {
        display.failed || (display.ready && !display.animating && display.game.moves.count == duel.ply)
    }

    private var cover: Bool { handoff && (!display.ready || tactical || caughtUp) }
    private var closeBoard: Bool {
        !tactical && !display.failed && BoardView.playerLook(for: chapter.id) == .oversized
    }

    var body: some View {
        VStack(spacing: 8) {
            if !display.failed {
                HStack {
                    if !tactical, !handoff, caughtUp, pieceNamesEnabled, let inspected {
                        HStack(spacing: 5) {
                            TacticalGlyph(piece: inspected).frame(width: 30, height: 30).accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(PieceNames.label(for: inspected)).font(.subheadline.bold())
                                if let figure = FigureInfo.lookup(piece: inspected, chapterID: chapter.id) {
                                    Text(figure.name).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                                }
                            }
                        }
                    } else if !tactical {
                        Text("Przytrzymaj, aby zobaczyć panoramę")
                            .foregroundStyle(Royal.quiet).font(.caption)
                    }
                    Spacer()
                    if !tactical {
                        ArenaCameraMenu(recenter: $recenter)
                            .disabled(!caughtUp || cinema.isControllingCamera)
                    }
                    Button(tactical ? "3D" : "2D") {
                        if !load3D {
                            display.stop()
                            load3D = true
                        }
                        tactical.toggle()
                    }
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(handoff || (cinema.playback == nil && (!caughtUp || cinema.isControllingCamera)))
            } else {
                Text("Scena 3D niedostępna · widok 2D").font(.caption)
            }
            Color.clear.aspectRatio(closeBoard ? 1 / CGFloat(OversizedPiece.castlingFrame) : 0.90, contentMode: .fit)
                .overlay {
                    ZStack {
                        if load3D && !display.failed {
                            BoardView(vm: display, cinematic: cinema, sound: sound, tactical: $tactical,
                                      recenter: recenter, chapter: chapter,
                                      onFailure: { display.fail() },
                                      onTap: { square in
                                          guard caughtUp, !handoff else { return }
                                          if pieceNamesEnabled {
                                              inspected = square.flatMap { duel.game.position[$0] }
                                              inspection = UUID()
                                          }
                                          guard let square, playable else { return }
                                          tap(square)
                                      }, onReady: {
                                          sound.startGame(display.game, chapterID: chapter.id, player: player)
                                          display.enable()
                                      })
                                .opacity(tactical || cover ? 0 : 1)
                                .allowsHitTesting(!tactical && !cover)
                                .accessibilityHidden(tactical || cover)
                                .overlay(alignment: .topTrailing) {
                                    if !tactical && !cover { SkipMotionButton(cinematic: cinema) }
                                }
                        }
                        if tactical || display.failed {
                            Royal.night
                            DuelGrid(position: duel.game.position, orientation: orientation,
                                     selected: selected, preview: preview, last: duel.game.moves.last,
                                     playable: playable && caughtUp, action: tap)
                                .accessibilityHidden(cover)
                        }
                        if cover {
                            Royal.night
                            VStack(spacing: 18) {
                                Image(systemName: "iphone.gen3").font(.largeTitle).accessibilityHidden(true)
                                Text("Przekaż telefon").font(.title2)
                                Text(verbatim: recipient).multilineTextAlignment(.center)
                                Button("Pokaż planszę", action: reveal).buttonStyle(RoyalButton())
                                    .disabled(!caughtUp)
                            }.padding(16)
                        }
                    }
                }
                .clipped()
                .padding(.horizontal, closeBoard || tactical || display.failed ? -12 : 0)
        }
        .modifier(BoardAudio(sound: sound))
        .task(id: inspection) {
            guard inspected != nil else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            inspected = nil
        }
        .onChange(of: duel.ply) { inspected = nil }
        .onChange(of: !load3D || display.failed, initial: true) { _, flat in
            flatPosition = flat ? duel.game.position : nil
            if flat {
                sound.startGame(duel.game, chapterID: chapter.id, player: player)
                if !display.failed { display.enable() }
            }
        }
        .onChange(of: selected) { _, square in sound.select(square, game: duel.game) }
        .onChange(of: input, initial: true) { previous, snapshot in
            // Without a 3D renderer the grid displays the confirmed position directly.
            if let before = flatPosition, previous.moves != snapshot.moves {
                if snapshot.moves.count == previous.moves.count + 1, snapshot.moves.starts(with: previous.moves) {
                    sound.instant(duel.game, before: before)
                }
                flatPosition = duel.game.position
            }
            display.receive(duel.game, human: snapshot.orientation, selected: snapshot.selected,
                            preview: snapshot.preview, playable: snapshot.playable, handoff: snapshot.handoff)
        }
        .onChange(of: caughtUp && playable && !handoff && phase == .active ? duel.ply : nil,
                  initial: true) { _, readyPly in
            if readyPly != nil { clock.start(duel.game.position.sideToMove) }
            else { clock.pause() }
        }
        .onDisappear { display.stop() }
    }
}
