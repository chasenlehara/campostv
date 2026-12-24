import Foundation

/// A movie or show as you see it: every copy the provider lists, folded into one.
struct Entry: Identifiable, Hashable {
    var key: String
    var lead: Title
    var versions: [Title]
    var categories: Set<String>
    var rank: Int
    var searchKey: String
    var alsoKey: String

    var id: String { key }
    var name: String { lead.name }
    var kind: Kind { lead.kind }
    static func == (a: Entry, b: Entry) -> Bool { a.key == b.key && a.lead == b.lead && a.versions.count == b.versions.count }
    func hash(into h: inout Hasher) { h.combine(key) }
}

/// One local station, with every feed of it the provider has.
struct LocalStation: Identifiable, Hashable {
    var name: String
    var number: Int
    var feeds: [Channel]
    var id: String { "\(number)-\(feeds[0].id)" }
}

struct Library {
    var categories: [Category] = []
    var channels: [Channel] = []
    var movies: [Entry] = []
    var series: [Entry] = []
    private(set) var newMovies: [Entry] = []
    private(set) var newSeries: [Entry] = []
    private(set) var topMovies: [Entry] = []
    private(set) var topSeries: [Entry] = []
    private(set) var locals: [LocalStation] = []
    private var index: [String: Entry] = [:]
    private var byName: [String: [Entry]] = [:]
    private var byTMDB: [String: Entry] = [:]
    private var channelIndex: [Int: Channel] = [:]
    private var channelWords: [Int: String] = [:]

    static let adult = RX("\\b(xxx|adults?|porn\\w*|18\\s*\\+|\\+\\s*18)\\b|18\\+", ignoreCase: true)
    static func adultCategories(_ c: Catalog) -> Set<String> { Set(c.categories.filter { adult.test($0.name) }.map(\.id)) }

    init() {}

    init(_ c: Catalog, saved: Saved) {
        let hidden = saved.hidden ?? Self.adultCategories(c)
        categories = c.categories.filter { !hidden.contains($0.id) }
        channels = c.channels.filter { !hidden.contains($0.category) }.enumerated()
            .sorted { (Self.order($0.element), $0.offset) < (Self.order($1.element), $1.offset) }.map(\.element)
        movies = Self.fold(c.movies.filter { !hidden.contains($0.category) }, saved.language)
        series = Self.fold(c.series.filter { !hidden.contains($0.category) }, saved.language)
        for ch in channels {
            channelIndex[ch.id] = ch
            let s = Locals.station(ch)
            channelWords[ch.id] = (ch.name + " " + ch.raw + " " + (s.map { $0.name + " " + $0.call } ?? "")).lowercased()
        }
        for e in movies + series {
            index[e.key] = e
            byName[e.kind.rawValue + e.searchKey, default: []].append(e)
            if e.lead.tmdb > 0 {
                let k = e.kind.rawValue + String(e.lead.tmdb)
                if byTMDB[k].map({ e.rank < $0.rank }) ?? true { byTMDB[k] = e }
            }
        }
        newMovies = Self.newest(movies); newSeries = Self.newest(series)
        topMovies = Self.top(movies); topSeries = Self.top(series)
        rebuildLocals(saved)
    }

    private static func order(_ c: Channel) -> Double { c.number > 0 ? c.number : 1e9 }

