import Foundation

struct Progress: Codable, Hashable {
    var seconds = 0.0
    var duration = 0.0
    var date = Date()
    var done = false
    var hidden = false          // taken off Continue Watching, but the place is kept
    var episode: Mark?          // for a show: which episode you're on
    struct Mark: Codable, Hashable { var id: String; var season: Int; var number: Int; var picture: String }

    var canResume: Bool { !done && seconds > 30 }
    var fraction: Double { duration > 0 ? min(1, max(0, seconds / duration)) : 0 }
}

struct ChannelUse: Codable, Hashable { var count = 0; var last = Date.distantPast }

/// Everything you change yourself. Kept on the phone, one file per provider login.
struct Saved: Codable, Equatable {
    var favorites: [String: Date] = [:]        // "l12", "m:title|2024", "s:title|2024"
    var progress: [String: Progress] = [:]     // title keys, and "e<id>" for episodes
    var channels: [Int: ChannelUse] = [:]
    var hidden: Set<String>?                   // category ids; nil until the first library arrives
    var localAdd: Set<Int> = []
    var localRemove: Set<Int> = []
    var language = "en"

    init() {}
    init(from d: Decoder) throws { // a missing or damaged part never loses the rest
        let c = try d.container(keyedBy: CodingKeys.self)
        favorites = (try? c.decode([String: Date].self, forKey: .favorites)) ?? [:]
        progress = (try? c.decode([String: Progress].self, forKey: .progress)) ?? [:]
        channels = (try? c.decode([Int: ChannelUse].self, forKey: .channels)) ?? [:]
        hidden = try? c.decode(Set<String>.self, forKey: .hidden)
        localAdd = (try? c.decode(Set<Int>.self, forKey: .localAdd)) ?? []
        localRemove = (try? c.decode(Set<Int>.self, forKey: .localRemove)) ?? []
        language = (try? c.decode(String.self, forKey: .language)) ?? "en"
    }

    /// Notes how far you got. Finishing means the last 5%.
    mutating func watched(_ key: String, show: String?, episode: Episode?, seconds: Double, duration: Double, ended: Bool) {
        if !ended, seconds < 5 { return }
        let done = ended || (duration > 0 && seconds > duration * 0.95)
        progress[key] = Progress(seconds: seconds, duration: duration, date: Date(), done: done)
        if let show, let e = episode {
            progress[show] = Progress(seconds: seconds, duration: duration, date: Date(), episode: .init(id: e.id, season: e.season, number: e.number, picture: e.picture))
        }
    }
}
