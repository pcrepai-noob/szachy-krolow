extension Chronicle {
    /// Localize the validated catalogue for presentation. Identifiers, chess
    /// positions, solutions, historical names and citations stay unchanged.
    public func localized(_ language: String, text: (String) -> String) -> Self {
        guard language != locale else { return self }

        func army(_ a: Army) -> Army {
            Army(id: a.id, name: text(a.name), role: text(a.role))
        }
        func card(_ c: StoryCard) -> StoryCard {
            StoryCard(id: c.id, when: text(c.when), title: text(c.title), kind: text(c.kind),
                      link: c.link, body: text(c.body), triggers: c.triggers, refs: c.refs)
        }
        func chapter(_ c: Chapter) -> Chapter {
            let r = c.reflection
            let p = c.puzzle
            return Chapter(id: c.id, eraID: c.eraID, place: text(c.place), date: text(c.date),
                           ruler: c.ruler, title: text(c.title), year: c.year,
                           white: army(c.white), black: army(c.black), hook: text(c.hook),
                           prologue: text(c.prologue), epilogue: text(c.epilogue), nextLine: text(c.nextLine),
                           refs: c.refs, themes3D: c.themes3D, cards: c.cards.map(card),
                           reflection: Reflection(question: text(r.question), answer: text(r.answer), refs: r.refs),
                           puzzle: Problem(name: text(p.name), cardID: p.cardID, fen: p.fen, hint: text(p.hint),
                                           why: text(p.why), mateIn: p.mateIn, lines: p.lines))
        }
        return Self(schemaVersion: schemaVersion, revision: revision, locale: language,
                    eras: eras.map { Era(id: $0.id, title: text($0.title), blurb: text($0.blurb), accent: $0.accent) },
                    chapters: chapters.map(chapter),
                    paths: paths.map { ReadingPath(id: $0.id, title: text($0.title), lead: text($0.lead), cards: $0.cards) },
                    sources: sources)
    }
}
