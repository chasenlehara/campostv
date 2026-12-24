import Foundation

enum Kind: String, Codable, Hashable { case live = "l", movie = "m", series = "s", episode = "e" }

struct Category: Codable, Hashable, Identifiable {
    var id: String
    var kind: Kind
    var name: String
    var label = ""
}

struct Channel: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var raw: String        // the provider's full name and guide code, for search and local stations
    var quality: String
    var logo: String
    var category: String
    var number: Double
    var guide: String
}

/// One movie or show exactly as the provider lists it.
struct Title: Codable, Hashable, Identifiable {
    var id: Int
    var kind: Kind
    var name: String
    var also: String = ""
    var language: String = ""
    var year = 0
    var quality = ""
    var poster = ""
    var backdrop = ""
    var plot = ""
    var genre = ""
    var category = ""
    var rating = 0.0
    var added = 0.0
    var ext = "mp4"
    var tmdb = 0
}

struct Episode: Codable, Hashable, Identifiable {
    var id: String
    var season: Int
    var number: Int
    var name: String
    var ext: String
    var picture = ""
    var plot = ""
    var duration = 0.0
}

struct Details: Codable, Hashable {
    var backdrop = ""
    var plot = ""
    var genre = ""
    var cast = ""
    var director = ""
    var duration = 0.0
    var rating = 0.0
    var year = 0
    var ext = ""
    var episodes: [Episode] = []
    var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }
}

struct Programme: Hashable, Identifiable {
    var title: String
    var about: String
    var start: Date
    var end: Date
    var id: Double { start.timeIntervalSince1970 }
}

struct Catalog: Codable {
    static let current = 1
    var version = Catalog.current
    var date = Date()
    var partial = false
    var categories: [Category] = []
    var channels: [Channel] = []
    var movies: [Title] = []
    var series: [Title] = []
}
