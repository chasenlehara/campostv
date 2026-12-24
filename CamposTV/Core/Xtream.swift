import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct AppError: LocalizedError { var text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }

struct Login: Codable, Hashable {
    var server: String
    var username: String
    var password: String

    var host: String { URL(string: server)?.host ?? server }
    var id: String { "\(server)|\(username)" }

    /// Accepts "host:port", a full address, or a pasted playlist link that already holds the username and password.
    static func parse(server: String, username: String, password: String) throws -> Login {
        var server = server.trimmed, username = username.trimmed, password = password.trimmed
        if server.isEmpty { throw AppError("Enter the server address from your provider.") }
        if !server.lowercased().hasPrefix("http://"), !server.lowercased().hasPrefix("https://") { server = "http://" + server }
        guard let c = URLComponents(string: server), let host = c.host, !host.isEmpty, let scheme = c.scheme?.lowercased() else {
            throw AppError("That server address doesn’t look right.")
        }
        func item(_ n: String) -> String { c.queryItems?.first { $0.name == n }?.value ?? "" }
        if username.isEmpty { username = item("username") }
        if password.isEmpty { password = item("password") }
        if username.isEmpty || password.isEmpty { throw AppError("Enter your username and password.") }
        var path = RX("/(?:[\\w-]+\\.php|c)?/?$").replace(c.path, with: "")
        while path.hasSuffix("/") { path.removeLast() }
        let usual = scheme == "https" ? 443 : 80
        let port = c.port.flatMap { $0 == usual ? nil : ":\($0)" } ?? ""
        return Login(server: "\(scheme)://\(host.lowercased())\(port)\(path)", username: username, password: password)
    }
}

/// Where a video can be read from. `native` means the iPhone's own player should be able to open it.
struct Source: Hashable { var url: URL; var native: Bool; var label: String }

struct Account: Hashable { var expires: Date?; var connections: Int; var status: String }

