#if os(macOS)
import AppKit
import MediaRemoteAdapter

final class OtherPlayer: @MainActor Player {
    private let mediaController: MediaController
    private(set) var trackInfo: TrackInfo.Payload?

    init(mediaController: MediaController) {
        self.mediaController = mediaController
    }

    @MainActor func update(with trackInfo: TrackInfo.Payload?) {
        self.trackInfo = trackInfo
    }

    var albumName: String? { trackInfo?.album }
    var artistName: String? { trackInfo?.artist }
    var trackName: String? { trackInfo?.title }

    var currentTime: TimeInterval? {
        guard let elapsedSeconds = trackInfo?.currentElapsedTime else { return nil }
        let viewModel = ViewModel.shared
        return elapsedSeconds * 1000
            + (viewModel.animatedDisplay ? 400 : 0)
            + (viewModel.airplayDelay ? -2000 : 0)
    }

    var duration: Int? {
        guard let durationMicros = trackInfo?.durationMicros else { return nil }
        return Int(durationMicros / 1000)
    }

    var isAuthorized: Bool { isRunning }
    var isPlaying: Bool { trackInfo?.isPlaying == true }
    var isRunning: Bool {
        guard let trackInfo else { return false }
        if let processID = trackInfo.PID,
           let app = NSRunningApplication(processIdentifier: processID) {
            return !app.isTerminated
        }
        if let bundleIdentifier = trackInfo.bundleIdentifier {
            return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
        }
        return trackInfo.title != nil || trackInfo.artist != nil
    }

    // MediaRemote does not expose a per-player volume value.
    var volume: Int? { nil }

    func decreaseVolume() {}
    func increaseVolume() {}
    func setVolume(to newVolume: Double) {}
    func togglePlayback() { mediaController.togglePlayPause() }
    func rewind() { mediaController.previousTrack() }
    func forward() { mediaController.nextTrack() }

    var artworkImage: NSImage? {
        get async { trackInfo?.artwork }
    }

    func activate() {
        guard let trackInfo else { return }
        if let processID = trackInfo.PID,
           let app = NSRunningApplication(processIdentifier: processID), !app.isTerminated {
            app.activate(options: [])
        } else if let bundleIdentifier = trackInfo.bundleIdentifier,
                  let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            app.activate(options: [])
        }
    }

    var currentHoverItem: MenubarButtonHighlight = .activateOtherPlayer
}
#endif
