import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("compat") private var compat = false
    @State private var adding = false
    @State private var removing: Login?
    @State private var key = ""
    @State private var keyNote = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Servers") {
                    if model.isDemo { Button("Leave the Demo") { dismiss(); Task { await model.leaveDemo() } } }
                    ForEach(model.logins, id: \.id) { l in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(l.host)
                                if l.id == model.login?.id { Text(model.account?.expires.map { "In use · renews " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "In use").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if l.id != model.login?.id { Button("Use") { dismiss(); Task { await model.open(l) } }.buttonStyle(.bordered) }
                            Button("Remove", systemImage: "trash", role: .destructive) { removing = l }.labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    Button("Add a Server") { adding = true }
                }
                if !model.isDemo {
                    Section("Library") {
                        Button { Task { await model.refresh() } } label: {
                            HStack { Text("Refresh Now"); Spacer(); if model.refreshing { ProgressView() } else if let d = model.updated { Text(d.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary) } }
                        }
                        .disabled(model.refreshing)
                    }
                }
                Section {
                    Picker("Show First", selection: Binding(get: { model.saved.language }, set: { model.saved.language = $0; Task { await model.rebuild() } })) {
                        Text("Any Language").tag("any")
                        ForEach(Language.names, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    NavigationLink("Hidden Categories") { HiddenView() }
                    NavigationLink("Streaming Page Names") { NamesView() }
                } header: { Text("What You See") } footer: { Text("Other languages stay in your library. They’re just listed after the one you pick.") }
                Section {
                    Toggle("Use the Second Player First", isOn: $compat)
                } header: { Text("Playback") } footer: { Text("CamposTV switches players by itself when a video won’t open. Turn this on only if videos open with no picture or no sound.") }
                Section {
                    SecureField("TMDB key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Save") { Task { do { try await model.setTMDB(key); keyNote = key.isEmpty ? "Trending is off." : "Trending is on." } catch { keyNote = error.localizedDescription } } }
                    if !keyNote.isEmpty { Text(keyNote).foregroundStyle(.secondary) }
                } header: { Text("Trending") } footer: { Text("Optional. A free key adds this week’s Top 10. This product uses the TMDB API but is not endorsed or certified by TMDB.") }
                Section { NavigationLink("Licenses") { LicensesView() } } footer: { Text("CamposTV is a player. It doesn’t include or sell any channels, movies or shows.") }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $adding) { SignInView(first: false).environmentObject(model).preferredColorScheme(.dark) }
            .confirmationDialog("Remove \(removing?.host ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let l = removing { Task { await model.remove(l) } } }
            } message: { Text("Its login, favorites and resume points are deleted from this device.") }
            .onAppear { key = model.tmdbKey }
        }
        .preferredColorScheme(.dark)
    }
}

private struct HiddenView: View {
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var changed = false

    var body: some View {
        let cats = model.allCategories.filter { text.isEmpty || $0.label.localizedCaseInsensitiveContains(text) }
        List {
            ForEach([(Kind.live, "Channels"), (.movie, "Movies"), (.series, "TV Shows")], id: \.0) { k, name in
                Section(name) {
                    ForEach(cats.filter { $0.kind == k }) { c in
                        Toggle(c.label, isOn: Binding(get: { !(model.saved.hidden ?? []).contains(c.id) }, set: { on in
                            var h = model.saved.hidden ?? []
                            if on { h.remove(c.id) } else { h.insert(c.id) }
                            model.saved.hidden = h
                            changed = true
                        }))
                    }
                }
            }
        }
        .searchable(text: $text)
        .navigationTitle("Hidden Categories")
        .onDisappear { if changed { Task { await model.rebuild() } } }
    }
}

private struct NamesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var text: [String: String] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(Service.all) { s in
                    TextField("Name", text: Binding(get: { text[s.id] ?? model.named(s).name }, set: { text[s.id] = $0 }))
                }
            } footer: { Text("Clear a name to go back to the original.") }
        }
        .navigationTitle("Streaming Page Names")
        .onDisappear { for s in Service.all { if let t = text[s.id] { model.rename(s, to: t) } } }
    }
}

private struct LicensesView: View {
    var body: some View {
        ScrollView {
            Text("The second player is VLCKit by VideoLAN, used under the GNU Lesser General Public License, version 2.1 or later. Its source code is at code.videolan.org/videolan/VLCKit and the license is at gnu.org/licenses/old-licenses/lgpl-2.1.html.")
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Licenses")
    }
}
