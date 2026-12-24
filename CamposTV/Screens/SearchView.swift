import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var results = Library.Results()
    @State private var searched = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if text.trimmed.isEmpty { Nothing(title: "Find something to watch", text: "Search channels, movies and shows. Call letters like KTLA work too.") } else if results.isEmpty, searched == text { Nothing(title: "No results", text: "Nothing matches “\(text)”.") } else {
                    let stations = results.stations.map { $0.feeds[0] }
                    Shelf("Local", results.stations) { ChannelCard(channel: $0.feeds[0], name: $0.name, feeds: $0.feeds, list: stations) }
                    Shelf("Channels", results.channels) { ChannelCard(channel: $0, list: results.channels) }
                    Shelf("Movies", results.movies) { Poster(entry: $0) }
                    Shelf("TV Shows", results.series) { Poster(entry: $0) }
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle("Search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Channels, movies, shows")
        .autocorrectionDisabled()
        .task(id: text) {
            guard (try? await Task.sleep(nanoseconds: 180_000_000)) != nil else { return }
            let lib = model.library, q = text
            let r = await Task.detached { lib.search(q) }.value
            if !Task.isCancelled { results = r; searched = q }
        }
    }
}
