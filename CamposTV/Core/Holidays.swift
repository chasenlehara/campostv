import Foundation

enum Holiday: String, CaseIterable, Identifiable, Codable {
    case christmas, halloween
    var id: String { rawValue }
    var name: String { self == .christmas ? "Christmas" : "Halloween" }

    /// The holiday to feature on Home today, if any.
    static func inSeason(_ date: Date = Date()) -> Holiday? {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        switch (c.month ?? 0, c.day ?? 0) {
        case (12, _), (11, 15...), (1, ...6): return .christmas
        case (10, _), (9, 20...), (11, ...2): return .halloween
        default: return nil
        }
    }

    /// Titles or descriptions that mention the holiday are found by themselves, so new seasons keep up.
    var words: RX { self == .christmas ? Self.xmas : Self.hallow }
    var movieWords: RX { self == .christmas ? Self.xmasMovie : Self.hallowMovie }
    private static let xmas = RX("christmas|\\bx-?mas\\b|\\bsanta(?:'s|’s)?\\b(?!\\s+(?:monica|barbara|clara|cruz|fe|ana|maria|rosa|anita|clarita))|\\bfestivus\\b|\\bhanukk?ah\\b|\\bchanukah\\b|\\bkwanzaa\\b|\\bmistletoe\\b|\\byuletide\\b|\\bgingerbread house\\b", ignoreCase: true)
    private static let hallow = RX("\\bhalloween\\b|treehouse of horror|\\btrick[- ]or[- ]treat", ignoreCase: true)
    private static let xmasMovie = RX("\\b(christmas|xmas|grinch|scrooge|mistletoe|santa(?!\\s+(monica|barbara|clara|cruz|fe|ana|maria|rosa|sangre|muerte)))\\b", ignoreCase: true)
    private static let hallowMovie = RX("\\bhalloween\\b", ignoreCase: true)
}

/// The lists in Holidays.json: episodes and movies a title alone might not give away.
struct HolidayLists: Codable {
    struct Pick: Codable { var s: Int; var n: Int; var t: String }
    struct Show: Codable { var name: String; var year: Int; var also: [String]; var not: [String]; var christmas: [Pick]; var halloween: [Pick]
        func picks(_ h: Holiday) -> [Pick] { h == .christmas ? christmas : halloween } }
    struct Film: Codable { var names: [String]; var year: Int }
    struct Row: Codable { var name: String; var titles: [Film] }
    var shows: [Show]
    var christmasMovies: [Row]
    var halloweenMovies: [Row]

    static let empty = HolidayLists(shows: [], christmasMovies: [], halloweenMovies: [])
    static func load(_ url: URL?) -> HolidayLists { url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(HolidayLists.self, from: $0) } ?? .empty }

    // MARK: Movies

    func movieRows(_ h: Holiday, in lib: Library) -> [(name: String, entries: [Entry])] {
        var used = Set<String>()
        var rows = (h == .christmas ? christmasMovies : halloweenMovies).map { r in
            (name: r.name, entries: r.titles.compactMap { Self.find($0, lib) }.filter { used.insert($0.key).inserted })
        }
        func score(_ e: Entry) -> Double { e.lead.rating < 9.6 ? e.lead.rating : 0 }
        let more = lib.movies.filter { $0.rank == 0 && !used.contains($0.key) && h.movieWords.test($0.name) }.sorted { (score($0), $0.lead.year, $1.key) > (score($1), $1.lead.year, $0.key) }
        rows.append((name: "More \(h.name) Movies", entries: Array(more.prefix(60))))
        return rows.filter { !$0.entries.isEmpty }
    }

    private static func find(_ f: Film, _ lib: Library) -> Entry? {
        var best: (Entry, Int)?
        for n in f.names {
            for e in lib.named(.movie, n) {
                let y = e.lead.year
                if y > 0 ? abs(y - f.year) > 1 : TitleCleaner.key(n).count < 8 { continue } // short names need a year
                let score = (y > 0 ? abs(y - f.year) : 2) + e.rank * 9
                if best.map({ score < $0.1 }) ?? true { best = (e, score) }
            }
        }
        return best?.0
    }

    // MARK: Episodes

    func entry(for s: Show, in lib: Library) -> Entry? {
        var best: (Entry, Int)?
        for n in [s.name] + s.also {
            for e in lib.named(.series, n) where e.lead.year == 0 || abs(e.lead.year - s.year) <= 1 {
                let score = (e.lead.year > 0 ? 0 : 1) + e.rank * 4
                if best.map({ score < $0.1 }) ?? true { best = (e, score) }
            }
        }
        return best?.0
    }

    static func pick(_ show: Show, _ eps: [Episode], _ h: Holiday) -> [Episode] {
        let not = Set(show.not.map(key)), list = show.picks(h).map { ($0, key($0.t)) }
        return eps.compactMap { e in
            if e.season == 0 { return nil }
            let plain = isPlain(e), t = key(part.replace(paren.replace(e.name, with: ""), with: ""))
            if !plain, not.contains(t) { return nil }
            if plain {
                if let p = list.first(where: { $0.0.s > 0 && $0.0.s == e.season && $0.0.n == e.number }) { var e = e; e.name = p.0.t; return e }
            } else if list.contains(where: { t == $0.1 || ($0.1.count >= 14 && t.contains($0.1)) }) || h.words.test(e.name) { return e }
            return h.words.test(e.plot) ? e : nil
        }
    }
    private static let part = RX("[,:(\\s-]*\\b(?:part|pt\\.?)\\s*(?:\\d+|one|two|i{1,3})\\)?\\s*$", ignoreCase: true)
    private static let paren = RX("\\s*\\(\\d+\\)\\s*$")
    private static let andN = RX("['’]n['’]?")
    private static let nameless = RX("^(?:episode|ep\\.?|chapter|folge|episodio|cap[ií]tulo)?\\s*\\d*$", ignoreCase: true)
    /// True when the provider only says "Episode 4".
    static func isPlain(_ e: Episode) -> Bool { nameless.test(e.name.trimmed) }
    private static func key(_ t: String) -> String {
        String(String.UnicodeScalarView(andN.replace(t.lowercased().decomposedStringWithCanonicalMapping.replacingOccurrences(of: "&", with: "and"), with: "n").unicodeScalars.filter { (48...57).contains($0.value) || (97...122).contains($0.value) }))
    }
}
