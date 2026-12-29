import Foundation

/// Shared time-to-pixel mapping and peak helpers for TheDecks waveforms.
/// Pure functions so unit tests can check placement without building a view.
enum WaveformLayout {
    /// Fine peak bins stay at or under this duration at every session rate.
    static let maxFineBinSeconds: Double = 0.020

    /// Frames per fine bin, derived from the session sample rate so a bin is ≤ 20 ms.
    static func fineBinFrames(sampleRate: Double) -> Int {
        let rate = sampleRate > 1 ? sampleRate : 48_000
        return max(1, Int(floor(rate * maxFineBinSeconds + 1e-9)))
    }

    static func fineBinDurationSeconds(sampleRate: Double) -> Double {
        let rate = sampleRate > 1 ? sampleRate : 48_000
        return Double(fineBinFrames(sampleRate: rate)) / rate
    }

    static func fineBinCount(frameCount: Int, sampleRate: Double) -> Int {
        let frames = max(0, frameCount)
        guard frames > 0 else { return 0 }
        let bin = fineBinFrames(sampleRate: sampleRate)
        return (frames + bin - 1) / bin
    }

    /// Normalized timeline position of a frame. Matches `MixerSession.playheadNormalized`.
    static func normalizedTime(frame: Int, frameCount: Int) -> Double {
        guard frameCount > 1 else { return 0 }
        let clamped = max(0, min(frame, frameCount - 1))
        return Double(clamped) / Double(frameCount - 1)
    }

    /// Frame index for a normalized time. Matches `MixerSession.seekNormalized`.
    static func frame(normalized t: Double, frameCount: Int) -> Int {
        guard frameCount > 0 else { return 0 }
        return Int((max(0, min(1, t)) * Double(max(frameCount - 1, 0))).rounded())
    }

    static func window(zoom: Double) -> Double {
        1 / max(1, zoom)
    }

    static func clampedStart(_ start: Double, window: Double) -> Double {
        min(max(0, start), max(0, 1 - window))
    }

    /// Same follow-page rule as the single-track view.
    static func startKeepingPlayheadVisible(playhead: Double, start: Double, window: Double) -> Double {
        if playhead < start {
            return max(0, playhead - window * 0.08)
        }
        if playhead > start + window {
            return min(1 - window, playhead - window * 0.92)
        }
        return start
    }

    /// View start that places `playhead` at `fraction` of the width, then clamps at the ends.
    static func start(playhead: Double, window: Double, playheadFraction: Double) -> Double {
        let frac = max(0, min(1, playheadFraction))
        return clampedStart(playhead - frac * window, window: window)
    }

    /// Pixel x of a normalized time in the visible window.
    static func pixelX(normalized t: Double, start: Double, window: Double, width: Double) -> Double {
        let w = max(window, 1e-12)
        return ((t - start) / w) * width
    }

    /// Normalized time under a pixel x. Inverse of `pixelX`, clamped to the view like a seek click.
    static func normalizedTime(pixelX x: Double, start: Double, window: Double, width: Double) -> Double {
        let tVis = max(0, min(1, x / max(width, 1)))
        return start + tVis * window
    }

    /// Inclusive-exclusive normalized span of peak bin `index`.
    static func binNormalizedRange(
        index: Int,
        peakCount: Int,
        binFrames: Int,
        frameCount: Int
    ) -> (start: Double, end: Double) {
        if binFrames > 0, frameCount > 1 {
            let startFrame = max(0, index * binFrames)
            let endFrame = min(frameCount, (index + 1) * binFrames)
            let denom = Double(frameCount - 1)
            let t0 = Double(min(startFrame, frameCount - 1)) / denom
            let last = max(startFrame, min(endFrame, frameCount) - 1)
            let t1 = Double(min(max(last, startFrame), frameCount - 1)) / denom
            if index + 1 >= peakCount {
                return (t0, 1)
            }
            let nextStart = Double(min(endFrame, frameCount - 1)) / denom
            return (t0, max(t0, max(t1, nextStart)))
        }
        let count = max(peakCount, 1)
        let i = max(0, min(index, count - 1))
        return (Double(i) / Double(count), Double(i + 1) / Double(count))
    }