/// Talks to an Xtream provider.
actor Xtream {
    let login: Login
    private var serverInfo: [String: Any]?
    private var formats: [String] = []
    private var direct: [String: String] = [:]

    init(_ login: Login) { self.login = login }

    // MARK: Requests

    private func api(_ params: [(String, String)] = [], timeout: TimeInterval = 90) async throws -> Any {
        guard var c = URLComponents(string: login.server + "/player_api.php") else { throw AppError("That server address doesn’t look right.") }
        let all = [("username", login.username), ("password", login.password)] + params
        // "+" means a space on many servers, so everything unusual is escaped by hand.
        c.percentEncodedQuery = all.map { "\($0.0)=\(Self.escape($0.1))" }.joined(separator: "&")
        guard let url = c.url else { throw AppError("That server address doesn’t look right.") }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.setValue("CamposTV/1.0", forHTTPHeaderField: "User-Agent")
        let (data, code): (Data, Int)
        do { (data, code) = try await Fetch.data(r) } catch is CancellationError { throw CancellationError() } catch {
            throw AppError((error as? URLError)?.code == .timedOut ? "Your provider took too long to answer." : "Couldn’t reach that server. Check the address and port.")
        }
        guard (200..<300).contains(code) else {
            throw AppError(code == 401 || code == 403 ? "Your provider refused that login." : "Your provider returned an error (\(code)).")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw AppError("That server answered, but not like an Xtream provider.")
        }
        return json
    }

    static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? s
    }

    func signIn() async throws -> Account {
        let d = try await api(timeout: 25)
        note(d)
        guard let u = J.dict(J.dict(d)?["user_info"]), J.text(u["auth"]) != "0" else { throw AppError("Your provider refused that username or password.") }
        let status = J.text(u["status"])
        if !status.isEmpty, status.range(of: "active", options: .caseInsensitive) == nil {
            throw AppError("Your provider says this account is \(status.lowercased()).")
        }
        let exp = J.number(u["exp_date"])
        return Account(expires: exp > 0 ? Date(timeIntervalSince1970: exp) : nil, connections: Int(J.number(u["max_connections"])), status: status.isEmpty ? "Active" : status)
    }

    private func note(_ d: Any) {
        serverInfo = J.dict(J.dict(d)?["server_info"]) ?? [:]
        let f = J.dict(J.dict(d)?["user_info"])?["allowed_output_formats"]
        formats = J.list(f).map { J.text($0).lowercased() }
    }

    // MARK: Library

    /// Downloads everything, one request at a time because many providers allow only one.
    func catalog(progress: @Sendable (String) -> Void = { _ in }) async throws -> Catalog {
        var failure: Error?
        func get(_ action: String) async throws -> [Any]? {
            try Task.checkCancellation()
            do { return J.list(try await api([("action", action)])) } catch is CancellationError { throw CancellationError() } catch { failure = error; return nil }
        }
        progress("Loading channels")
        let lc = try await get("get_live_categories"), ls = try await get("get_live_streams")
        progress("Loading movies")
        let mc = try await get("get_vod_categories"), ms = try await get("get_vod_streams")
        progress("Loading shows")
        let sc = try await get("get_series_categories"), ss = try await get("get_series")
        if ls == nil, ms == nil, ss == nil { throw failure ?? AppError("Your provider didn’t send anything.") }
        progress("Tidying up")
        return Self.build(liveCats: lc ?? [], live: ls, movieCats: mc ?? [], movies: ms, seriesCats: sc ?? [], series: ss)
    }

    static func build(liveCats: [Any], live: [Any]?, movieCats: [Any], movies: [Any]?, seriesCats: [Any], series: [Any]?) -> Catalog {
        func cats(_ l: [Any], _ k: Kind) -> [Category] {
            l.compactMap(J.dict).map { let n = J.text($0["category_name"]).trimmed; return Category(id: k.rawValue + J.text($0["category_id"]), kind: k, name: n.isEmpty ? "Other" : n) }
        }
        let l = cats(liveCats, .live), m = cats(movieCats, .movie), s = cats(seriesCats, .series)
        let names = Dictionary((m + s).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out = Catalog()
        out.partial = live == nil || movies == nil || series == nil
        out.categories = TitleCleaner.label(l + m + s)
        out.channels = (live ?? []).compactMap(J.dict).compactMap(channel)
        out.movies = (movies ?? []).compactMap(J.dict).compactMap { title($0, .movie, names) }
        out.series = (series ?? []).compactMap(J.dict).compactMap { title($0, .series, names) }
        return out
    }

    private static let heading = RX("^[\\s#=*_-]{2,}|[#=*]{3,}")
    private static let labels: [(String, RX)] = [("4K", "\\b(4K|UHD|2160p|3840p)\\b"), ("Full HD", "\\b(FHD|1080p)\\b"), ("HD", "\\b(HD|720p)\\b"), ("SD", "\\b(SD|480p|LOW|LQ)\\b")].map { ($0.0, RX($0.1, ignoreCase: true)) }

    private static func channel(_ o: [String: Any]) -> Channel? {
        let raw = J.text(o["name"]), n = TitleCleaner.clean(raw, live: true), id = Int(J.number(o["stream_id"])), guide = J.text(o["epg_channel_id"])
        if id == 0 || heading.test(n.title) { return nil }
        let p = TitleCleaner.plain(raw)
        return Channel(id: id, name: n.title, raw: raw + " | " + guide, quality: labels.first { $0.1.test(p) }?.0 ?? "Standard",
                       logo: J.picture(o["stream_icon"]), category: "l" + J.text(o["category_id"]), number: J.number(o["num"]), guide: guide)
    }

    private static func title(_ o: [String: Any], _ kind: Kind, _ names: [String: String]) -> Title? {
        let movie = kind == .movie, id = Int(J.number(o[movie ? "stream_id" : "series_id"]))
        if id == 0 { return nil }
        let raw = J.text(o["name"]), n = TitleCleaner.clean(raw), cat = kind.rawValue + J.text(o["category_id"])
        let shown = Language.latin(n.title)
        var t = Title(id: id, kind: kind, name: shown)
        if shown != n.title { t.also = n.title }
        t.language = Language.detect(raw, category: names[cat] ?? "")
        t.year = n.year > 0 ? n.year : [o["year"], o["releaseDate"], o["release_date"]].lazy.map(J.year).first { $0 > 0 } ?? 0
        t.quality = n.quality
        t.poster = J.picture(o[movie ? "stream_icon" : "cover"])
        t.category = cat
        t.rating = J.number(o["rating"])
        t.added = J.number(o[movie ? "added" : "last_modified"])
        t.tmdb = Int(J.number(o["tmdb"])) > 0 ? Int(J.number(o["tmdb"])) : Int(J.number(o["tmdb_id"]))
        if movie {
            let x = J.text(o["container_extension"]).trimmed
            t.ext = x.isEmpty ? "mp4" : x
        } else {
            t.backdrop = J.picture(o["backdrop_path"])
            t.plot = String(J.text(o["plot"]).prefix(600))
            t.genre = J.text(o["genre"])
        }
        return t
    }

    // MARK: Details

    func movie(_ id: Int) async throws -> Details {
        let d = J.dict(try await api([("action", "get_vod_info"), ("vod_id", String(id))], timeout: 25)) ?? [:]
        let i = J.dict(d["info"]) ?? [:], m = J.dict(d["movie_data"]) ?? [:]
        keep("m\(id)", m)
        var x = Self.common(i)
        x.plot = J.firstText(i, ["plot", "description"])
        x.cast = J.firstText(i, ["cast", "actors"])
        x.duration = J.number(i["duration_secs"])
        x.ext = J.text(m["container_extension"])
        return x
    }

    func show(_ id: Int) async throws -> Details {
        let d = J.dict(try await api([("action", "get_series_info"), ("series_id", String(id))], timeout: 30)) ?? [:]
        var x = Self.common(J.dict(d["info"]) ?? [:])
        var eps: [Episode] = []
        func add(_ any: Any, _ season: Int) {
            guard let e = J.dict(any) else { return }
            let i = J.dict(e["info"]) ?? [:], eid = J.firstText(e, ["id", "stream_id", "episode_id"]).trimmed
            if eid.isEmpty { return }
            keep("e" + eid, e)
            var name = J.text(e["title"]).trimmed
            if let m = Self.episodeName.first(name) { name = m.groups[1].trimmed }
            let n = Int(J.number(e["episode_num"])), s = Int(J.number(e["season"])), ext = J.text(e["container_extension"])
            eps.append(Episode(id: eid, season: s > 0 ? s : season, number: n, name: name.isEmpty ? "Episode \(n)" : name, ext: ext.isEmpty ? "mp4" : ext,
                               picture: [i["movie_image"], i["cover_big"]].lazy.map(J.picture).first { !$0.isEmpty } ?? "",
                               plot: J.firstText(i, ["plot", "overview"]), duration: J.number(i["duration_secs"])))
        }
        if let groups = d["episodes"] as? [Any] { // some providers send a list per season instead of a dictionary
            for (n, g) in groups.enumerated() { for e in J.list(g) { add(e, n + 1) } }
        } else if let groups = J.dict(d["episodes"]) {
            for (s, g) in groups { for e in J.list(g) { add(e, Int(s) ?? 0) } }
        }
        x.episodes = eps.sorted { ($0.season, $0.number, $0.id) < ($1.season, $1.number, $1.id) }
        return x
    }
    private static let episodeName = RX("S\\d+\\s*E\\d+\\s*[-:.–]*\\s*(.*)$", ignoreCase: true)

    private static func common(_ i: [String: Any]) -> Details {
        var x = Details()
        x.backdrop = J.picture(i["backdrop_path"])
        x.plot = J.text(i["plot"])
        x.genre = J.text(i["genre"])
        x.cast = J.text(i["cast"])
        x.director = J.text(i["director"])
        x.rating = J.number(i["rating"])
        x.year = ["releaseDate", "releasedate", "release_date"].lazy.map { J.year(i[$0]) }.first { $0 > 0 } ?? 0
        return x
    }

    func guide(_ channel: Int) async throws -> [Programme] {
        let d = J.dict(try await api([("action", "get_short_epg"), ("stream_id", String(channel)), ("limit", "8")], timeout: 15)) ?? [:]
        return J.list(d["epg_listings"]).compactMap(J.dict).compactMap { e in
            let stop = J.number(e["stop_timestamp"]) > 0 ? J.number(e["stop_timestamp"]) : J.number(e["end_timestamp"]), title = J.base64(e["title"])
            if title.isEmpty || stop == 0 { return nil }
            return Programme(title: title, about: J.base64(e["description"]), start: Date(timeIntervalSince1970: J.number(e["start_timestamp"])), end: Date(timeIntervalSince1970: stop))
        }
    }

    // MARK: Video addresses

    private func keep(_ key: String, _ o: [String: Any]) {
        let u = J.picture(o["direct_source"])
        if !u.isEmpty { direct[key] = u }
    }

    /// Every address worth trying, best first. The iPhone's own player gets the formats it understands.
    func sources(_ kind: Kind, id: String, ext: String) async -> [Source] {
        if serverInfo == nil, let d = try? await api(timeout: 12) { note(d) }
        var out: [Source] = []
        func add(_ s: String, _ native: Bool, _ label: String) {
            if let u = URL(string: s), !out.contains(where: { $0.url == u }) { out.append(Source(url: u, native: native, label: label)) }
        }
        let clean = ext.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }, x = clean.isEmpty ? "mp4" : clean
        if let d = direct[kind.rawValue + id] { add(d, Self.native(URL(string: d)?.pathExtension ?? ""), "direct") }
        let e = Self.escape, path = "/\(e(login.username))/\(e(login.password))/\(e(id))"
        for (n, base) in ([login.server] + listed()).enumerated() {
            let tag = n == 0 ? "" : "listed "
            if kind == .live {
                if formats.isEmpty || formats.contains("m3u8") { add("\(base)/live\(path).m3u8", true, tag + "m3u8") }
                add("\(base)/live\(path).ts", false, tag + "ts")
                add("\(base)\(path)", false, tag + "short")
            } else {
                add("\(base)/\(kind == .episode ? "series" : "movie")\(path).\(x)", Self.native(x), tag + x)
            }
        }
        return out
    }
    static func native(_ ext: String) -> Bool { ["mp4", "m4v", "mov", "m3u8"].contains(ext.lowercased()) }

    /// Providers can name a separate address for video, which is often not the one used to sign in.
    private func listed() -> [String] {
        let s = serverInfo ?? [:]
        let host = RX("^https?://", ignoreCase: true).replace(J.text(s["url"]), with: "").split(whereSeparator: { "/:".contains($0) }).first.map(String.init)?.trimmed ?? ""
        if host.isEmpty || !RX("^[\\w.-]+$").test(host) { return [] }
        let https = Int(J.number(s["https_port"])), port = Int(J.number(s["port"])), tls = J.text(s["server_protocol"]).lowercased().contains("https")
        var out: [String] = []
        func add(_ scheme: String, _ p: Int) {
            let u = "\(scheme)://\(host.lowercased())" + (p == 0 || p == (scheme == "https" ? 443 : 80) ? "" : ":\(p)")
            if u != login.server, !out.contains(u) { out.append(u) }
        }
        if tls, https > 0 { add("https", https) }
        if port > 0 { add("http", port) }
        if port == 0, https == 0 { add(tls ? "https" : "http", 0) }
        return out
    }
}

