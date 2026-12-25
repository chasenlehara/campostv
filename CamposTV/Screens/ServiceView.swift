import SwiftUI

extension Service {
    var colors: [Color] { [Color(hue: hue, saturation: 0.78, brightness: 0.62), Color(hue: hue, saturation: 0.85, brightness: 0.26)] }
}

struct ServiceTile: View {
    var service: Service
    var body: some View {
        NavigationLink(value: service) {
            Text(service.name).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6).padding(12).frame(maxWidth: .infinity, minHeight: 88)
                .background(LinearGradient(colors: service.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

struct ServiceView: View {
    @EnvironmentObject private var model: AppModel
    var service: Service
    @State private var contents: Service.Contents?
    @State private var movies: [Entry] = []
    @State private var series: [Entry] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                Text(service.name).font(.system(size: 44, weight: .bold)).frame(maxWidth: .infinity, minHeight: 230, alignment: .bottomLeading).padding(Look.edge)
                    .background(LinearGradient(colors: [service.colors[0], .black], startPoint: .top, endPoint: .bottom))
                Shelf("Popular Shows", Array(series.prefix(30))) { Poster(entry: $0) }
                Shelf("Popular Movies", Array(movies.prefix(30))) { Poster(entry: $0) }
                if let c = contents {
                    Shelf("Channels", Array(c.channels.prefix(30))) { ChannelCard(channel: $0, list: c.channels) }
                    Shelf("Shows", Array(c.series.prefix(60))) { Poster(entry: $0) }
                    Shelf("Movies", Array(c.movies.prefix(60))) { Poster(entry: $0) }
                    if c.isEmpty, movies.isEmpty, series.isEmpty { Nothing(title: "Nothing here yet", text: "Your provider doesn’t have a category for this one.") }
                } else { ProgressView().frame(maxWidth: .infinity).padding(40) }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            contents = await model.contents(of: service)
            let p = await model.popular(on: service)
            movies = p.movies
            series = p.series
        }
    }
}
