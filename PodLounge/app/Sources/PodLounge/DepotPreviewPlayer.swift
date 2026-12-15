import AVFoundation
import Foundation
import PodLoungeCore

/// Plays one file as stored. No leveling and no sample-rate conversion.
/// A Valet row uses its asset id as the key. A TheStrip preview uses `key(for:)`.
/// Starting either one stops the other, because there is only this player.
///
/// TheStrip's shared playhead lives here. Seeking moves it. A stem preview starts
/// at that time. A Valet row always starts at the beginning and does not move the
/// playhead. Pause keeps the playhead. When a preview plays through to the end,
/// the playhead returns to the start so the next play does too. `stopAndResetPlayhead()`
/// is what leave, a new split, and discarding the naming card call.
@MainActor
final class DepotPreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playingAssetID: String?
    @Published private(set) var progress: Double = 0
    /// Seconds. TheStrip draws this across every lane. Valet playback does not change it.
    @Published private(set) var playhead: Double = 0

    private var preview = LoungePreviewState()
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var followsStripPlayhead = false

    /// Key for a file that is not a Valet asset id, so the two cannot collide.
    static func key(for url: URL) -> String {
        "url:" + url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// True when the key is a Valet asset id. URL keys start with `url:`.
    static func isAssetKey(_ key: String) -> Bool {
        key.hasPrefix("url:") == false
    }

    func play(assetID: String, url: URL) throws {
        try play(key: assetID, url: url, fromPlayhead: false)
    }

    /// TheStrip preview. Starts at the shared playhead.
    func play(key: String, url: URL) throws {
        try play(key: key, url: url, fromPlayhead: true)
    }

    func play(key: String, url: URL, fromPlayhead: Bool) throws {
        let start = fromPlayhead ? playhead : 0
        halt()
        let audio = try AVAudioPlayer(contentsOf: url)
        audio.delegate = self
        audio.prepareToPlay()
        followsStripPlayhead = fromPlayhead
        if fromPlayhead, audio.duration > 0 {
            let cap = max(0, audio.duration - 0.05)
            audio.currentTime = min(max(0, start), cap)
        }
        guard audio.play() else {
            followsStripPlayhead = false
            throw CocoaError(.fileReadUnknown)
        }
        player = audio
        preview.start(key)
        playingAssetID = preview.key
        if fromPlayhead {
            playhead = audio.currentTime
        }
        let duration = audio.duration
        progress = duration > 0 ? min(1, audio.currentTime / duration) : 0
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Moves the shared playhead. A TheStrip preview that is already playing continues from there.
    /// A Valet row that is playing is left alone. The next stem preview starts at this time.
    func seek(to seconds: Double) {
        let time = max(0, seconds.isFinite ? seconds : 0)
        playhead = time
        guard followsStripPlayhead, let player, player.isPlaying else { return }
        let cap = player.duration
        guard cap > 0 else { return }
        player.currentTime = min(time, max(0, cap - 0.01))
        playhead = player.currentTime
        progress = min(1, player.currentTime / cap)
    }

    /// Stops TheStrip audio and leaves the playhead where it is, so the next play continues.
    func pauseKeepingPlayhead() {
        if followsStripPlayhead, let player {
            playhead = player.currentTime
        }
        halt()
    }

    /// Stops playback. The TheStrip playhead stays where it is.
    func stop() {
        halt()
    }

    /// Stops playback and parks the TheStrip playhead at the start.
    func stopAndResetPlayhead() {
        halt()
        if playhead != 0 {
            playhead = 0
        }
    }

    private func halt() {
        timer?.invalidate()
        timer = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        followsStripPlayhead = false
        preview.stop()
        if playingAssetID != nil || progress != 0 {
            playingAssetID = nil
            progress = 0
        }
    }

    private func tick() {
        guard let player else { return }
        if player.isPlaying {
            let duration = player.duration
            progress = duration > 0 ? min(1, player.currentTime / duration) : 0
            if followsStripPlayhead {
                playhead = player.currentTime
            }
            return
        }
        let ended = player.duration > 0 && player.currentTime >= player.duration - 0.05
        if ended {
            playhead = 0
        } else if followsStripPlayhead {
            playhead = player.currentTime
        }
        halt()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            playhead = 0
            halt()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor in
            halt()
        }
    }
}
