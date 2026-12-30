import SwiftUI
import Combine
import UIKit
@preconcurrency import GameKit
import ChessCore
import DuelKit

/// One room, one active match. Only the match ID crosses from listener callbacks.
@MainActor
final class DuelConnection: NSObject, ObservableObject, GKLocalPlayerListener, GKTurnBasedMatchmakerViewControllerDelegate {
    struct Overlay: Identifiable {
        let id = UUID()
        let controller: UIViewController
    }
    @Published var overlay: Overlay?
    @Published private(set) var record: Duel?
    @Published private(set) var mySeat: Int?
    @Published private(set) var onlineWinner: Side?
    @Published private(set) var ended = false
    @Published private(set) var busy = false
    @Published private(set) var readyToMove = false
    @Published private(set) var notice: String?
    @Published private(set) var activeID: String?
    private var registered = false
    private var startedAuthentication = false
    private var presentAfterAuthentication = false
    private var deferredRefresh = false
    @Published private(set) var deadline: Date?
    private var selectedDays: Int?
    private var selectedChapter = ""
    private var allowed = Set<String>()
    private var ticket = UUID()
    private var live = true

    func lobby(chapter: String, allowed: Set<String>, days: Int) {
        guard activeID == nil, !busy, overlay == nil else { return }
        selectedDays = days > 0 ? days : nil
        self.selectedChapter = chapter
        self.allowed = allowed
        notice = nil
        live = true
        if GKLocalPlayer.local.isAuthenticated { showMatches(); return }
        presentAfterAuthentication = true
        if startedAuthentication {
            notice = "Zaloguj się do Game Center w Ustawieniach i spróbuj ponownie."
            return
        }
        startedAuthentication = true
        notice = "Łączenie z Game Center…"
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, _ in
            Task { @MainActor [weak self] in
                guard let self, self.live else { return }
                if let controller {
                    if self.presentAfterAuthentication { self.overlay = Overlay(controller: controller) }
                } else if GKLocalPlayer.local.isAuthenticated {
                    if self.presentAfterAuthentication {
                        self.overlay = nil
                        try? await Task.sleep(for: .milliseconds(500))
                        if self.live, self.presentAfterAuthentication, self.activeID == nil { self.showMatches() }
                    }
                } else {
                    self.overlay = nil
                    self.clearMatch()
                    self.notice = "Game Center jest niedostępne. Sprawdź konto w Ustawieniach. Możesz grać na jednym telefonie."
                }
            }
        }
    }

    private func showMatches() {
        presentAfterAuthentication = false
        let player = GKLocalPlayer.local
        guard player.isAuthenticated, !player.isMultiplayerGamingRestricted else {
            notice = "Na tym koncie gra wieloosobowa jest niedostępna."
            return
        }
        if !registered { player.register(self); registered = true }
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        // An optional binding also works if a particular SDK imports this as nonfailable.
        let picker: GKTurnBasedMatchmakerViewController? = GKTurnBasedMatchmakerViewController(matchRequest: request)
        guard let picker else { notice = "Nie udało się otworzyć wyboru meczu."; return }
        picker.showExistingMatches = true
        picker.turnBasedMatchmakerDelegate = self
        notice = nil
        overlay = Overlay(controller: picker)
    }

    nonisolated func turnBasedMatchmakerViewControllerWasCancelled(_ viewController: GKTurnBasedMatchmakerViewController) {
        Task { @MainActor [weak self] in self?.overlay = nil }
    }

    nonisolated func turnBasedMatchmakerViewController(_ viewController: GKTurnBasedMatchmakerViewController,
                                                        didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.overlay = nil
            self?.notice = "Game Center nie otworzyło meczu. Spróbuj ponownie."
        }
    }

    nonisolated func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch,
                            didBecomeActive: Bool) {
        let id = match.matchID
        Task { @MainActor [weak self] in self?.receive(id, selected: didBecomeActive) }
    }

    nonisolated func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        let id = match.matchID
        Task { @MainActor [weak self] in self?.receive(id, selected: false) }
    }

    private func receive(_ id: String, selected: Bool) {
        guard live, registered else { return }
        if let activeID {
            guard activeID == id else { return }
            if busy { deferredRefresh = true; return }
        } else {
            guard selected || overlay != nil else {
                notice = "Masz aktualizację meczu. Otwórz listę Game Center."
                return
            }
            overlay = nil
            activeID = id
        }
        reload()
    }

    func reload() { transact(nil) }
    func play(_ move: Move) {
        guard readyToMove else { return }
        transact(move)
    }

    private func transact(_ move: Move?) {
        guard let id = activeID, live, !busy, !ended else { return }
        let key = UUID()
        ticket = key
        readyToMove = false
        busy = true
        notice = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.complete(key) }
            do {
                guard GKLocalPlayer.local.isAuthenticated, !GKLocalPlayer.local.isMultiplayerGamingRestricted
                else { throw ConnectionIssue.account }
                let match = try await GKTurnBasedMatch.load(withID: id)
                let bytes = try await match.loadMatchData()
                guard self.ticket == key, self.live else { return }
                try await self.update(match, data: bytes, move: move, key: key)
            } catch {
                guard self.ticket == key else { return }
                self.readyToMove = false
                if error is DuelIssue {
                    self.notice = "Niezgodny zapis partii. Odśwież lub sprawdź wersję gry na obu telefonach."
                } else if error is ConnectionIssue {
                    self.notice = "Sprawdź konto, zaproszenie i aktualną turę w Game Center."
                } else {
                    self.notice = "Brak potwierdzenia. Odśwież stan meczu przed następnym ruchem."
                }
            }
        }
    }

    private enum ConnectionIssue: Error { case account, participants, turn }
    private func update(_ match: GKTurnBasedMatch, data: Data?, move: Move?, key: UUID) async throws {
        let seats = match.participants
        guard seats.count == 2, match.matchID == activeID,
              let me = seats.firstIndex(where: { $0.player == GKLocalPlayer.local }),
              mySeat == nil || mySeat == me else { throw ConnectionIssue.participants }
        let current = match.currentParticipant.flatMap { p in
            seats.firstIndex(where: { $0 === p || ($0.player != nil && $0.player == p.player) })
        }
        let other = 1 - me
        let done = match.status == .ended
        let now: Duel
        if let data, !data.isEmpty {
            now = try Duel.restore(data, matchID: match.matchID, chapters: allowed,
                                   limit: match.matchDataMaximumSize, previous: record)
        } else {
            guard !done, current == me, (record?.ply ?? 0) == 0,
                  allowed.contains(selectedChapter) else { throw ConnectionIssue.turn }
            now = try Duel(matchID: match.matchID, chapterID: selectedChapter, whiteIndex: me, turnDays: selectedDays)
        }
        mySeat = me
        let changed = record?.ply != now.ply
        record = now
        deadline = now.turnDays == nil ? nil : match.currentParticipant?.timeoutDate
        if done {
            ended = true
            if let won = seats.firstIndex(where: { $0.matchOutcome == .won }) {
                onlineWinner = try now.side(for: won)
            }
            return
        }
        guard seats[me].status != .done else { throw ConnectionIssue.account }
        if seats[other].status == .done {
            guard current == me, [.quit, .lost, .timeExpired].contains(seats[other].matchOutcome)
            else { throw ConnectionIssue.turn }
            let payload = try now.encode(limit: match.matchDataMaximumSize)
            seats[me].matchOutcome = .won
            try await match.endMatchInTurn(withMatch: payload)
            guard ticket == key else { return }
            ended = true
            onlineWinner = try now.side(for: me)
            return
        }
        if let current, now.nextIndex != current { throw ConnectionIssue.turn }
        let canAct = now.canSend(localIndex: me, currentIndex: current, serviceEnded: done)
        guard let move else { readyToMove = canAct; return }
        // Never re-send a move after an ambiguous acknowledgement or a second-device update.
        guard !changed, canAct, GKLocalPlayer.local.isAuthenticated else {
            notice = "Stan meczu się zmienił. Sprawdź pozycję."
            readyToMove = canAct
            return
        }
        let candidate = try now.playing(move, by: me)
        let payload = try candidate.encode(limit: match.matchDataMaximumSize)
        switch candidate.game.status {
        case .ongoing:
            let timeout = candidate.turnDays.map { Double($0 * 86400) } ?? GKTurnTimeoutNone
            try await match.endTurn(withNextParticipants: [seats[other]], turnTimeout: timeout, match: payload)
        case .checkmate(let winner):
            let victor = candidate.index(of: winner)
            seats[victor].matchOutcome = .won
            seats[1-victor].matchOutcome = .lost
            try await match.endMatchInTurn(withMatch: payload)
        case .draw:
            for p in seats { p.matchOutcome = .tied }
            try await match.endMatchInTurn(withMatch: payload)
        }
        guard ticket == key else { return }
        deadline = candidate.turnDays == nil ? nil : seats[other].timeoutDate
        record = candidate
        ended = candidate.game.status != .ongoing
    }

    private func complete(_ key: UUID) {
        guard ticket == key else { return }
        busy = false
        if deferredRefresh {
            deferredRefresh = false
            if !ended { reload() }
        }
    }

    func clearMatch() {
        ticket = UUID()
        activeID = nil
        record = nil
        mySeat = nil
        readyToMove = false
        deadline = nil
        ended = false
        onlineWinner = nil
        busy = false
        deferredRefresh = false
        notice = nil
    }

    func leaveRoom() {
        live = false
        presentAfterAuthentication = false
        overlay = nil
        clearMatch()
        if registered { GKLocalPlayer.local.unregisterListener(self); registered = false }
        if startedAuthentication { GKLocalPlayer.local.authenticateHandler = nil; startedAuthentication = false }
    }
}

struct DuelSystemSheet: UIViewControllerRepresentable {
    let presentation: DuelConnection.Overlay
    func makeUIViewController(context: Context) -> UIViewController { presentation.controller }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
