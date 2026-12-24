import Foundation

/// Made-up titles so the app can be explored (and reviewed) without a login. Everything plays Apple's public test video.
enum Demo {
    static let video = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8")!

    private static let movies: [(String, String, String, Int, Double)] = [
        ("Harbor Light", "Drama", "A lighthouse keeper’s daughter returns home the winter the harbor stops freezing over.", 2026, 8.1),
        ("The Ninth Meridian", "Sci-Fi", "A mapmaker finds a line of longitude that only exists at night.", 2026, 8.4),
        ("Paper Kingdoms", "Thriller", "A forger is hired to invent a country, then asked to defend it.", 2026, 7.8),
        ("Slow Thunder", "Western", "Two brothers race a storm across four hundred miles of open desert.", 2025, 7.9),
        ("Midnight Ferry", "Mystery", "Eleven passengers board. The manifest lists twelve.", 2026, 7.5),
        ("Little Comets", "Family", "Three kids build a telescope and accidentally get a reply.", 2026, 8),
        ("The Tin Orchard", "Family", "A scrapyard robot learns to grow apples.", 2025, 8.3),
        ("Saffron Street", "Comedy", "A food truck war takes over one very small block.", 2026, 7.2),
        ("Glass Season", "Drama", "A window washer sees one thing she can’t unsee.", 2025, 7.6),
        ("Northbound", "Action", "The last train out has one passenger too many.", 2026, 7.4),
        ("Salt & Signal", "Thriller", "A radio operator picks up a ship that sank in 1961.", 2024, 8.2),
        ("Velvet Static", "Drama", "A late-night DJ and the caller who never hangs up.", 2024, 7.7),
        ("Copper Sky", "Action", "A pilot, a debt, and one working engine.", 2025, 7.3),
        ("The Quiet Summit", "Adventure", "Four climbers, three oxygen tanks.", 2024, 8),
        ("Good Neighbors Only", "Comedy", "The building’s new rules are getting strange.", 2025, 6.9),
        ("Low Tide Club", "Comedy", "Retirees. Surfboards. One bank.", 2026, 7.1),
    ]
    private static let series: [(String, String, String, Int, Double)] = [
        ("Red Mesa", "Drama", "A small-town sheriff inherits a case that is older than the town.", 2025, 8.7),
        ("Overwatch Bay", "Thriller", "A coast guard crew guards more than the coast.", 2026, 8.2),
        ("The Glasshouse", "Drama", "Three siblings, one skyscraper, no agreement.", 2024, 8.5),
        ("Fable Creek", "Family", "A town where every tall tale turns out to be slightly true.", 2026, 8.1),
        ("Night Kitchen", "Comedy", "The best restaurant in the city opens at 1 a.m.", 2025, 8.6),
        ("Outer Banks of Time", "Sci-Fi", "A salvage crew pulls up tomorrow’s wreckage.", 2026, 7.9),
        ("Station Echo", "Sci-Fi", "Six scientists. Seven sets of footprints.", 2025, 8.3),
        ("Long Shadow County", "Crime", "Everyone confessed.", 2024, 8),
        ("Starling & Co.", "Family", "A detective agency run entirely by one family.", 2026, 7.8),
        ("Afterglow", "Drama", "What five friends did the summer the lights went out.", 2026, 7.7),
    ]
    private static let channels: [(String, String, [(String, String)])] = [
        ("Citywide News", "News", [("Morning Desk", "The day’s top stories."), ("The Briefing", "Headlines in half an hour."), ("Market Hour", "What moved and why.")]),
        ("Pitch Sports", "Sports", [("Baseball Tonight Live", "Scores and highlights."), ("Extra Innings", "The late games."), ("Hot Stove", "Winter moves and rumors.")]),
        ("Courtside", "Sports", [("Pregame", "Tip-off is close."), ("Basketball: East vs West", "Live from the arena."), ("The Locker Room", "Postgame.")]),
        ("Fairway", "Sports", [("Links Classic, Round 2", "Live coverage."), ("Swing School", "Fix your slice.")]),
        ("Reel One", "Movies", [("Copper Sky", "A pilot, a debt, and one working engine."), ("Glass Season", "A window washer sees too much.")]),
        ("Reel Classics", "Movies", [("Slow Thunder", "A race against a storm."), ("Velvet Static", "A late-night DJ.")]),
        ("Laugh Track", "Entertainment", [("Night Kitchen", "Season 1."), ("Stand Up Hour", "New voices.")]),
        ("Homestead", "Entertainment", [("Small Spaces", "A 300 sq ft makeover."), ("The Big Reno", "Demo day.")]),
        ("Junior", "Kids", [("Little Comets: Shorts", "Space stories."), ("Fable Creek", "Season 1.")]),
        ("Wild Planet", "Documentary", [("Deep Water", "Life below 3,000 feet."), ("High Country", "A year on the ridge.")]),
        ("Canal Vivo", "Español", [("Noticias de la Noche", "Lo más importante del día."), ("La Cocina de Rosa", "Tacos de verdad.")]),
        ("Fútbol Total", "Español", [("Fútbol en Vivo", "Partido de la noche."), ("Resumen", "Todos los goles.")]),
    ]
    private static let episodes = ["Pilot", "What the River Took", "Second Shift", "The Long Way Down", "Paper Trail", "Everything Must Go", "Dead Reckoning", "Home Again"]

