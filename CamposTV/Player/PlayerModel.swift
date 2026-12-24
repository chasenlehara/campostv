import AVFoundation
import SwiftUI

/// Runs one play session: finds an address that works, reconnects if it drops, and keeps your place.
@MainActor
final class PlayerModel: ObservableObject {
    enum Stage: Equatable { case opening, playing, failed(String, String) }

    @Published private(set) var stage = Stage.opening
    @Published private(set) var engine: (any VideoEngine)?
    @Published private(set) var index: Int
    @Published private(set) var position = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var waiting = false
    @Published private(set) var paused = false
    @Published private(set) var audio: [Track] = []
    @Published private(set) var subtitles: [Track] = []
    @Published private(set) var finished = false

    let items: [PlayItem]
    private unowned let app: AppModel
    private var run: Task<Void, Never>?
    private var log: [String] = []
    private var lastSave = Date.distantPast

    init(_ r: PlayRequest, app: AppModel) {
        items = r.items
        index = r.index
        self.app = app
    }

    var item: PlayItem { items[index] }
    var isLive: Bool { item.kind == .live }
    var hasNext: Bool { index + 1 < items.count || (isLive && items.count > 1) }
    var hasPrevious: Bool { index > 0 || (isLive && items.count > 1) }

    // MARK: Control

    func begin() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        load()
    }

    func end() {
        run?.cancel()
        keepPlace()
        engine?.stop()
        engine = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func move(_ by: Int) {
        let n = index + by, to = isLive ? (n + items.count) % items.count : n
        guard items.indices.contains(to), to != index else { return }
        keepPlace()
        index = to
        load()
    }

    func retry() { load() }

    func toggle() {
        paused.toggle()
        if paused { engine?.pause(); keepPlace() } else { engine?.play() }
    }

    func seek(_ s: Double) {
        let t = min(max(0, s), duration > 0 ? max(0, duration - 1) : s)
        position = t
        engine?.seek(t)
    }

    func choose(audio id: Int) { engine?.audioTrack = id; objectWillChange.send() }
    func choose(subtitle id: Int) { engine?.subtitleTrack = id; objectWillChange.send() }

    // MARK: The session

    private func load() {
        run?.cancel()
        stage = .opening; position = 0; duration = item.episode?.duration ?? 0; waiting = false; paused = false; finished = false; audio = []; subtitles = []; log = []
        let old = engine
        engine = nil
        old?.stop()
        run = Task { [weak self] in
            if old != nil { try? await Task.sleep(nanoseconds: 500_000_000) } // let the provider notice the last connection closed
            await self?.session()
        }
    }

    private func session() async {
        let item = item, p = item.progressKey.flatMap { app.saved.progress[$0] }
        var from = p.map { $0.canResume ? max(0, $0.seconds - 3) : 0 } ?? 0
        let all = await app.sources(item)
        if Task.isCancelled { return }
        var tries = all.flatMap(attempts), n = 0, drops = 0
        if UserDefaults.standard.bool(forKey: "compat") { tries = tries.filter { !$0.native } + tries.filter(\.native) }
        while n < tries.count {
            let a = tries[n]
            guard let e = make(a, from) else { n += 1; continue }
            engine = e
            e.play()
            let opened = Date()
            let result = await watch(e, item)
            if Task.isCancelled { return }
            switch result {
            case .finished:
                app.watched(item, seconds: position, duration: duration, ended: true)
                if items.indices.contains(index + 1), !isLive { index += 1; load() } else { finished = true }
                return
            case .dropped(let why): // it was playing, so try the same address again from the same place
                log.append("\(a.label): \(why)")
                if Date().timeIntervalSince(opened) > 60 { drops = 0 }
                drops += 1
                from = isLive ? 0 : position
                if drops > 3 { n += 1; drops = 0 }
                waiting = true
            case .never(let why):
                log.append("\(a.label)\(a.native ? "" : " (second player)"): \(why)")
                n += 1
            }
            e.stop()
            engine = nil
            try? await Task.sleep(nanoseconds: 700_000_000)
            if Task.isCancelled { return }
        }
        let code = await Self.status(all.first?.url)
        if Task.isCancelled { return }
        stage = .failed(Self.explain(code, live: isLive), (["Server answer: \(code == 0 ? "none" : String(code))"] + log).joined(separator: "\n"))
    }

    /// Formats the iPhone knows go to its own player first, and to the second player if that fails.
    private func attempts(_ s: Source) -> [Source] {
        #if canImport(VLCKitSPM)
        return s.native ? [s, Source(url: s.url, native: false, label: s.label)] : [s]
        #else
        return [Source(url: s.url, native: true, label: s.label)]
        #endif
    }

    private func make(_ s: Source, _ start: Double) -> (any VideoEngine)? {
        if s.native { return AppleEngine(s.url, start: start, live: isLive) }
        #if canImport(VLCKitSPM)
        return VLCEngine(s.url, start: start, live: isLive)
        #else
        return nil
        #endif
    }

    private enum Outcome { case finished, dropped(String), never(String) }

    private func watch(_ e: any VideoEngine, _ item: PlayItem) async -> Outcome {
        let began = Date()
        var up = false, stuck: Date?
        while !Task.isCancelled {
            let s = e.state
            if s == .ready, !up {
                up = true
                stage = .playing
                app.began(item)
            }
            if up {
                position = e.position
                if e.duration > 0 { duration = e.duration }
                if audio.count != e.audio.count { audio = e.audio }
                if subtitles.count != e.subtitles.count { subtitles = e.subtitles }
            }
            let w = !up || (!paused && e.isWaiting)
            if waiting != w { waiting = w }
            switch s {
            case .failed(let why): return up ? .dropped(why) : .never(why)
            case .ended:
                if isLive { return .dropped("the channel stopped sending") }
                // A dropped connection can look like the end, so check how far it got.
                return duration > 0 && position < duration * 0.9 ? .dropped("stopped early") : .finished
            case .opening: if Date().timeIntervalSince(began) > 20 { return .never("no video after 20 seconds") }
            case .ready:
                stuck = w ? (stuck ?? Date()) : nil
                if let stuck, Date().timeIntervalSince(stuck) > 25 { return .dropped("stalled") }
            }
            if up, !paused, Date().timeIntervalSince(lastSave) > 10 { keepPlace() }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return .never("")
    }

    private func keepPlace() {
        lastSave = Date()
        if stage == .playing, !isLive, !finished { app.watched(item, seconds: position, duration: duration, ended: false) }
    }

    // MARK: When nothing worked

    private static func status(_ url: URL?) async -> Int {
        guard let url else { return 0 }
        var r = URLRequest(url: url, timeoutInterval: 10)
        r.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        guard let (bytes, resp) = try? await URLSession.shared.bytes(for: r) else { return 0 }
        bytes.task.cancel()
        return (resp as? HTTPURLResponse)?.statusCode ?? 0
    }

    private static func explain(_ code: Int, live: Bool) -> String {
        switch code {
        case 0: return "The server didn’t answer. Check your connection and try again."
        case 404: return live ? "This channel is off the air right now." : "Your provider lists this, but the file isn’t there right now."
        case 401, 403, 405, 407, 451, 456, 458, 509, 511: return "Your provider refused the connection. It may be playing on another device, or the provider may block VPNs."
        case 500...599: return "Your provider is having trouble. Try again in a few minutes."
        default: return "The video opened but couldn’t be played."
        }
    }
}
