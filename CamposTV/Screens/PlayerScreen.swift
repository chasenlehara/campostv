import AVKit
import SwiftUI

struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var player: PlayerModel
    @State private var controls = true
    @State private var hide: Task<Void, Never>?
    @State private var drag: Double?
    @State private var info = false
    @State private var wide = false

    init(request: PlayRequest, app: AppModel) { _player = StateObject(wrappedValue: PlayerModel(request, app: app)) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let e = player.engine { VideoSurface(view: e.view).id(ObjectIdentifier(e)).ignoresSafeArea().accessibilityHidden(true) }
            Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { controls ? conceal() : reveal() }
                .accessibilityLabel(controls ? "Hide controls" : "Show controls").accessibilityAddTraits(.isButton)
            if case .failed(let why, let log) = player.stage { failure(why, log) } else {
                if player.waiting || player.stage == .opening, !controls { ProgressView().controlSize(.large) }
                if controls { overlay.transition(.opacity) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: controls)
        .statusBarHidden(!controls)
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .onAppear { player.begin(); reveal() }
        .onDisappear { hide?.cancel(); player.end(); rotate(false) }
        .onChange(of: player.stage) { _, _ in reveal() }
        .onChange(of: player.finished) { _, done in if done { dismiss() } }
    }

    // MARK: Controls

    private func reveal() {
        controls = true
        hide?.cancel()
        hide = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled, player.stage == .playing, !player.paused, drag == nil, !UIAccessibility.isVoiceOverRunning { controls = false }
        }
    }
    private func conceal() { hide?.cancel(); controls = false }

    private var overlay: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                round("xmark", "Close") { dismiss() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.item.title).font(.headline).lineLimit(1)
                    Text(player.item.subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .padding(.top, 3)
                Spacer(minLength: 0)
                AirPlay().frame(width: 44, height: 44).background(.white.opacity(0.16), in: Circle()).accessibilityLabel("AirPlay")
                round(wide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", wide ? "Upright" : "Turn sideways") { rotate(!wide) }
            }
            Spacer()
            HStack(spacing: 34) {
                big(player.isLive ? "chevron.down" : "backward.end.fill", player.isLive ? "Previous channel" : "Previous episode", 24) { player.move(-1) }.opacity(player.hasPrevious ? 1 : 0).disabled(!player.hasPrevious)
                if !player.isLive { big("gobackward.10", "Back 10 seconds", 30) { player.seek(player.position - 10) } }
                ZStack {
                    if player.waiting || player.stage == .opening { ProgressView().controlSize(.large) } else {
                        big(player.paused ? "play.fill" : "pause.fill", player.paused ? "Play" : "Pause", 44) { player.toggle() }
                    }
                }
                .frame(width: 64, height: 64)
                if !player.isLive { big("goforward.10", "Forward 10 seconds", 30) { player.seek(player.position + 10) } }
                big(player.isLive ? "chevron.up" : "forward.end.fill", player.isLive ? "Next channel" : "Next episode", 24) { player.move(1) }.opacity(player.hasNext ? 1 : 0).disabled(!player.hasNext)
            }
            Spacer()
            HStack(spacing: 12) {
                if player.isLive {
                    Label("Live", systemImage: "circle.fill").font(.footnote.bold()).labelStyle(LiveLabel())
                    Spacer()
                } else {
                    Text(clock(drag ?? player.position)).monospacedDigit()
                    Slider(value: Binding(get: { min(drag ?? player.position, length) }, set: { drag = $0 }), in: 0...length) { on in
                        if on { hide?.cancel() } else if let d = drag { player.seek(d); drag = nil; reveal() }
                    }
                    .disabled(player.duration <= 0)
                    .accessibilityLabel("Position")
                    .accessibilityValue(clock(player.position))
                    Text(player.duration > 0 ? "-" + clock(player.duration - (drag ?? player.position)) : "--:--").monospacedDigit()
                }
                tracks
            }
            .font(.footnote)
        }
        .padding(20)
        .background { Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false) }
    }

    private var length: Double { max(1, player.duration) }

    @ViewBuilder private var tracks: some View {
        if player.audio.count > 1 || !player.subtitles.isEmpty {
            Menu {
                if !player.subtitles.isEmpty {
                    Picker("Subtitles", selection: Binding(get: { player.engine?.subtitleTrack ?? -1 }, set: { player.choose(subtitle: $0) })) {
                        Text("Subtitles Off").tag(-1)
                        ForEach(player.subtitles) { Text($0.name).tag($0.id) }
                    }
                }
                if player.audio.count > 1 {
                    Picker("Audio", selection: Binding(get: { player.engine?.audioTrack ?? -1 }, set: { player.choose(audio: $0) })) {
                        ForEach(player.audio) { Text($0.name).tag($0.id) }
                    }
                }
            } label: { Image(systemName: "captions.bubble").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel("Subtitles and audio")
        }
    }

    private func round(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button { act(); reveal() } label: { Image(systemName: icon).font(.body.bold()).frame(width: 44, height: 44).background(.white.opacity(0.16), in: Circle()) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func big(_ icon: String, _ name: String, _ size: CGFloat, _ act: @escaping () -> Void) -> some View {
        Button { act(); reveal() } label: { Image(systemName: icon).font(.system(size: size, weight: .semibold)).frame(minWidth: 48, minHeight: 48) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func rotate(_ on: Bool) {
        if on == wide { return }
        wide = on
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: on ? .landscapeRight : .portrait))
    }

    // MARK: When it won't play

    private func failure(_ why: String, _ log: String) -> some View {
        VStack(spacing: 16) {
            Text(player.isLive ? "Channel unavailable" : "Can’t play this right now").font(.title2.bold())
            Text(why).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Try Again") { player.retry() }.buttonStyle(MainButton())
                Button("Close") { dismiss() }.buttonStyle(MainButton(solid: false))
            }
            if player.isLive, player.hasNext { Button("Next Channel") { player.move(1) } }
            Button(info ? "Hide Details" : "Details") { info.toggle() }.font(.footnote).foregroundStyle(.white.opacity(0.6))
            if info { Text(log).font(.caption.monospaced()).foregroundStyle(.white.opacity(0.6)).textSelection(.enabled) }
        }
        .frame(maxWidth: 460)
        .padding(28)
    }
}

private struct LiveLabel: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 6) { c.icon.font(.system(size: 8)).foregroundStyle(.red); c.title } }
}

private struct VideoSurface: UIViewRepresentable {
    var view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ v: UIView, context: Context) {}
}

private struct AirPlay: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
