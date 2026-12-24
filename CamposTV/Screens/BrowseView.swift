import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var model: AppModel
    var kind: Kind
    @State private var category = ""

    var body: some View {
        let lib = model.library, cats = lib.categories(kind), all = kind == .movie ? "All Movies" : "All Shows"
        let list = category.isEmpty ? lib.newest(kind) : lib.newest(kind).filter { $0.categories.contains(category) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if category.isEmpty { Shelf("Top Rated", Array(lib.top(kind).prefix(20))) { Poster(entry: $0) } }
                Text(category.isEmpty ? "Recently Added" : cats.first { $0.id == category }?.label ?? "").font(.title3.bold()).padding(.horizontal, Look.edge)
                if list.isEmpty { Nothing(title: "Nothing here yet", text: "Pick another category.") } else {
                    LazyVGrid(columns: posterColumns, spacing: 18) { ForEach(list) { Poster(entry: $0, width: nil) } }.padding(.horizontal, Look.edge)
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle(kind == .movie ? "Movies" : "TV Shows")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Category", selection: $category) {
                        Text(all).tag("")
                        ForEach(cats) { Text($0.label).tag($0.id) }
                    }
                } label: { Label("Category", systemImage: "line.3.horizontal.decrease.circle") }
            }
        }
        .onChange(of: model.login) { _, _ in category = "" }
        .refreshable { await model.refresh() }
    }
}