    static func catalog() -> Catalog {
        var c = Catalog()
        func category(_ k: Kind, _ n: String) -> String {
            if let x = c.categories.first(where: { $0.kind == k && $0.name == n }) { return x.id }
            let x = Category(id: "\(k.rawValue)\(c.categories.count + 1)", kind: k, name: n, label: n)
            c.categories.append(x)
            return x.id
        }
        func title(_ i: Int, _ o: (String, String, String, Int, Double), _ k: Kind) -> Title {
            var t = Title(id: i + 1, kind: k, name: o.0)
            t.genre = o.1; t.plot = o.2; t.year = o.3; t.rating = o.4
            t.quality = i % 2 == 0 ? "4K" : "HD"
            t.added = Date().timeIntervalSince1970 - Double(i) * 9e4
            t.category = category(k, o.1)
            return t
        }
        c.channels = channels.enumerated().map { i, o in
            Channel(id: i + 1, name: o.0, raw: o.0, quality: i % 3 == 0 ? "4K" : "HD", logo: "", category: category(.live, o.1), number: Double(i + 1), guide: "")
        }
        c.movies = movies.enumerated().map { title($0.offset, $0.element, .movie) }
        c.series = series.enumerated().map { title($0.offset, $0.element, .series) }
        return c
    }

    static func details(_ t: Title) -> Details {
        var d = Details()
        d.plot = t.plot; d.genre = t.genre; d.year = t.year; d.rating = t.rating
        if t.kind == .movie { d.duration = 5400 + Double(t.id) * 240; return d }
        for s in 1...2 {
            for (i, n) in episodes.enumerated() {
                d.episodes.append(Episode(id: String(t.id * 100 + s * 10 + i), season: s, number: i + 1, name: s == 1 ? n : episodes[(i + 3) % 8], ext: "mp4",
                                          plot: "A demo episode. Your provider’s real descriptions show up here.", duration: 2700 + Double(i) * 60))
            }
        }
        return d
    }

    static func guide(_ id: Int) -> [Programme] {
        guard channels.indices.contains(id - 1) else { return [] }
        let p = channels[id - 1].2, first = (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600 - Double(id % 4) * 600
        return (0..<6).map { i in
            Programme(title: p[i % p.count].0, about: p[i % p.count].1, start: Date(timeIntervalSince1970: first + Double(i) * 3600), end: Date(timeIntervalSince1970: first + Double(i + 1) * 3600))
        }
    }
}
