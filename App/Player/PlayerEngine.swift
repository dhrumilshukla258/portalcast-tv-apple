import PortalCastCore
import UIKit

/// The picture that is being decoded.
struct PictureFacts: Equatable {
    var width: Int
    var height: Int
    var fps: Double?
    var codec: String?

    var text: String { VideoStats.describe(width: width, height: height, fps: fps, codec: codec) }
}

enum PlayerEvent: Equatable {
    /// The stream is open; from here on there is a position.
    case ready
    case waiting
    case playing
    case paused
    case ended
    case failed(PlayerFailure)
    case picture(PictureFacts)
}

/// A built-in subtitle or an audio track.
struct EngineTrack: Equatable, Identifiable {
    let id: String
    let label: String
    let isSelected: Bool
}

/// What plays a stream. The app has Apple's player; another one for formats that it cannot open
/// goes behind the same protocol (docs/plan.md, M7).
@MainActor
protocol PlayerEngine: AnyObject {
    var view: UIView { get }
    var onEvent: ((PlayerEvent) -> Void)? { get set }

    var positionMs: Int64 { get }
    /// 0 when it is not known, and for Live TV.
    var durationMs: Int64 { get }
    var bufferedMs: Int64 { get }

    /// Opens a stream in place of the last one. `startMs`: where; nil is the beginning, or the
    /// live edge.
    func load(_ stream: ResolvedStream, startMs: Int64?, plays: Bool)
    func play()
    func pause()
    func seek(toMs: Int64)

    /// Empty until the stream is open and has been asked for them.
    var textTracks: [EngineTrack] { get }
    var audioTracks: [EngineTrack] { get }
    /// nil: none, for the streams that follow too.
    func selectText(_ id: String?)
    func selectAudio(_ id: String)

    /// Lets go of the stream and its connection.
    func stop()
}
