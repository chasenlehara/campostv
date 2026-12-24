import AVFoundation
import AVKit
import UIKit
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

enum EngineState: Equatable { case opening, ready, ended, failed(String) }

struct Track: Hashable, Identifiable { var id: Int; var name: String }

/// What the player screen needs from whatever is actually drawing the video.
@MainActor
protocol VideoEngine: AnyObject {
    var view: UIView { get }
    var state: EngineState { get }
    var position: Double { get }
    var duration: Double { get }     // 0 when unknown or live
    var isWaiting: Bool { get }
    var audio: [Track] { get }
    var subtitles: [Track] { get }
    var audioTrack: Int { get set }
    var subtitleTrack: Int { get set } // -1 = off
    func play()
    func pause()
    func seek(_ seconds: Double)
    func stop()
}

// MARK: The iPhone's own player

final class LayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

@MainActor
final class AppleEngine: VideoEngine {
    private let item: AVPlayerItem
    private let player: AVPlayer
    private let surface = LayerView()
    private var ended = false
    private var watcher: NSObjectProtocol?
    private var start: Double
    private var audioGroup: AVMediaSelectionGroup?, textGroup: AVMediaSelectionGroup?
    private(set) var audio: [Track] = []
    private(set) var subtitles: [Track] = []
    private var pip: AVPictureInPictureController?

    init(_ url: URL, start: Double, live: Bool) {
        let asset = AVURLAsset(url: url)
        item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = live ? 0 : 30
        player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        self.start = start
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        surface.backgroundColor = .black
        watcher = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended = true }
        }
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
        }
        if start > 0 { player.seek(to: Self.time(start), toleranceBefore: .zero, toleranceAfter: Self.time(2)) }
        Task { [weak self] in await self?.loadTracks(asset) }
    }

    private static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    private func loadTracks(_ asset: AVURLAsset) async {
        audioGroup = try? await asset.loadMediaSelectionGroup(for: .audible)
        textGroup = try? await asset.loadMediaSelectionGroup(for: .legible)
        audio = (audioGroup?.options ?? []).enumerated().map { Track(id: $0.offset, name: $0.element.displayName) }
        subtitles = (textGroup?.options ?? []).enumerated().map { Track(id: $0.offset, name: $0.element.displayName) }
    }

    var view: UIView { surface }
    var state: EngineState {
        if ended { return .ended }
        switch item.status {
        case .readyToPlay: return .ready
        case .failed:
            let code = item.errorLog()?.events.last?.errorStatusCode ?? 0
            return .failed((item.error?.localizedDescription ?? "Couldn’t open") + (code != 0 ? " (\(code))" : ""))
        default: return .opening
        }
    }
    var position: Double { let s = player.currentTime().seconds; return s.isFinite ? max(0, s) : 0 }
    var duration: Double { let s = item.duration.seconds; return s.isFinite ? s : 0 }
    var isWaiting: Bool { player.timeControlStatus == .waitingToPlayAtSpecifiedRate }
    var audioTrack: Int {
        get { pick(audioGroup) }
        set { if let g = audioGroup, g.options.indices.contains(newValue) { item.select(g.options[newValue], in: g) } }
    }
    var subtitleTrack: Int {
        get { pick(textGroup) }
        set { if let g = textGroup { item.select(g.options.indices.contains(newValue) ? g.options[newValue] : nil, in: g) } }
    }
    private func pick(_ g: AVMediaSelectionGroup?) -> Int {
        guard let g, let o = item.currentMediaSelection.selectedMediaOption(in: g) else { return -1 }
        return g.options.firstIndex(of: o) ?? -1
    }
    func play() { player.play() }
    func pause() { player.pause() }
    func seek(_ s: Double) { ended = false; player.seek(to: Self.time(s), toleranceBefore: Self.time(1), toleranceAfter: Self.time(1)) }
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil) // closes the connection, which providers count
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
    }
}

// MARK: VLC, for formats the iPhone can't open by itself (MKV, raw .ts channels)

#if canImport(VLCKitSPM)
@MainActor
final class VLCEngine: VideoEngine {
    private let player = VLCMediaPlayer()
    private let surface = UIView()
    private var started = false
    private var lastTime = 0.0, lastMove = Date()
    static let available = true

    init(_ url: URL, start: Double, live: Bool) {
        surface.backgroundColor = .black
        player.drawable = surface
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(live ? 3000 : 2000)")
        media.addOption(":http-reconnect")
        if start > 0 { media.addOption(":start-time=\(Int(start))") }
        player.media = media
    }

    var view: UIView { surface }
    var state: EngineState {
        let t = position
        if abs(t - lastTime) > 0.05 { lastTime = t; lastMove = Date(); if player.isPlaying { started = true } }
        switch player.state {
        case .error: return .failed("The video couldn’t be opened")
        case .ended, .stopped: return started ? .ended : .opening
        default: return started ? .ready : .opening
        }
    }
    var position: Double { Double(player.time.intValue) / 1000 }
    var duration: Double { max(0, Double(player.media?.length.intValue ?? 0) / 1000) }
    var isWaiting: Bool { started && Date().timeIntervalSince(lastMove) > 1.2 }
    var audio: [Track] { Self.tracks(player.audioTrackIndexes, player.audioTrackNames) }
    var subtitles: [Track] { Self.tracks(player.videoSubTitlesIndexes, player.videoSubTitlesNames) }
    var audioTrack: Int { get { Int(player.currentAudioTrackIndex) } set { player.currentAudioTrackIndex = Int32(newValue) } }
    var subtitleTrack: Int { get { Int(player.currentVideoSubTitleIndex) } set { player.currentVideoSubTitleIndex = Int32(newValue) } }
    private static func tracks(_ ids: [Any], _ names: [Any]) -> [Track] {
        zip(ids, names).compactMap { i, n in (i as? NSNumber).map { Track(id: $0.intValue, name: n as? String ?? "Track") } }.filter { $0.id >= 0 }
    }
    func play() { player.play() }
    func pause() { player.pause() }
    func seek(_ s: Double) { player.time = VLCTime(int: Int32(max(0, s) * 1000)); lastMove = Date() }
    func stop() { player.stop(); player.drawable = nil }
}
#endif
