import Foundation
import Testing
@testable import PodProducerKit

private let timelineSeconds = 2482.0
private let sampleRate = 48_000.0
private let canvasWidth = 800.0
private let impulseTimes = [272.60, 2448.00]
private let zooms = [1.0, 2.0, 4.0, 8.0, 16.0, 32.0]
private let playheadFractions = [0.5, 0.92, 1.0]

@Test func finePeakBinsStayAtOrUnderTwentyMilliseconds() {
    for rate in [44_100.0, 48_000.0, 96_000.0] {
        let duration = WaveformLayout.fineBinDurationSeconds(sampleRate: rate)
        #expect(duration <= 0.020 + 1e-12)
        #expect(duration > 0.010 - 1e-12)
        #expect(WaveformLayout.fineBinFrames(sampleRate: rate) == Int(floor(rate * 0.020 + 1e-9)))
    }
}

@Test func sharedMappingRoundTripsSeekAndPlayhead() {
    let start = 0.2
    let window = 0.125
    let width = canvasWidth
    for t in [0.20, 0.25, 0.30, 0.325] {
        let x = WaveformLayout.pixelX(normalized: t, start: start, window: window, width: width)
        let back = WaveformLayout.normalizedTime(pixelX: x, start: start, window: window, width: width)
        #expect(abs(back - t) < 1e-12)
    }
}

@Test func drawingProducesAtMostOneBarPerPixelColumn() {
    let frames = Int(timelineSeconds * sampleRate)
    let binFrames = WaveformLayout.fineBinFrames(sampleRate: sampleRate)
    var peaks = [Float](repeating: 0, count: WaveformLayout.fineBinCount(frameCount: frames, sampleRate: sampleRate))
    for time in impulseTimes {
        let frame = Int((time * sampleRate).rounded())
        let bin = WaveformLayout.binIndex(frame: frame, peakCount: peaks.count, binFrames: binFrames, frameCount: frames)
        peaks[bin] = 1
    }
    let bars = WaveformDrawing.columnBars(
        peaks: peaks,
        binFrames: binFrames,
        frameCount: frames,
        start: 0,
        window: 1,
        width: canvasWidth
    )
    #expect(bars.count <= Int(canvasWidth))
    #expect(Set(bars.map(\.column)).count == bars.count)
    #expect(bars.allSatisfy { $0.column >= 0 && $0.column < Int(canvasWidth) })
}

