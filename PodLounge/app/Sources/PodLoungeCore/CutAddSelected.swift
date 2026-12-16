import Foundation

/// Where Add Selected, and a Finder drop onto TheCut, put a Valet file.
public enum CutAddSelected {
    /// A selected depot file whose stored name has an audio extension.
    public static func isEnabled(relativePath: String?) -> Bool {
        guard let relativePath, relativePath.isEmpty == false else { return false }
        return DepotAudioFiles.isAudio(URL(fileURLWithPath: relativePath))
    }

    /// First lane with no clip, at the start of the timeline.
    /// When every lane already has a clip, the top lane, at the end of its last clip.
    /// Finder drops that are not aimed at a lane still use this. Add Selected uses
    /// `placement(clips:selectedTrack:playhead:)`.
    public static func placement(clips: [(track: TrimmerTrackID, end: Double)]) -> (track: TrimmerTrackID, time: Double) {
        for track in TrimmerTrackID.allCases {
            if clips.contains(where: { $0.track == track }) == false {
                return (track, 0)
            }
        }
        let end = clips.filter { $0.track == .episodeMix }.map(\.end).max() ?? 0
        return (.episodeMix, end)
    }

    /// Add Selected. The selected track, at the playhead.
    /// No selected track: the first empty track, also at the playhead.
    /// When every track already has a clip and none is selected, the top track at the end of its last clip.
    /// The time is never negative. Occupied spots are not moved; the caller overlaps, the same way a lane drop does.
    public static func placement(
        clips: [(track: TrimmerTrackID, end: Double)],
        selectedTrack: TrimmerTrackID?,
        playhead: Double
    ) -> (track: TrimmerTrackID, time: Double) {
        let time = max(0, playhead.isFinite ? playhead : 0)
        if let selectedTrack {
            return (selectedTrack, time)
        }
        for track in TrimmerTrackID.allCases {
            if clips.contains(where: { $0.track == track }) == false {
                return (track, time)
            }
        }
        let end = clips.filter { $0.track == .episodeMix }.map(\.end).max() ?? 0
        return (.episodeMix, end)
    }
}
