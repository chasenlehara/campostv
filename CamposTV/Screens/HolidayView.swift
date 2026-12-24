import SwiftUI

extension Holiday {
    var colors: [Color] { self == .christmas ? [Color(red: 0.64, green: 0.09, blue: 0.16), Color(red: 0.06, green: 0.36, blue: 0.23)] : [Color(red: 0.71, green: 0.31, blue: 0.06), Color(red: 0.23, green: 0.09, blue: 0.4)] }
}

struct HolidayTile: View {
    var holiday: Holiday
    var body: some View {
        NavigationLink(value: holiday) {
            Text(holiday.name).font(.title2.bold()).frame(width: 220, height: 124)
                .background(LinearGradient(colors: holiday.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// The row on Home while a holiday is near.
struct SeasonShelf: View {
    @EnvironmentObject private var model: AppModel
    var holiday: Holiday
    @State private var movies: [Entry] = []

    var body: some View {
        Shelf("\(holiday.name) Movies", movies, more: AnyView(NavigationLink("See All", value: holiday))) { Poster(entry: $0) }
            .task(id: model.updated) {
                let lib = model.library, lists = model.lists, h = holiday
                movies = await Task.detached { Array(lists.movieRows(h, in: lib).flatMap { $0.entries.prefix(12) }.prefix(40)) }.value
            }
    }
}

struct HolidayView: View {
    @EnvironmentObject private var model: AppModel
    var holiday: Holiday
    private struct Row: Identifiable { var name: String; var entries: [Entry]; var id: String { name } }
    @State private var rows: [Row] = []
    @State private var only = ""

    var body: some View {
        let all = model.holidayEpisodes[holiday] ?? [], left = model.holidaysLeft ?? 0
        let shows = all.reduce(into: [(id: String, name: String)]()) { l, e in if !l.contains(where: { $0.id == e.showKey }) { l.append((id: e.showKey, name: e.showName)) } }
        let list = only.isEmpty ? all : all.filter { $0.showKey == only }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                Text(holiday.name).font(.system(size: 44, weight: .bold)).frame(maxWidth: .infinity, minHeight: 230, alignment: .bottomLeading).padding(Look.edge)
                    .background(LinearGradient(colors: holiday.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                ForEach(rows) { r in Shelf(r.name, r.entries) { Poster(entry: $0) } }
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(holiday.name) Episodes").font(.title2.bold())
                    Text(left > 0 ? "Looking through your shows. \(left) to go" : all.isEmpty ? "Your provider doesn’t seem to carry these shows." : "\(all.count) episodes from \(shows.count) show" + (shows.count == 1 ? "" : "s"))
                        .font(.subheadline).foregroundStyle(Look.faint)
                    if !list.isEmpty {
                        HStack(spacing: 12) {
                            Button("Play All") { model.play(list, from: 0) }.buttonStyle(MainButton())
                            Button("Shuffle") { model.play(list.shuffled(), from: 0) }.buttonStyle(MainButton(solid: false))
                        }
                    }
                }
                .padding(.horizontal, Look.edge)
                if shows.count > 1 { Pills(items: [(id: "", name: "All Shows")] + shows, picked: $only) }
                LazyVGrid(columns: wideColumns, spacing: 18) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, h in
                        let p = model.saved.progress["e" + h.episode.id]
                        WideCard(title: h.episode.name, detail: "\(h.showName) · S\(h.episode.season), E\(h.episode.number)", picture: h.picture, artwork: h.showName, fraction: p?.fraction ?? 0, seen: p?.done ?? false, width: nil) { model.play(list, from: i) }
                    }
                }
                .padding(.horizontal, Look.edge)
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            let lib = model.library, lists = model.lists, h = holiday
            rows = await Task.detached { lists.movieRows(h, in: lib) }.value.map { Row(name: $0.name, entries: $0.entries) }
            model.loadHolidays()
        }
    }
}