@Test func fortyOneMinuteImpulsesStayOnThePlayheadAndSeekAtEveryZoom() {
    let frames = Int((timelineSeconds * sampleRate).rounded())
    var samples = [Float](repeating: 0, count: frames)
    var impulseFrames: [Int] = []
    for time in impulseTimes {
        let frame = Int((time * sampleRate).rounded())
        impulseFrames.append(frame)
        samples[frame] = 1
    }

    let engine = MixerEngine()
    engine.prepareRenderForTest(
        voices: [samples],
        playhead: 0,
        recording: false,
        inputMetering: false
    )
    engine.rebuildPeaks()

    let peaks = engine.waveformFinePeaks(channelIndex: 0, music: false)
    let binFrames = engine.waveformFineBinFrames()
    #expect(peaks.isEmpty == false)
    #expect(Double(binFrames) / sampleRate <= 0.020 + 1e-12)
    #expect(engine.waveformCacheFrameCount() == frames)
    #expect(peaks.count == WaveformLayout.fineBinCount(frameCount: frames, sampleRate: sampleRate))

    for frame in impulseFrames {
        let bin = WaveformLayout.binIndex(frame: frame, peakCount: peaks.count, binFrames: binFrames, frameCount: frames)
        #expect(peaks[bin] > 0.5)
    }

    for impulseFrame in impulseFrames {
        let impulseT = WaveformLayout.normalizedTime(frame: impulseFrame, frameCount: frames)
        for zoom in zooms {
            let window = WaveformLayout.window(zoom: zoom)
            for fraction in playheadFractions {
                var start = WaveformLayout.start(playhead: impulseT, window: window, playheadFraction: fraction)
                start = WaveformLayout.startKeepingPlayheadVisible(playhead: impulseT, start: start, window: window)
                start = WaveformLayout.clampedStart(start, window: window)

                let local = (impulseT - start) / window
                if local < -1e-9 || local > 1 + 1e-9 { continue }

                let bars = WaveformDrawing.columnBars(
                    peaks: peaks,
                    binFrames: binFrames,
                    frameCount: frames,
                    start: start,
                    window: window,
                    width: canvasWidth
                )
                #expect(bars.count <= Int(canvasWidth))
                #expect(Set(bars.map(\.column)).count == bars.count)

                let column = WaveformDrawing.column(
                    containingNormalized: impulseT,
                    start: start,
                    window: window,
                    width: canvasWidth
                )
                let drawn = bars.first { $0.column == column }
                #expect(drawn != nil)
                guard let drawn else { continue }
                #expect(drawn.peak > 0.5)
                #expect(impulseT + 1e-12 >= drawn.time0)
                #expect(impulseT - 1e-12 <= drawn.time1)

                let playheadX = WaveformLayout.pixelX(
                    normalized: impulseT,
                    start: start,
                    window: window,
                    width: canvasWidth
                )
                #expect(playheadX + 1 >= drawn.x0)
                #expect(playheadX - 1 <= drawn.x1)

                let seekT = WaveformLayout.normalizedTime(
                    pixelX: playheadX,
                    start: start,
                    window: window,
                    width: canvasWidth
                )
                let seekFrame = WaveformLayout.frame(normalized: seekT, frameCount: frames)
                let pixelSeconds = (window * timelineSeconds) / canvasWidth
                let slopFrames = max(1, Int((pixelSeconds * sampleRate).rounded(.up)))
                #expect(abs(seekFrame - impulseFrame) <= slopFrames)

                let columnSeekT = WaveformLayout.normalizedTime(
                    pixelX: Double(column) + 0.5,
                    start: start,
                    window: window,
                    width: canvasWidth
                )
                #expect(columnSeekT + (window / canvasWidth) + 1e-12 >= drawn.time0)
                #expect(columnSeekT - (window / canvasWidth) - 1e-12 <= drawn.time1)
            }
        }
    }
}

