import SwiftUI

struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    var entry: Entry
    @State private var details: Details?
    @State private var problem: String?
    @State private var season: Int?
    @State private var version = 0

    private var title: Title { entry.versions.indices.contains(version) ? entry.versions[version] : entry.lead }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                header
                if entry.kind == .series { episodes }
                Shelf("More Like This", model.library.similar(to: entry)) { Poster(entry: $0) }
                facts
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.toggleFavorite(entry.key) } label: { Image(systemName: model.isFavorite(entry.key) ? "star.fill" : "star") }
                    .accessibilityLabel(model.isFavorite(entry.key) ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .task(id: title.id) { await load() }
    }

    private func load() async {
        problem = nil
        do {
            let d = try await model.info(title)
            details = d
            let current = model.nextUp(entry, d.episodes)?.season
            if season == nil || !d.seasons.contains(season ?? 0) { season = current ?? d.seasons.first }
        } catch is CancellationError {} catch { problem = error.localizedDescription }
    }

    private var header: some View {
        let l = entry.lead, d = details, back = [l.backdrop, d?.backdrop ?? "", l.poster].first { !$0.isEmpty } ?? "", plot = l.plot.isEmpty ? (d?.plot ?? "") : l.plot
        let genre = (l.genre.isEmpty ? (d?.genre ?? "") : l.genre).split(whereSeparator: { ",/".contains($0) }).prefix(2).map { String($0).trimmed }.joined(separator: ", ")
        let facts = [genre, l.year > 0 ? String(l.year) : "", d.map { $0.duration > 0 ? hoursMinutes($0.duration) : "" } ?? "",
                     d.map { $0.seasons.isEmpty ? "" : "\($0.seasons.count) season" + ($0.seasons.count == 1 ? "" : "s") } ?? "", l.rating > 0 ? String(format: "★ %.1f", l.rating) : "", l.quality].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 14) {
            Picture(address: back, name: entry.name, pixels: 1400, showName: false)
                .frame(height: 380)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay { LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom) }
            VStack(alignment: .leading, spacing: 14) {
                Text(entry.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(facts.joined(separator: " · ")).font(.subheadline).foregroundStyle(Look.faint)
                Button { Task { await model.play(entry, version: title) } } label: { Label(playText, systemImage: "play.fill").frame(maxWidth: 360) }.buttonStyle(MainButton())
                if !plot.isEmpty { Text(plot).font(.body).foregroundStyle(.white.opacity(0.85)) }
                if entry.versions.count > 1 {
                    Picker("Version", selection: $version) {
                        ForEach(entry.versions.indices, id: \.self) { i in Text(name(entry.versions[i], i)).tag(i) }
                    }
                    .pickerStyle(.menu)
                }
            }
            .padding(.horizontal, Look.edge)
            .padding(.top, -70)
        }
    }

    private func name(_ t: Title, _ i: Int) -> String {
        let cat = model.library.categories.first { $0.id == t.category }?.label ?? "Version \(i + 1)"
        return [Language.name(t.language), t.quality, cat].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var playText: String {
        let p = model.saved.progress[entry.key]
        if entry.kind == .movie { return p?.canResume == true ? "Resume" : "Play" }
        guard p?.episode != nil, let e = details.flatMap({ model.nextUp(entry, $0.episodes) }) else { return "Play" }
        return "Play S\(e.season) E\(e.number)"
    }

    @ViewBuilder private var episodes: some View {
        if let d = details {
            if d.episodes.isEmpty { Nothing(title: "No episodes yet", text: "Your provider hasn’t added any.") } else {
                VStack(alignment: .leading, spacing: 14) {
                    if d.seasons.count > 1 {
                        Pills(items: d.seasons.map { (id: String($0), name: $0 == 0 ? "Specials" : "Season \($0)") }, picked: Binding(get: { String(season ?? 1) }, set: { season = Int($0) }))
                    } else { Text("Episodes").font(.title3.bold()).padding(.horizontal, Look.edge) }
                    LazyVGrid(columns: wideColumns, spacing: 18) {
                        ForEach(d.episodes.filter { $0.season == season }) { e in
                            let p = model.saved.progress["e" + e.id]
                            WideCard(title: "\(e.number). \(e.name)", detail: e.duration > 0 ? hoursMinutes(e.duration) : e.plot, picture: e.picture.isEmpty ? (d.backdrop.isEmpty ? entry.lead.poster : d.backdrop) : e.picture,
                                     artwork: entry.name + e.id, fraction: p?.fraction ?? 0, seen: p?.done ?? false, width: nil) { model.play(e, of: entry, all: d.episodes) }
                        }
                    }
                    .padding(.horizontal, Look.edge)
                }
            }
        } else if let problem {
            VStack(spacing: 0) {
                Nothing(title: "Couldn’t load episodes", text: problem)
                Button("Try Again") { Task { await load() } }.buttonStyle(MainButton(solid: false))
            }
            .frame(maxWidth: .infinity)
        } else { ProgressView().frame(maxWidth: .infinity).padding(40) }
    }

    @ViewBuilder private var facts: some View {
        if let d = details {
            VStack(alignment: .leading, spacing: 14) {
                ForEach([("Cast", d.cast), ("Director", d.director)].filter { !$0.1.isEmpty }, id: \.0) { f in
                    VStack(alignment: .leading, spacing: 2) { Text(f.0).font(.footnote.bold()).foregroundStyle(Look.faint); Text(f.1).font(.subheadline) }
                }
            }
            .padding(.horizontal, Look.edge)
        }
    }
}
