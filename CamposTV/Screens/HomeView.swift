import Combine
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var settings = false

    var body: some View {
        let lib = model.library, movies = model.trendingMovies, shows = model.trendingSeries
        let feature = mix(movies.isEmpty ? (lib.topMovies.isEmpty ? lib.newMovies : lib.topMovies) : movies, shows.isEmpty ? (lib.topSeries.isEmpty ? lib.newSeries : lib.topSeries) : shows)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if !feature.isEmpty { Hero(entries: feature) }
                ContinueShelf()
                TopTen(title: movies.isEmpty ? "Top Rated Movies" : "Top 10 Movies This Week", entries: movies.isEmpty ? lib.topMovies : movies)
                Shelf("Favorites", Array((model.favorites(.movie) + model.favorites(.series)).prefix(30))) { Poster(entry: $0) }
                let live = model.liveNow
                Shelf("Live Now", live) { ChannelCard(channel: $0, list: live) }
                let services = model.services
                if !services.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Streaming").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: wideColumns, spacing: 12) { ForEach(services) { ServiceTile(service: $0) } }
                    }
                    .padding(.horizontal, Look.edge)
                }
                if let h = Holiday.inSeason() { SeasonShelf(holiday: h) }
                TopTen(title: shows.isEmpty ? "Top Rated Shows" : "Top 10 Shows This Week", entries: shows.isEmpty ? lib.topSeries : shows)
                Shelf("New Movies", Array(lib.newMovies.prefix(24))) { Poster(entry: $0) }
                Shelf("New Shows", Array(lib.newSeries.prefix(24))) { Poster(entry: $0) }
                Shelf("Holidays", Holiday.allCases) { HolidayTile(holiday: $0) }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: feature.isEmpty ? [] : .top)
        .refreshable { await model.refresh() }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { settings = true } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $settings) { SettingsView().environmentObject(model) }
    }

    private func mix(_ a: [Entry], _ b: [Entry]) -> [Entry] {
        var out: [Entry] = []
        for i in 0..<3 { if i < a.count { out.append(a[i]) }; if i < b.count { out.append(b[i]) } }
        return out
    }
}

private struct TopTen: View {
    var title: String
    var entries: [Entry]
    private struct Placed: Identifiable { var place: Int; var entry: Entry; var id: String { entry.key } }
    var body: some View {
        Shelf(title, entries.prefix(10).enumerated().map { Placed(place: $0.offset + 1, entry: $0.element) }) { Poster(entry: $0.entry, place: $0.place) }
    }
}

private struct ContinueShelf: View {
    @EnvironmentObject private var model: AppModel
    private struct Row: Identifiable { var entry: Entry; var progress: Progress; var id: String { entry.key } }

    var body: some View {
        Shelf("Continue Watching", model.continueWatching.map { Row(entry: $0.entry, progress: $0.progress) }) { r in
            let p = r.progress, lead = r.entry.lead
            WideCard(title: r.entry.name,
                     detail: [p.episode.map { "S\($0.season), E\($0.number)" } ?? "", p.duration > 0 ? hoursMinutes(p.duration - p.seconds) + " left" : ""].filter { !$0.isEmpty }.joined(separator: " · "),
                     picture: [p.episode?.picture ?? "", lead.backdrop, lead.poster].first { !$0.isEmpty } ?? "", artwork: r.entry.name, fraction: p.fraction) {
                Task { await model.play(r.entry) }
            }
            .contextMenu { Button("Remove", systemImage: "xmark") { model.removeFromContinue(r.entry) } }
        }
    }
}

private struct Hero: View {
    @EnvironmentObject private var model: AppModel
    var entries: [Entry]
    @State private var at = 0
    @State private var filled: [String: Details] = [:]
    private let timer = Timer.publish(every: 8, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $at) {
            ForEach(Array(entries.enumerated()), id: \.element.key) { i, e in page(e).tag(i) }
        }
        .tabViewStyle(.page(indexDisplayMode: entries.count > 1 ? .always : .never))
        .frame(height: 540)
        .onReceive(timer) { _ in if model.playing == nil { withAnimation { at = entries.isEmpty ? 0 : (at + 1) % entries.count } } }
        .onChange(of: entries.count) { _, n in if at >= n { at = 0 } }
    }

    private func page(_ e: Entry) -> some View {
        let d = filled[e.key], back = e.lead.backdrop.isEmpty ? (d?.backdrop ?? "") : e.lead.backdrop, plot = e.lead.plot.isEmpty ? (d?.plot ?? "") : e.lead.plot
        return ZStack(alignment: .bottom) {
            Picture(address: back.isEmpty ? e.lead.poster : back, name: e.name, pixels: 1400, showName: false)
            LinearGradient(colors: [.clear, .black.opacity(0.5), .black], startPoint: .center, endPoint: .bottom)
            VStack(spacing: 12) {
                Text(e.name).font(.largeTitle.bold()).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                if !plot.isEmpty { Text(plot).font(.subheadline).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center).lineLimit(2) }
                HStack(spacing: 12) {
                    Button { Task { await model.play(e) } } label: { Label("Play", systemImage: "play.fill") }.buttonStyle(MainButton())
                    NavigationLink(value: e) { Text("Details") }.buttonStyle(MainButton(solid: false))
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 24)
            .padding(.bottom, 56)
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .task {
            if filled[e.key] == nil, e.lead.backdrop.isEmpty || e.lead.plot.isEmpty, let x = try? await model.info(e.lead) { filled[e.key] = x }
        }
    }
}