@Test func twoMinuteClipStaysOnThePlayheadAndSeekAtThirtyTwoTimesZoom() {
    let clipSeconds = 120.0
    let frames = Int((clipSeconds * sampleRate).rounded())
    // Impulses near both ends (where the view clamps) and in the middle, some off a bin boundary.
    let impulseFrames = [0.75, 37.213, 83.47, 119.6].map { Int(($0 * sampleRate).rounded()) }
    var samples = [Float](repeating: 0, count: frames)
    for frame in impulseFrames {
        samples[frame] = 1
    }

    let engine = MixerEngine()
    engine.prepareRenderForTest(
        voices: [samples],
        playhead: 0,
        recording: false,
        inputMetering: false
    )
    engine.rebuildPeaks()

    let peaks = engine.waveformFinePeaks(channelIndex: 0, music: false)
    let binFrames = engine.waveformFineBinFrames()
    #expect(peaks.isEmpty == false)
    #expect(binFrames > 0)
    #expect(engine.waveformCacheFrameCount() == frames)
    #expect(peaks.count == WaveformLayout.fineBinCount(frameCount: frames, sampleRate: sampleRate))
    guard !peaks.isEmpty, binFrames > 0 else { return }

    let window = WaveformLayout.window(zoom: 32)
    #expect(window == 1.0 / 32.0)
    let onePixel = window / canvasWidth
    let slopFrames = max(1, Int(((onePixel * clipSeconds) * sampleRate).rounded(.up)))

    for impulseFrame in impulseFrames {
        let impulseT = WaveformLayout.normalizedTime(frame: impulseFrame, frameCount: frames)
        let bin = WaveformLayout.binIndex(frame: impulseFrame, peakCount: peaks.count, binFrames: binFrames, frameCount: frames)
        #expect(peaks[bin] > 0.5)
        let binRange = WaveformLayout.binNormalizedRange(index: bin, peakCount: peaks.count, binFrames: binFrames, frameCount: frames)

        for fraction in playheadFractions {
            let placed = WaveformLayout.start(playhead: impulseT, window: window, playheadFraction: fraction)
            let start = WaveformLayout.clampedStart(
                WaveformLayout.startKeepingPlayheadVisible(playhead: impulseT, start: placed, window: window),
                window: window
            )
            #expect(start == placed)

            let bars = WaveformDrawing.columnBars(
                peaks: peaks,
                binFrames: binFrames,
                frameCount: frames,
                start: start,
                window: window,
                width: canvasWidth
            )
            #expect(bars.count == Int(canvasWidth))

            let column = WaveformDrawing.column(containingNormalized: impulseT, start: start, window: window, width: canvasWidth)
            let drawn = bars.first { $0.column == column }
            #expect(drawn != nil)
            guard let drawn else { continue }
            #expect(drawn.peak > 0.5)

            let playheadX = WaveformLayout.pixelX(normalized: impulseT, start: start, window: window, width: canvasWidth)
            #expect(playheadX >= -1e-6 && playheadX <= canvasWidth + 1e-6)
            #expect(playheadX + 1 >= drawn.x0)
            #expect(playheadX - 1 <= drawn.x1)

            // At this zoom one 20 ms bin covers several columns; its drawn edges must match the bin.
            let lit = bars.filter { $0.peak > 0.5 }
            #expect(!lit.isEmpty)
            if let first = lit.first, let last = lit.last {
                let binLeft = max(0, WaveformLayout.pixelX(normalized: binRange.start, start: start, window: window, width: canvasWidth))
                let binRight = min(canvasWidth, WaveformLayout.pixelX(normalized: binRange.end, start: start, window: window, width: canvasWidth))
                #expect(abs(first.x0 - binLeft) <= 1 + 1e-6)
                #expect(abs(last.x1 - binRight) <= 1 + 1e-6)
                #expect(lit.count == last.column - first.column + 1)
            }

            let seekT = WaveformLayout.normalizedTime(pixelX: playheadX, start: start, window: window, width: canvasWidth)
            #expect(abs(WaveformLayout.frame(normalized: seekT, frameCount: frames) - impulseFrame) <= slopFrames)

            let columnSeekT = WaveformLayout.normalizedTime(pixelX: Double(column) + 0.5, start: start, window: window, width: canvasWidth)
            #expect(abs(WaveformLayout.frame(normalized: columnSeekT, frameCount: frames) - impulseFrame) <= slopFrames)
        }

        // Auto-scroll from either side brings the playhead back into view.
        for offscreen in [impulseT - 2 * window, impulseT + window] where offscreen >= 0 && offscreen <= 1 - window {
            let followed = WaveformLayout.startKeepingPlayheadVisible(playhead: impulseT, start: offscreen, window: window)
            #expect(followed != offscreen)
            #expect(impulseT >= followed && impulseT <= followed + window)
        }
    }
}

@Test func coarseLivePeaksStillUseTheSharedMapping() {
    let frames = 48_000 * 10
    let peaks = [Float](repeating: 0.2, count: 2048)
    let start = 0.25
    let window = 0.25
    let bars = WaveformDrawing.columnBars(
        peaks: peaks,
        binFrames: 0,
        frameCount: frames,
        start: start,
        window: window,
        width: canvasWidth
    )
    #expect(bars.count <= Int(canvasWidth))
    #expect(Set(bars.map(\.column)).count == bars.count)
    let midT = start + window * 0.5
    let column = WaveformDrawing.column(
        containingNormalized: midT,
        start: start,
        window: window,
        width: canvasWidth
    )
    let drawn = bars.first { $0.column == column }
    #expect(drawn != nil)
    let playheadX = WaveformLayout.pixelX(normalized: midT, start: start, window: window, width: canvasWidth)
    if let drawn {
        #expect(playheadX + 1 >= drawn.x0)
        #expect(playheadX - 1 <= drawn.x1)
    }
}