/// Providers send numbers as text, lists as dictionaries and nothing as `false`, so every value is read leniently.
enum J {
    static func dict(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
    static func list(_ v: Any?) -> [Any] {
        if let a = v as? [Any] { return a }
        if let d = v as? [String: Any] { return d.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map(\.value) }
        return []
    }
    static func text(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    static func firstText(_ d: [String: Any], _ keys: [String]) -> String { keys.lazy.map { text(d[$0]) }.first { !$0.isEmpty } ?? "" }
    static func number(_ v: Any?) -> Double {
        if let n = v as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : 0 }
        guard let s = v as? String else { return 0 }
        let d = Double(s) ?? Double(s.trimmed.prefix { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }) ?? 0
        return d.isFinite && abs(d) < 1e15 ? d : 0
    }
    static func picture(_ v: Any?) -> String {
        let s = text((v as? [Any])?.first ?? v).trimmed, l = s.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://") ? s : ""
    }
    private static let yearRX = RX("(19|20)\\d{2}")
    static func year(_ v: Any?) -> Int { yearRX.first(text(v)).flatMap { Int($0.groups[0]) } ?? 0 }
    static func base64(_ v: Any?) -> String { Data(base64Encoded: text(v), options: .ignoreUnknownCharacters).flatMap { String(data: $0, encoding: .utf8) }?.trimmed ?? "" }
}

enum Fetch {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForResource = 600
        return URLSession(configuration: c)
    }()

    /// The answer and its status code. Cancelling the task stops the download.
    static func data(_ r: URLRequest) async throws -> (Data, Int) {
        let box = Box()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                let t = session.dataTask(with: r) { d, resp, err in
                    if let err { c.resume(throwing: (err as? URLError)?.code == .cancelled ? CancellationError() : err) } else { c.resume(returning: (d ?? Data(), (resp as? HTTPURLResponse)?.statusCode ?? 0)) }
                }
                box.start(t)
            }
        } onCancel: { box.cancel() }
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionDataTask?, cancelled = false
        func start(_ t: URLSessionDataTask) { lock.lock(); task = t; let c = cancelled; lock.unlock(); t.resume(); if c { t.cancel() } }
        func cancel() { lock.lock(); cancelled = true; let t = task; lock.unlock(); t?.cancel() }
    }
}
