import SwiftUI

/// One thing the player can play.
struct PlayItem: Hashable {
    var kind: Kind
    var contentID: String
    var ext = ""
    var title: String
    var subtitle = ""
    var progressKey: String?
    var showKey: String?
    var episode: Episode?
}

/// What to play, and what comes before and after it (channels, or the rest of the episodes).
struct PlayRequest: Identifiable {
    let id = UUID()
    var items: [PlayItem]
    var index = 0
}

struct HolidayEpisode: Hashable, Identifiable, Codable {
    var showKey: String
    var showName: String
    var picture: String
    var episode: Episode
    var id: String { showKey + episode.id }
}

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable { case starting, signedOut, loading(String), ready }

    @Published private(set) var phase = Phase.starting
    @Published private(set) var library = Library()
    @Published private(set) var logins: [Login] = []
    @Published private(set) var login: Login?
    @Published private(set) var account: Account?
    @Published private(set) var isDemo = false
    @Published private(set) var updated: Date?
    @Published private(set) var refreshing = false
    @Published private(set) var trendingMovies: [Entry] = []
    @Published private(set) var trendingSeries: [Entry] = []
    @Published private(set) var holidayEpisodes: [Holiday: [HolidayEpisode]] = [:]
    @Published private(set) var holidaysLeft: Int?
    @Published var saved = Saved() { didSet { if saved != oldValue { saveSoon() } } }
    @Published private(set) var serviceNames = UserDefaults.standard.dictionary(forKey: "serviceNames") as? [String: String] ?? [:]
    @Published var playing: PlayRequest?
    @Published var toast: String?
    @Published var problem: String?

    let lists = HolidayLists.load(Bundle.main.url(forResource: "Holidays", withExtension: "json"))
    private(set) var provider: Xtream?
    private var catalog = Catalog()
    private var details: [String: Details] = [:]
    private var guides: [Int: (Date, [Programme])] = [:]
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var holidayTask: Task<Void, Never>?
    private var turn = 0 // goes up when the provider changes, so late answers from the old one are dropped

    // MARK: Signing in

    func start() async {
        guard phase == .starting else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demo") { await startDemo(); return } // the cloud build takes its screenshots this way
        #endif
        logins = Keychain.read()
        let last = UserDefaults.standard.string(forKey: "login")
        guard let l = logins.first(where: { $0.id == last }) ?? logins.first else { phase = .signedOut; return }
        await open(l)
    }

    /// Checks a new login with the provider before keeping it.
    func add(server: String, username: String, password: String) async throws {
        let l = try Login.parse(server: server, username: username, password: password)
        _ = try await Xtream(l).signIn()
        logins.removeAll { $0.id == l.id }
        logins.append(l)
        Keychain.write(logins)
        await open(l)
    }

    func open(_ l: Login) async {
        close()
        let mine = turn
        login = l
        provider = Xtream(l)
        UserDefaults.standard.set(l.id, forKey: "login")
        phase = .loading("Opening your library")
        let savedURL = Files.url("saved", l), catalogURL = Files.url("catalog", l)
        let (s, c) = await Task.detached { (Files.read(Saved.self, savedURL), Files.read(Catalog.self, catalogURL)) }.value
        guard mine == turn else { return }
        saved = s ?? Saved()
        if let c, c.version == Catalog.current, !c.channels.isEmpty || !c.movies.isEmpty || !c.series.isEmpty {
            await use(c, mine)
            guard mine == turn else { return }
            phase = .ready
            if c.partial || Date().timeIntervalSince(c.date) > 12 * 3600 { await refresh() } else { account = try? await provider?.signIn() }
        } else {
            await refresh()
        }
    }

    func startDemo() async {
        close()
        let mine = turn
        isDemo = true
        await use(Demo.catalog(), mine)
        if mine == turn { phase = .ready }
    }

    /// Leaves the current provider without forgetting it.
    private func close() {
        saveNow()
        turn += 1
        holidayTask?.cancel()
        provider = nil; login = nil; account = nil; isDemo = false; updated = nil; refreshing = false; playing = nil; problem = nil
        catalog = Catalog(); library = Library(); details = [:]; guides = [:]
        trendingMovies = []; trendingSeries = []; holidayEpisodes = [:]; holidaysLeft = nil
        saved = Saved()
        saveTask?.cancel()
    }

    func remove(_ l: Login) async {
        let current = l.id == login?.id
        if current { close() }
        logins.removeAll { $0.id == l.id }
        Keychain.write(logins)
        Files.remove(l)
        if current { if let next = logins.first { await open(next) } else { phase = .signedOut } }
    }

    func leaveDemo() async {
        close()
        if let l = logins.first { await open(l) } else { phase = .signedOut }
    }

    // MARK: Library

    func refresh() async {
        guard let p = provider, let l = login, !refreshing else { return }
        let mine = turn
        refreshing = true
        problem = nil
        do {
            account = try await p.signIn()
            var c = try await p.catalog { text in
                Task { @MainActor [weak self] in if let self, self.turn == mine, self.phase != .ready { self.phase = .loading(text) } }
            }
            guard mine == turn else { return }
            if c.partial { // keep what we had for any part that didn't arrive
                if c.channels.isEmpty { c.channels = catalog.channels }
                if c.movies.isEmpty { c.movies = catalog.movies }
                if c.series.isEmpty { c.series = catalog.series }
                let have = Set(c.categories.map(\.id))
                c.categories += catalog.categories.filter { !have.contains($0.id) }
            }
            await use(c, mine)
            guard mine == turn else { return }
            phase = .ready
            let url = Files.url("catalog", l), done = c
            Task.detached { Files.write(done, url, backup: false) }
        } catch {
            guard mine == turn else { return }
            if phase == .ready { show(error.localizedDescription) } else { problem = error.localizedDescription }
        }
        if mine == turn { refreshing = false }
    }

    private func use(_ c: Catalog, _ mine: Int) async {
        if saved.hidden == nil { saved.hidden = Library.adultCategories(c) }
        let s = saved
        let l = await Task.detached { Library(c, saved: s) }.value
        guard mine == turn else { return }
        catalog = c
        library = l
        updated = isDemo ? nil : c.date
        Task { await loadTrending() }
    }

    /// Call after changing the language or hidden categories.
    func rebuild() async { await use(catalog, turn) }
    var allCategories: [Category] { catalog.categories }

    func info(_ t: Title) async throws -> Details {
        if isDemo { return Demo.details(t) }
        let k = t.kind.rawValue + String(t.id)
        if let d = details[k] { return d }
        guard let p = provider else { throw AppError("Sign in first.") }
        let mine = turn
        let d = t.kind == .movie ? try await p.movie(t.id) : try await p.show(t.id)
        if mine == turn { details[k] = d }
        return d
    }

    func guide(_ c: Channel) async -> [Programme] {
        if isDemo { return Demo.guide(c.id) }
        if let g = guides[c.id], Date().timeIntervalSince(g.0) < 600 { return g.1 }
        guard let p = provider, let g = try? await p.guide(c.id) else { return [] }
        guides[c.id] = (Date(), g)
        return g
    }

    // MARK: Trending (needs a TMDB key)

    var tmdbKey: String { UserDefaults.standard.string(forKey: "tmdb") ?? "" }

    func setTMDB(_ key: String) async throws {
        let k = key.trimmed
        if !k.isEmpty { try await Trending(key: k).check() }
        UserDefaults.standard.set(k, forKey: "tmdb")
        trendingMovies = []; trendingSeries = []
        await loadTrending()
    }

    private func loadTrending() async {
        let k = tmdbKey, mine = turn
        if k.isEmpty || isDemo { return }
        let t = Trending(key: k)
        for kind in [Kind.movie, .series] {
            guard let hits = try? await t.week(kind), mine == turn else { return }
            let found = matched(hits, kind)
            if kind == .movie { trendingMovies = found } else { trendingSeries = found }
        }
    }

    private func matched(_ hits: [Trending.Hit], _ kind: Kind) -> [Entry] {
        var seen = Set<String>()
        return hits.compactMap { h -> Entry? in
            guard var e = library.match(kind: kind, tmdb: h.tmdb, names: h.names, year: h.year), seen.insert(e.key).inserted else { return nil }
            if !h.backdrop.isEmpty { e.lead.backdrop = h.backdrop }
            if e.lead.plot.isEmpty { e.lead.plot = h.plot }
            return e
        }
    }

    // MARK: Streaming pages

    /// The pages worth showing: ones your provider has categories for, or all of them with a TMDB key.
    var services: [Service] {
        Service.all.filter { s in isDemo || (s.tmdb != nil && !tmdbKey.isEmpty) || library.categories.contains { s.category.test($0.name) } }.map(named)
    }
    func named(_ s: Service) -> Service {
        var s = s
        if let n = serviceNames[s.id], !n.isEmpty { s.name = n }
        return s
    }
    func rename(_ s: Service, to name: String) {
        serviceNames[s.id] = name.trimmed.isEmpty ? nil : String(name.trimmed.prefix(24))
        UserDefaults.standard.set(serviceNames, forKey: "serviceNames")
    }

    func contents(of s: Service) async -> Service.Contents {
        let lib = library
        if isDemo { // the demo has no such categories, so deal its titles out
            let n = Service.all.firstIndex { $0.id == s.id } ?? 0
            func mine(_ i: Int) -> Bool { i % 3 == n % 3 }
            return Service.Contents(channels: lib.channels.filter { mine($0.id) }, movies: lib.movies.filter { mine($0.lead.id) }, series: lib.series.filter { mine($0.lead.id) })
        }
        return await Task.detached { lib.contents(of: s) }.value
    }

    func popular(on s: Service) async -> (movies: [Entry], series: [Entry]) {
        if tmdbKey.isEmpty || isDemo { return ([], []) }
        let t = Trending(key: tmdbKey), mine = turn
        let shows = (try? await t.popular(s, .series)) ?? [], films = (try? await t.popular(s, .movie)) ?? []
        return mine == turn ? (matched(films, .movie), matched(shows, .series)) : ([], [])
    }

    // MARK: Holidays

    func loadHolidays() {
        guard holidaysLeft == nil, let l = login, provider != nil else { return }
        let jobs = lists.shows.compactMap { s in lists.entry(for: s, in: library).map { (s, $0) } }
        holidaysLeft = jobs.count
        let url = Files.url("holidays", l), mine = turn
        struct Kept: Codable { var date: Date; var christmas: [Episode]; var halloween: [Episode] }
        holidayTask = Task { [weak self] in
            var kept = await Task.detached { Files.read([String: Kept].self, url) ?? [:] }.value
            for (s, e) in jobs {
                if Task.isCancelled { return }
                let id = String(e.lead.id)
                if kept[id].map({ Date().timeIntervalSince($0.date) > 7 * 86400 }) ?? true, let d = try? await self?.info(e.lead), !d.episodes.isEmpty {
                    kept[id] = Kept(date: Date(), christmas: HolidayLists.pick(s, d.episodes, .christmas), halloween: HolidayLists.pick(s, d.episodes, .halloween))
                }
                guard let self, self.turn == mine else { return }
                if let k = kept[id] {
                    for (h, eps) in [(Holiday.christmas, k.christmas), (.halloween, k.halloween)] {
                        self.holidayEpisodes[h, default: []] += eps.map { HolidayEpisode(showKey: e.key, showName: e.name, picture: $0.picture.isEmpty ? (e.lead.backdrop.isEmpty ? e.lead.poster : e.lead.backdrop) : $0.picture, episode: $0) }
                    }
                }
                self.holidaysLeft = max(0, (self.holidaysLeft ?? 1) - 1)
            }
            let all = kept
            Task.detached { Files.write(all, url, backup: false) }
        }
    }

    // MARK: Your lists

    func isFavorite(_ key: String) -> Bool { saved.favorites[key] != nil }
    func toggleFavorite(_ key: String) {
        if saved.favorites.removeValue(forKey: key) != nil { show("Removed from Favorites") } else { saved.favorites[key] = Date(); show("Added to Favorites") }
    }
    func favorites(_ k: Kind) -> [Entry] {
        if !saved.favorites.keys.contains(where: { $0.hasPrefix(k.rawValue + ":") }) { return [] }
        return library.entries(k).filter { saved.favorites[$0.key] != nil }.sorted { (saved.favorites[$0.key] ?? .distantPast) > (saved.favorites[$1.key] ?? .distantPast) }
    }
    var favoriteChannels: [Channel] { library.channels.filter { saved.favorites["l\($0.id)"] != nil } }
    var recentChannels: [Channel] {
        saved.channels.sorted { $0.value.last > $1.value.last }.prefix(30).compactMap { library.channel($0.key) }
    }
    /// Favorites first, then the ones you watch most.
    var liveNow: [Channel] {
        let most = saved.channels.sorted { ($0.value.count, $0.value.last) > ($1.value.count, $1.value.last) }.compactMap { library.channel($0.key) }
        var seen = Set<Int>()
        var all: [Channel] = favoriteChannels + most
        all += library.locals.map { $0.feeds[0] }
        all += library.channels.prefix(20)
        return Array(all.filter { seen.insert($0.id).inserted }.prefix(20))
    }
    var continueWatching: [(entry: Entry, progress: Progress)] {
        let open = saved.progress.filter { !$0.value.done && !$0.value.hidden && ($0.value.seconds > 30 || $0.value.episode != nil) }
        var out: [(entry: Entry, progress: Progress)] = []
        for (k, p) in open.sorted(by: { $0.value.date > $1.value.date }) {
            if out.count == 20 { break }
            if let e = library.entry(k) { out.append((entry: e, progress: p)) }
        }
        return out
    }
    func removeFromContinue(_ e: Entry) { saved.progress[e.key]?.hidden = true }

    func isLocal(_ c: Channel) -> Bool { library.locals.contains { $0.feeds.contains(c) } }
    func setLocal(_ feeds: [Channel], _ on: Bool) {
        for c in feeds {
            if on { saved.localAdd.insert(c.id); saved.localRemove.remove(c.id) } else { saved.localAdd.remove(c.id); saved.localRemove.insert(c.id) }
        }
        library.rebuildLocals(saved)
        show(on ? "Added to Local" : "Removed from Local")
    }

    // MARK: Playing

    func play(_ c: Channel, in list: [Channel]) {
        let l = list.contains(c) ? list : [c]
        playing = PlayRequest(items: l.map { PlayItem(kind: .live, contentID: String($0.id), title: $0.name, subtitle: $0.quality) }, index: l.firstIndex(of: c) ?? 0)
    }

    func play(_ e: Entry, version: Title? = nil) async {
        let t = version ?? e.lead
        if t.kind == .movie {
            playing = PlayRequest(items: [PlayItem(kind: .movie, contentID: String(t.id), ext: t.ext, title: e.name, subtitle: t.year > 0 ? String(t.year) : "", progressKey: e.key)])
            return
        }
        do {
            let eps = try await info(t).episodes
            guard let ep = nextUp(e, eps) else { show("No episodes yet"); return }
            play(ep, of: e, all: eps)
        } catch { show(error.localizedDescription) }
    }

    /// The episode you're on, or the one after it if you finished it.
    func nextUp(_ e: Entry, _ eps: [Episode]) -> Episode? {
        let first = eps.first { $0.season > 0 } ?? eps.first
        guard let m = saved.progress[e.key]?.episode, let i = eps.firstIndex(where: { $0.id == m.id }) ?? eps.firstIndex(where: { $0.season == m.season && $0.number == m.number }) else { return first }
        return saved.progress["e" + eps[i].id]?.done == true && i + 1 < eps.count ? eps[i + 1] : eps[i]
    }

    func play(_ ep: Episode, of e: Entry, all: [Episode]) {
        playing = PlayRequest(items: all.map { Self.item($0, title: e.name, showKey: e.key) }, index: all.firstIndex(of: ep) ?? 0)
    }

    /// Plays a holiday collection without moving your place in the show itself.
    func play(_ list: [HolidayEpisode], from i: Int) {
        playing = PlayRequest(items: list.map { Self.item($0.episode, title: $0.showName, showKey: nil) }, index: i)
    }

    private static func item(_ e: Episode, title: String, showKey: String?) -> PlayItem {
        PlayItem(kind: .episode, contentID: e.id, ext: e.ext, title: title, subtitle: "S\(e.season), E\(e.number) · \(e.name)", progressKey: "e" + e.id, showKey: showKey, episode: e)
    }

    func sources(_ i: PlayItem) async -> [Source] {
        #if DEBUG
        if isDemo, let v = UserDefaults.standard.string(forKey: "video"), let u = URL(string: v) { return [Source(url: u, native: Xtream.native(u.pathExtension), label: "test")] }
        #endif
        if isDemo { return [Source(url: Demo.video, native: true, label: "demo")] }
        return await provider?.sources(i.kind, id: i.contentID, ext: i.ext) ?? []
    }

    func began(_ i: PlayItem) {
        guard i.kind == .live, let id = Int(i.contentID) else { return }
        var u = saved.channels[id] ?? ChannelUse()
        u.count += 1; u.last = Date()
        saved.channels[id] = u
    }

    func watched(_ i: PlayItem, seconds: Double, duration: Double, ended: Bool) {
        guard let k = i.progressKey else { return }
        saved.watched(k, show: i.showKey, episode: i.episode, seconds: seconds, duration: duration, ended: ended)
    }

    // MARK: Saving and messages

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { self?.saveNow() }
        }
    }
    func saveNow() {
        guard let l = login, phase == .ready else { return }
        Files.write(saved, Files.url("saved", l))
    }

    func show(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}
