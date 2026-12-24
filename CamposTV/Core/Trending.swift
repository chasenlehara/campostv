import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Optional: this week's real trending list from The Movie Database, using your own free key.
struct Trending {
    struct Hit: Hashable { var kind: Kind; var tmdb: Int; var names: [String]; var year: Int; var backdrop: String; var plot: String }
    var key: String

    private func get(_ path: String, _ more: [String: String] = [:], page: Int = 1) async throws -> [String: Any] {
        let bearer = key.count > 60
        var c = URLComponents(string: "https://api.themoviedb.org/3/" + path)!
        c.queryItems = [URLQueryItem(name: "page", value: String(page))] + more.map { URLQueryItem(name: $0.key, value: $0.value) } + (bearer ? [] : [URLQueryItem(name: "api_key", value: key)])
        var r = URLRequest(url: c.url!, timeoutInterval: 15)
        if bearer { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let (d, code) = try await Fetch.data(r)
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw AppError(code == 401 ? "That TMDB key wasn’t accepted." : "TMDB isn’t responding right now.")
        }
        return j
    }

    func check() async throws { _ = try await get("configuration") }

    func week(_ kind: Kind) async throws -> [Hit] {
        var out: [Hit] = []
        for p in 1...3 { out += Self.read(try await get("trending/\(kind == .movie ? "movie" : "tv")/week", page: p), kind) }
        return out
    }

    static func read(_ j: [String: Any], _ kind: Kind) -> [Hit] {
        J.list(j["results"]).compactMap(J.dict).map { o in
            let b = J.text(o["backdrop_path"])
            return Hit(kind: kind, tmdb: Int(J.number(o["id"])), names: ["title", "name", "original_title", "original_name"].map { J.text(o[$0]) }.filter { !$0.isEmpty },
                       year: J.year(J.firstText(o, ["release_date", "first_air_date"])), backdrop: b.isEmpty ? "" : "https://image.tmdb.org/t/p/w1280" + b, plot: J.text(o["overview"]))
        }
    }
}
