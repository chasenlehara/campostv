import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.phase {
            case .starting: ProgressView()
            case .signedOut: SignInView(first: true)
            case .loading(let text): LoadingView(text: text)
            case .ready:
                #if DEBUG
                if model.isDemo, let page = UserDefaults.standard.string(forKey: "page") { Preview(page: page) } else { Tabs() }
                #else
                Tabs()
                #endif
            }
        }
        .overlay(alignment: .bottom) {
            if let t = model.toast {
                Text(t).font(.subheadline.weight(.medium)).padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 70)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .fullScreenCover(item: $model.playing) { r in PlayerScreen(request: r, app: model).environmentObject(model) }
    }
}

private struct LoadingView: View {
    @EnvironmentObject private var model: AppModel
    var text: String

    var body: some View {
        VStack(spacing: 18) {
            if let p = model.problem {
                Text("Couldn’t load your library").font(.title3.bold())
                Text(p).foregroundStyle(Look.faint).multilineTextAlignment(.center)
                Button("Try Again") { Task { await model.refresh() } }.buttonStyle(MainButton())
                if let l = model.login {
                    ForEach(model.logins.filter { $0.id != l.id }, id: \.id) { o in Button("Use \(o.host)") { Task { await model.open(o) } }.buttonStyle(MainButton(solid: false)) }
                    Button("Remove This Server") { Task { await model.remove(l) } }.foregroundStyle(Look.faint)
                }
            } else {
                ProgressView().controlSize(.large)
                Text(text).foregroundStyle(Look.faint)
            }
        }
        .padding(32)
    }
}

private struct Tabs: View {
    @State private var tab = UserDefaults.standard.integer(forKey: "tab")
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView().pages() }.tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            NavigationStack { LiveView().pages() }.tabItem { Label("Live TV", systemImage: "tv") }.tag(1)
            NavigationStack { BrowseView(kind: .movie).pages() }.tabItem { Label("Movies", systemImage: "film") }.tag(2)
            NavigationStack { BrowseView(kind: .series).pages() }.tabItem { Label("TV Shows", systemImage: "rectangle.stack") }.tag(3)
            NavigationStack { SearchView().pages() }.tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(4)
        }
    }
}

struct SignInView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var first: Bool
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(first ? "CamposTV" : "Add a Server").font(.largeTitle.bold()).padding(.top, first ? 80 : 30)
                Text("Enter the Xtream details from your TV provider.").foregroundStyle(Look.faint).multilineTextAlignment(.center).padding(.bottom, 14)
                field(TextField("Server address", text: $server).keyboardType(.URL).textContentType(.URL))
                field(TextField("Username", text: $username).textContentType(.username))
                field(SecureField("Password", text: $password).textContentType(.password)).onSubmit(go)
                if let problem { Text(problem).font(.subheadline).foregroundStyle(.red).multilineTextAlignment(.center) }
                Button(action: go) { if busy { ProgressView().tint(.black) } else { Text("Sign In").frame(maxWidth: .infinity) } }
                    .buttonStyle(MainButton()).disabled(busy).padding(.top, 8)
                if first { Button("Look Around with a Demo") { Task { await model.startDemo() } }.foregroundStyle(Look.faint).padding(.top, 8) }
                Text("CamposTV is a player. It doesn’t include or sell any channels, movies or shows. Your login stays on this device and is only sent to your provider.")
                    .font(.footnote).foregroundStyle(Look.faint).multilineTextAlignment(.center).padding(.top, 24)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func field<F: View>(_ f: F) -> some View {
        f.textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 16).frame(minHeight: 50).background(Look.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func go() {
        if busy { return }
        busy = true
        problem = nil
        Task {
            do { try await model.add(server: server, username: username, password: password); if !first { dismiss() } } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

#if DEBUG
/// Opens one page straight away, for the cloud build's screenshots.
private struct Preview: View {
    @EnvironmentObject private var model: AppModel
    var page: String

    var body: some View {
        NavigationStack { content.pages() }.task {
            if page == "player", let e = model.library.movies.first { await model.play(e) }
            if page == "live", let c = model.library.channels.first { model.play(c, in: model.library.channels) }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case "service": ServiceView(service: Service.all[1])
        case "holiday": HolidayView(holiday: .christmas)
        case "movie": if let e = model.library.movies.first { DetailView(entry: e) }
        case "show": if let e = model.library.series.first { DetailView(entry: e) }
        case "settings": SettingsView()
        default: Color.black
        }
    }
}
#endif
