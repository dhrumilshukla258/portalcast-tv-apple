import AVFoundation
import AVKit
import PortalCastCore
import UIKit

/// Apple's player: HLS and the MP4 family.
@MainActor
final class SystemPlayerEngine: PlayerEngine {
    private final class PictureView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    var view: UIView { picture }
    var onEvent: ((PlayerEvent) -> Void)?

    private let picture = PictureView()
    private let player = AVPlayer()
    private let userAgent: String
    private var item: AVPlayerItem?
    private var startMs: Int64?
    private var wantsToPlay = false
    private var isReady = false
    private var watching: [NSKeyValueObservation] = []
    private var notices: [any NSObjectProtocol] = []
    private var asking: Task<Void, Never>?

    init(userAgent: String) {
        self.userAgent = userAgent
        picture.backgroundColor = .black
        picture.playerLayer?.player = player
        picture.playerLayer?.videoGravity = .resizeAspect
        player.preventsDisplaySleepDuringVideoPlayback = true
        watching.append(player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.timeControlChanged() }
        })
    }

    var positionMs: Int64 { max(Self.ms(player.currentTime()) ?? 0, 0) }

    var durationMs: Int64 { item.flatMap { Self.ms($0.duration) } ?? 0 }

    var bufferedMs: Int64 {
        let now = player.currentTime()
        let range = item?.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(now) }
        return range.flatMap { Self.ms($0.end) } ?? 0
    }

    private static func ms(_ time: CMTime) -> Int64? {
        guard time.isNumeric, time.seconds.isFinite else { return nil }
        return Int64((time.seconds * 1000).rounded())
    }

    func load(_ stream: ResolvedStream, startMs: Int64?, plays: Bool) {
        stop()
        guard let url = URL(string: stream.url) else {
            onEvent?(.failed(PlayerFailure(kind: .unreadable)))
            return
        }
        var options: [String: Any] = [AVURLAssetHTTPUserAgentKey: userAgent]
        // The server's addresses have no file name to tell the format by.
        if let type = StreamFormat.mimeType(of: stream) { options[AVURLAssetOverrideMIMETypeKey] = type }
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        self.item = item
        self.startMs = startMs
        wantsToPlay = plays
        isReady = false
        watchItem(item)
        player.replaceCurrentItem(with: item)
    }

    private func watchItem(_ item: AVPlayerItem) {
        watching.append(item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor [weak self] in self?.statusChanged(of: item) }
        })
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (SystemPlayerEngine) -> Void) {
            notices.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            })
        }
        on(AVPlayerItem.didPlayToEndTimeNotification) { $0.onEvent?(.ended) }
        on(AVPlayerItem.failedToPlayToEndTimeNotification) { $0.fail() }
    }

    private func statusChanged(of changed: AVPlayerItem) {
        guard changed === item else { return }
        switch changed.status {
        case .readyToPlay:
            guard !isReady else { return }
            isReady = true
            if let startMs, startMs > 0 {
                changed.seek(to: Self.time(startMs), toleranceBefore: .zero, toleranceAfter: .positiveInfinity, completionHandler: nil)
            }
            onEvent?(.ready)
            if wantsToPlay { player.play() } else { onEvent?(.paused) }
            readFacts(of: changed)
        case .failed: fail()
        case .unknown: break
        @unknown default: break
        }
    }

    private static func time(_ ms: Int64) -> CMTime { CMTime(value: ms, timescale: 1000) }

    private func timeControlChanged() {
        guard isReady else { return }
        switch player.timeControlStatus {
        case .playing: onEvent?(.playing)
        case .paused: onEvent?(.paused)
        case .waitingToPlayAtSpecifiedRate: onEvent?(.waiting)
        @unknown default: break
        }
    }

    private func fail() {
        guard let item else { return }
        let error = (item.error ?? player.error) as NSError?
        let line = item.errorLog()?.events.last
        let failure = PlayerFailure.read(
            domain: error?.domain ?? "", code: error?.code ?? 0, text: error?.localizedDescription ?? "",
            logStatus: line?.errorStatusCode, logComment: line?.errorComment
        )
        // A stream can fail in two ways at once; it is told once.
        self.item = nil
        onEvent?(.failed(failure))
    }

    /// AVKit adds it to the window. Asked for first: without it the TV keeps its mode, and nothing
    /// worse happens.
    private var displayManager: AVDisplayManager? {
        guard let window = picture.window, window.responds(to: #selector(getter: UIWindow.avDisplayManager)) else { return nil }
        return window.avDisplayManager
    }

    /// Size, frame rate and codec, and the TV's mode for them where the viewer allows matching.
    private func readFacts(of item: AVPlayerItem) {
        asking = Task { [weak self] in
            if let criteria = try? await item.asset.load(.preferredDisplayCriteria), let self, item === self.item {
                self.displayManager?.preferredDisplayCriteria = criteria
            }
            // The tracks of an HLS stream come a moment after it is ready.
            for _ in 0..<20 {
                guard !Task.isCancelled, let self, item === self.item else { return }
                let size = item.presentationSize
                let video = item.tracks.compactMap(\.assetTrack).first { $0.mediaType == .video }
                if size.width > 0, let video {
                    let rate = try? await video.load(.nominalFrameRate)
                    let code = try? await video.load(.formatDescriptions).first?.mediaSubType.description
                    let facts = PictureFacts(
                        width: Int(size.width), height: Int(size.height), fps: rate.flatMap { $0 > 0 ? Double($0) : nil },
                        codec: code.flatMap { VideoStats.codecName($0.trimmingCharacters(in: .punctuationCharacters)) }
                    )
                    self.onEvent?(.picture(facts))
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func play() {
        wantsToPlay = true
        if isReady { player.play() }
    }

    func pause() {
        wantsToPlay = false
        player.pause()
    }

    func seek(toMs: Int64) {
        player.seek(to: Self.time(toMs), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        asking?.cancel()
        asking = nil
        // The first one watches the player itself.
        watching.dropFirst().forEach { $0.invalidate() }
        watching = Array(watching.prefix(1))
        for notice in notices { NotificationCenter.default.removeObserver(notice) }
        notices = []
        item = nil
        isReady = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        displayManager?.preferredDisplayCriteria = nil
    }
}
