import SwiftUI

enum Look {
    static let card = Color.white.opacity(0.09)
    static let faint = Color.white.opacity(0.6)
    static let edge: CGFloat = 20
}

func hoursMinutes(_ s: Double) -> String {
    let m = Int((s / 60).rounded())
    return m >= 60 ? "\(m / 60) hr" + (m % 60 > 0 ? " \(m % 60) min" : "") : "\(m) min"
}

func clock(_ s: Double) -> String {
    let t = max(0, Int(s)), h = t / 3600, m = t % 3600 / 60, x = String(format: "%02d", t % 60)
    return h > 0 ? "\(h):" + String(format: "%02d", m) + ":" + x : "\(m):" + x
}

struct MainButton: ButtonStyle {
    var solid = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.headline)
            .padding(.horizontal, 22)
            .frame(minHeight: 46)
            .foregroundStyle(solid ? Color.black : Color.white)
            .background(solid ? Color.white : Color.white.opacity(0.18), in: Capsule())
            .opacity(c.isPressed ? 0.7 : 1)
    }
}

/// A titled row that scrolls sideways. Shows nothing when it has nothing.
struct Shelf<Item: Identifiable, Card: View>: View {
    var title: String
    var items: [Item]
    var more: AnyView?
    @ViewBuilder var card: (Item) -> Card

    init(_ title: String, _ items: [Item], more: AnyView? = nil, @ViewBuilder card: @escaping (Item) -> Card) {
        self.title = title
        self.items = items
        self.more = more
        self.card = card
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let more { more.font(.subheadline).foregroundStyle(Look.faint) }
                }
                .padding(.horizontal, Look.edge)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) { ForEach(items) { card($0) } }
                        .padding(.horizontal, Look.edge)
                }
            }
        }
    }
}

/// A movie or show poster that opens its page.
struct Poster: View {
    @EnvironmentObject private var model: AppModel
    var entry: Entry
    var place: Int?
    var width: CGFloat? = 118

    var body: some View {
        NavigationLink(value: entry) {
            VStack(alignment: .leading, spacing: 6) {
                Picture(address: entry.lead.poster, name: entry.name)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .frame(width: width)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topTrailing) {
                        if entry.lead.quality == "4K" { Text("4K").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule()).padding(6) }
                    }
                HStack(alignment: .top, spacing: 8) {
                    if let place { Text("\(place)").font(.title2.bold()) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).font(.footnote.weight(.medium)).lineLimit(1)
                        Text(entry.lead.year > 0 ? String(entry.lead.year) : " ").font(.caption).foregroundStyle(Look.faint)
                    }
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.isFavorite(entry.key) ? "Remove from Favorites" : "Add to Favorites", systemImage: "star") { model.toggleFavorite(entry.key) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((place.map { "Number \($0), " } ?? "") + entry.name)
        .accessibilityAddTraits(.isButton)
    }
}

/// A channel card with what's on now.
struct ChannelCard: View {
    @EnvironmentObject private var model: AppModel
    var channel: Channel
    var name: String?
    var feeds: [Channel] = []
    var list: [Channel]
    var width: CGFloat? = 200
    @State private var now: Programme?

    var body: some View {
        Button { model.play(channel, in: list) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    Look.card
                    Picture(address: channel.logo, name: name ?? channel.name, pixels: 400, fit: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let now {
                        ProgressView(value: min(1, max(0, Date().timeIntervalSince(now.start) / max(1, now.end.timeIntervalSince(now.start)))))
                            .tint(.red).padding(8)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(width: width)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if model.isFavorite("l\(channel.id)") { Image(systemName: "star.fill").font(.caption).padding(8) }
                }
                Text(name ?? channel.name).font(.footnote.weight(.medium)).lineLimit(1)
                Text(now?.title ?? channel.quality).font(.caption).foregroundStyle(Look.faint).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.isFavorite("l\(channel.id)") ? "Remove from Favorites" : "Add to Favorites", systemImage: "star") { model.toggleFavorite("l\(channel.id)") }
            Button(model.isLocal(channel) ? "Remove from Local" : "Add to Local", systemImage: "mappin") { model.setLocal(feeds.isEmpty ? [channel] : feeds, !model.isLocal(channel)) }
            if feeds.count > 1 {
                Menu("Other Feeds") { ForEach(feeds) { f in Button("\(f.quality) · \(f.name)") { model.play(f, in: feeds) } } }
            }
        }
        .task(id: channel.id) {
            guard (try? await Task.sleep(nanoseconds: 350_000_000)) != nil else { return } // skip cards that only fly past
            let t = Date()
            now = await model.guide(channel).first { $0.start <= t && $0.end > t }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name ?? channel.name, now?.title ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

/// A wide card for episodes and Continue Watching.
struct WideCard: View {
    var title: String
    var detail: String
    var picture: String
    var artwork: String
    var fraction = 0.0
    var seen = false
    var width: CGFloat? = 240
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Picture(address: picture, name: artwork, pixels: 640, showName: false)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: width)
                    .overlay(alignment: .bottom) { if fraction > 0, !seen { ProgressView(value: fraction).tint(.white).padding(8) } }
                    .overlay(alignment: .topTrailing) { if seen { Image(systemName: "checkmark.circle.fill").padding(8) } }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(title).font(.footnote.weight(.medium)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(Look.faint).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)" + (seen ? ", watched" : ""))
        .accessibilityAddTraits(.isButton)
    }
}

struct Pill: View {
    var text: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(text, action: action)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .frame(minHeight: 38)
            .foregroundStyle(on ? Color.black : Color.white)
            .background(on ? Color.white : Look.card, in: Capsule())
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Pills: View {
    var items: [(id: String, name: String)]
    @Binding var picked: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) { ForEach(items, id: \.id) { i in Pill(text: i.name, on: picked == i.id) { picked = i.id } } }
                .padding(.horizontal, Look.edge)
        }
        .frame(height: 42)
    }
}

struct Nothing: View {
    var title: String
    var text: String
    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.title3.bold())
            Text(text).font(.subheadline).foregroundStyle(Look.faint).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 60)
    }
}

let posterColumns = [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)]
let wideColumns = [GridItem(.adaptive(minimum: 158, maximum: 280), spacing: 14, alignment: .top)]

extension View {
    /// Every tab can open the same pages.
    func pages() -> some View {
        navigationDestination(for: Entry.self) { DetailView(entry: $0) }
            .navigationDestination(for: Holiday.self) { HolidayView(holiday: $0) }
            .navigationDestination(for: Service.self) { ServiceView(service: $0) }
    }
}