    /// Folds copies of the same title together. The best language leads.
    private static func fold(_ list: [Title], _ language: String) -> [Entry] {
        let ranked = list.enumerated().map { (Language.rank($0.element.language, preferred: language), $0.offset, $0.element) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        var out: [Entry] = [], at: [String: Int] = [:]
        out.reserveCapacity(list.count)
        for (rank, _, t) in ranked {
            let k = TitleCleaner.key(t.name), id = "\(t.kind.rawValue):\(k)|\(t.year > 0 ? String(t.year) : "")"
            guard let i = at[id] else {
                at[id] = out.count
                out.append(Entry(key: id, lead: t, versions: [t], categories: [t.category], rank: rank, searchKey: k, alsoKey: t.also.isEmpty ? "" : TitleCleaner.key(t.also)))
                continue
            }
            out[i].versions.append(t)
            out[i].categories.insert(t.category)
            if out[i].alsoKey.isEmpty, !t.also.isEmpty { out[i].alsoKey = TitleCleaner.key(t.also) }
            if out[i].lead.poster.isEmpty { out[i].lead.poster = t.poster }
            if out[i].lead.backdrop.isEmpty { out[i].lead.backdrop = t.backdrop }
            if out[i].lead.plot.isEmpty { out[i].lead.plot = t.plot }
            if out[i].lead.rating == 0 { out[i].lead.rating = t.rating }
            if out[i].lead.tmdb == 0 { out[i].lead.tmdb = t.tmdb }
            if t.quality == "4K" { out[i].lead.quality = "4K" }
            out[i].lead.added = max(out[i].lead.added, t.added)
        }
        return out
    }

    static func newest(_ l: [Entry]) -> [Entry] { stable(l) { ($0.rank, -$0.lead.added) } }
    private static func stable(_ l: [Entry], _ by: (Entry) -> (Int, Double)) -> [Entry] {
        l.enumerated().map { (by($0.element), $0.offset, $0.element) }.sorted { ($0.0.0, $0.0.1, $0.1) < ($1.0.0, $1.0.1, $1.1) }.map(\.2)
    }
    private static func top(_ l: [Entry]) -> [Entry] {
        let y = Calendar(identifier: .gregorian).component(.year, from: Date()) - 2
        return Array(stable(l.filter { $0.lead.rating >= 6.5 && $0.lead.rating < 9.6 && ($0.lead.year == 0 || $0.lead.year >= y) }) { ($0.rank, -$0.lead.rating) }.prefix(60))
    }

    // MARK: Lookups

    func entry(_ key: String) -> Entry? { index[key] }
    func channel(_ id: Int) -> Channel? { channelIndex[id] }
    func entries(_ k: Kind) -> [Entry] { k == .movie ? movies : series }
    func newest(_ k: Kind) -> [Entry] { k == .movie ? newMovies : newSeries }
    func top(_ k: Kind) -> [Entry] { k == .movie ? topMovies : topSeries }
    func categories(_ k: Kind) -> [Category] { categories.filter { $0.kind == k } }
    func named(_ k: Kind, _ name: String) -> [Entry] { byName[k.rawValue + TitleCleaner.key(name)] ?? [] }
    func similar(to e: Entry) -> [Entry] { Array(newest(e.kind).lazy.filter { $0.key != e.key && !$0.categories.isDisjoint(with: e.categories) }.prefix(20)) }

    func match(kind: Kind, tmdb: Int, names: [String], year: Int) -> Entry? {
        if tmdb > 0, let e = byTMDB[kind.rawValue + String(tmdb)] { return e }
        for n in names {
            let l = named(kind, n).sorted { $0.rank < $1.rank }
            if let e = l.first(where: { $0.lead.year > 0 && year > 0 && abs($0.lead.year - year) <= 1 }) ?? l.first(where: { $0.lead.year == 0 || year == 0 }) { return e }
        }
        return nil
    }

    // MARK: Search

    struct Results { var stations: [LocalStation] = []; var channels: [Channel] = []; var movies: [Entry] = []; var series: [Entry] = []
        var isEmpty: Bool { stations.isEmpty && channels.isEmpty && movies.isEmpty && series.isEmpty } }

    func search(_ text: String) -> Results {
        let k = TitleCleaner.key(text)
        if k.isEmpty { return Results() }
        func find(_ l: [Entry]) -> [Entry] {
            var hits: [(Int, Entry)] = []
            for e in l {
                if e.searchKey.hasPrefix(k) { hits.append((e.searchKey == k ? 0 : 1, e)) } else if e.searchKey.contains(k) || (!e.alsoKey.isEmpty && e.alsoKey.contains(k)) { hits.append((2, e)) }
            }
            return hits.sorted { a, b in
                (a.0 > 0 ? 1 : 0, a.1.rank, a.0, -a.1.lead.added) < (b.0 > 0 ? 1 : 0, b.1.rank, b.0, -b.1.lead.added)
            }.prefix(40).map(\.1)
        }
        // Every word must appear in the provider's full original name, so call letters work.
        let words = text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
        func hit(_ c: Channel) -> Bool { !words.isEmpty && words.allSatisfy { channelWords[c.id]?.contains($0) ?? false } }
        var out = Results(), seen = Set<Int>()
        for s in locals {
            let f = s.feeds.filter(hit)
            if !f.isEmpty { var s = s; s.feeds = f; out.stations.append(s); seen.formUnion(f.map(\.id)) }
        }
        let rest = channels.filter { !seen.contains($0.id) && hit($0) }
        out.channels = Array((rest.filter { TitleCleaner.key($0.name).hasPrefix(k) } + rest.filter { !TitleCleaner.key($0.name).hasPrefix(k) }).prefix(120))
        out.movies = find(movies)
        out.series = find(series)
        return out
    }

    // MARK: Local stations

    mutating func rebuildLocals(_ saved: Saved) {
        var groups: [String: LocalStation] = [:]
        for c in channels where !saved.localRemove.contains(c.id) {
            let s = Locals.station(c)
            if s == nil, !saved.localAdd.contains(c.id) { continue }
            groups[s?.call ?? "x\(c.id)", default: LocalStation(name: s?.name ?? c.name, number: s?.number ?? 900, feeds: [])].feeds.append(c)
        }
        locals = groups.values.map { s in
            var s = s
            s.feeds = s.feeds.enumerated().sorted { (-Locals.fit($0.element), $0.offset) < (-Locals.fit($1.element), $1.offset) }.map(\.element)
            return s
        }.sorted { ($0.number, $0.name, $0.feeds[0].id) < ($1.number, $1.name, $1.feeds[0].id) }
    }
}

/// Local stations (Los Angeles). A call sign is proof; a network name only counts next to "Los Angeles".
enum Locals {
    struct Station { var number: Int; var name: String; var call: String; var network: RX?; var sign: RX }
    static let all: [Station] = [
        (2, "CBS 2", "KCBS", "\\bcbs\\b"), (4, "NBC 4", "KNBC", "\\bnbc\\b"), (5, "KTLA 5", "KTLA", "\\bcw\\b"), (7, "ABC 7", "KABC", "\\babc\\b"),
        (9, "KCAL 9", "KCAL", nil), (11, "FOX 11", "KTTV", "\\bfox\\b"), (13, "FOX 11 Plus 13", "KCOP", "my\\s?network"), (22, "KWHY 22", "KWHY", nil),
        (28, "PBS KCET", "KCET", nil), (30, "ION 30", "KPXN", "\\bion\\b"), (34, "Univision 34", "KMEX", "univision"), (46, "UniMás 46", "KFTR", "unim[aá]s"),
        (50, "PBS SoCal", "KOCE", "\\bpbs\\b"), (52, "Telemundo 52", "KVEA", "telemundo"), (54, "Azteca 54", "KAZA", "azteca"), (56, "KDOC 56", "KDOC", nil),
        (58, "KLCS 58", "KLCS", nil), (62, "Estrella 62", "KRCA", "estrella"),
    ].map { (n: Int, name: String, call: String, net: String?) in
        Station(number: n, name: name, call: call, network: net.map { RX($0, ignoreCase: true) },
                sign: RX("(?:^|[^A-Z])\(call)(?:[-_ ]?(?:TV|DT|HD|LD))?(?![A-Z])", ignoreCase: true))
    }
    private static let maybe = RX("k[a-z]{3}|angeles|so\\s?cal|\\bl\\.?a\\b", ignoreCase: true)
    private static let side = RX("\\b\\d{1,2}\\.[2-9]\\b|DT[2-9]|LD[2-9]", ignoreCase: true)
    private static let cityA = RX("LOS\\s*ANGELES", ignoreCase: true), cityB = RX("SO\\s?CAL", ignoreCase: true)
    private static let city = RX("los\\s*angeles|so\\s?cal\\b|\\S.*\\bL\\.?A\\.?(?=\\s|$|[)\\]|])")
    private static let notLocal = RX("sport|news|radio|business|weather|dodgers|lakers|clippers|chargers|rams\\b", ignoreCase: true)

    static func station(_ c: Channel) -> Station? {
        let r = c.raw
        if !maybe.test(r) { return nil }
        // Side channels (4.2 and so on) are judged by name only, because guide codes are often mislabeled.
        let name = r.range(of: " | ", options: .backwards).map { String(r[..<$0.lowerBound]) } ?? r
        if side.test(name) { return nil }
        if let s = all.first(where: { $0.sign.test(r) }) { return s }
        let marked = cityB.replace(cityA.replace(r, with: "los angeles"), with: "socal")
        if !city.test(marked) || notLocal.test(r) { return nil }
        return all.first { $0.network?.test(r) ?? false }
    }
    static func fit(_ c: Channel) -> Int { (["Full HD": 5, "HD": 4, "4K": 3, "Standard": 2, "SD": 1][c.quality] ?? 2) + (c.guide.isEmpty ? 0 : 3) }
}