    static func binIndex(
        frame: Int,
        peakCount: Int,
        binFrames: Int,
        frameCount: Int
    ) -> Int {
        let count = max(peakCount, 1)
        if binFrames > 0 {
            return max(0, min(count - 1, max(0, frame) / binFrames))
        }
        let frames = max(frameCount, 1)
        let f = max(0, min(frame, frames - 1))
        return max(0, min(count - 1, f * count / frames))
    }
}

/// One drawn column of the single-track waveform. At most one bar per pixel column.
struct WaveformColumnBar: Equatable {
    var column: Int
    var x0: Double
    var x1: Double
    var peak: Float
    var time0: Double
    var time1: Double
}

enum WaveformDrawing {
    /// Draw at most one bar per pixel column. Each bar is the max of the peaks under that column,
    /// clipped to the visible window, using `WaveformLayout.pixelX`.
    static func columnBars(
        peaks: [Float],
        binFrames: Int,
        frameCount: Int,
        start: Double,
        window: Double,
        width: Double
    ) -> [WaveformColumnBar] {
        let columns = max(1, Int(width.rounded(.down)))
        guard !peaks.isEmpty, width > 0, window > 0 else { return [] }
        var bars: [WaveformColumnBar] = []
        bars.reserveCapacity(columns)
        let viewEnd = start + window
        for column in 0..<columns {
            let x0 = Double(column)
            let x1 = Double(column + 1)
            let t0 = start + (x0 / width) * window
            let t1 = start + (min(x1, width) / width) * window
            if t1 <= start || t0 >= viewEnd { continue }
            let peak = maxPeak(
                peaks: peaks,
                binFrames: binFrames,
                frameCount: frameCount,
                time0: max(t0, start),
                time1: min(t1, viewEnd)
            )
            bars.append(
                WaveformColumnBar(
                    column: column,
                    x0: WaveformLayout.pixelX(normalized: max(t0, start), start: start, window: window, width: width),
                    x1: WaveformLayout.pixelX(normalized: min(t1, viewEnd), start: start, window: window, width: width),
                    peak: peak,
                    time0: max(t0, start),
                    time1: min(t1, viewEnd)
                )
            )
        }
        return bars
    }

    static func column(
        containingNormalized t: Double,
        start: Double,
        window: Double,
        width: Double
    ) -> Int {
        let columns = max(1, Int(width.rounded(.down)))
        let x = WaveformLayout.pixelX(normalized: t, start: start, window: window, width: width)
        if x >= width { return columns - 1 }
        if x <= 0 { return 0 }
        return min(columns - 1, max(0, Int(x.rounded(.down))))
    }

    private static func maxPeak(
        peaks: [Float],
        binFrames: Int,
        frameCount: Int,
        time0: Double,
        time1: Double
    ) -> Float {
        let count = peaks.count
        guard count > 0 else { return 0 }
        let i0: Int
        let i1: Int
        if binFrames > 0, frameCount > 1 {
            let denom = Double(frameCount - 1)
            let f0 = max(0, Int((min(time0, time1) * denom).rounded(.down)))
            let f1 = min(frameCount - 1, Int((max(time0, time1) * denom).rounded(.up)))
            i0 = WaveformLayout.binIndex(frame: f0, peakCount: count, binFrames: binFrames, frameCount: frameCount)
            i1 = WaveformLayout.binIndex(frame: max(f0, f1), peakCount: count, binFrames: binFrames, frameCount: frameCount)
        } else {
            i0 = max(0, min(count - 1, Int((time0 * Double(count)).rounded(.down))))
            let raw1 = Int((time1 * Double(count)).rounded(.up)) - 1
            i1 = max(i0, min(count - 1, raw1))
        }
        var peak: Float = 0
        if i1 >= i0 {
            for i in i0...i1 {
                peak = max(peak, peaks[i])
            }
        }
        return peak
    }
}
