import SwiftUI

struct LiveView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("livePick") private var pick = "all"

    var body: some View {
        let lib = model.library, cats = lib.categories(.live)
        var pills: [(id: String, name: String)] = [("all", "All"), ("local", "Local")]
        let favorites = model.favoriteChannels, recent = model.recentChannels
        let _ = { if !favorites.isEmpty { pills.append(("fav", "Favorites")) }; if !recent.isEmpty { pills.append(("recent", "Recent")) }; pills += cats.map { (id: $0.id, name: $0.label) } }()
        let chosen = pills.contains { $0.id == pick } ? pick : "all"
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: []) {
                Pills(items: pills, picked: Binding(get: { chosen }, set: { pick = $0 }))
                if chosen == "local" { local(lib.locals) } else {
                    let list = chosen == "fav" ? favorites : chosen == "recent" ? recent : chosen == "all" ? lib.channels : lib.channels.filter { $0.category == chosen }
                    if list.isEmpty { Nothing(title: "No channels here", text: "Pick another category above.") } else {
                        LazyVGrid(columns: wideColumns, spacing: 18) { ForEach(list) { ChannelCard(channel: $0, list: list, width: nil) } }.padding(.horizontal, Look.edge)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle("Live TV")
        .refreshable { await model.refresh() }
    }

    @ViewBuilder private func local(_ stations: [LocalStation]) -> some View {
        if stations.isEmpty { Nothing(title: "No local stations found", text: "Go to All, touch and hold a channel, then choose Add to Local.") } else {
            let list = stations.map { $0.feeds[0] }
            LazyVGrid(columns: wideColumns, spacing: 18) { ForEach(stations) { ChannelCard(channel: $0.feeds[0], name: $0.name, feeds: $0.feeds, list: list, width: nil) } }.padding(.horizontal, Look.edge)
        }
    }
}
