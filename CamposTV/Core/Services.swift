import Foundation

/// A page that gathers what your provider files under one streaming service. Names are only labels: change them in Settings.
struct Service: Identifiable, Hashable {
    var id: String
    var name: String
    var category: RX        // matches the provider's category names
    var tmdb: RX?           // matches The Movie Database's name for the service
    var hue: Double

    static func == (a: Service, b: Service) -> Bool { a.id == b.id && a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(id) }

    static let all: [Service] = [
        make("flix", "Flix", "netflix|\\bNF\\b", "^netflix", 0.99),
        make("mouse", "The Mouse", "disney|\\bD\\+|\\bDSNP\\b", "^disney plus", 0.62),
        make("greenh", "Green H", "hulu", "^hulu", 0.41),
        make("redapple", "Red Apple", "apple\\s*tv|\\bA(TV)?\\+", "^apple tv( plus|\\+)?$", 0.01),
        make("bird", "The Bird", "peacock|\\bPCOK\\b", "^peacock", 0.13),
        make("bigm", "Big M", "\\bhbo\\b|\\bmax\\b", "^(hbo )?max$", 0.7),
        make("smile", "The Smile", "amazon|\\bprime\\b|\\bAMZN?\\b", "^amazon prime video", 0.54),
        make("mountain", "The Mountain", "paramount|\\bP\\+", "^paramount", 0.58),
        make("sports", "Sports Desk", "\\bespn\\b", nil, 0.06),
    ]
    private static func make(_ id: String, _ name: String, _ category: String, _ tmdb: String?, _ hue: Double) -> Service {
        Service(id: id, name: name, category: RX(category, ignoreCase: true), tmdb: tmdb.map { RX($0, ignoreCase: true) }, hue: hue)
    }

    struct Contents { var channels: [Channel] = []; var movies: [Entry] = []; var series: [Entry] = []
        var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty } }
}

extension Library {
    func contents(of s: Service) -> Service.Contents {
        let ids = Set(categories.filter { s.category.test($0.name) }.map(\.id))
        var out = Service.Contents()
        out.channels = channels.filter { ids.contains($0.category) || (s.id == "sports" && s.category.test($0.name)) }
        if !ids.isEmpty {
            out.movies = newMovies.filter { !$0.categories.isDisjoint(with: ids) }
            out.series = newSeries.filter { !$0.categories.isDisjoint(with: ids) }
        }
        return out
    }
}
