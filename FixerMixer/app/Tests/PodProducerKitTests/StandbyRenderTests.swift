import Foundation
import Testing
@testable import PodProducerKit

private func audibleSession(playhead: Int, recording: Bool, inputMetering: Bool) -> MixerEngine {
    let voice = Array(repeating: Float(0.5), count: 64)
    let bed = Array(repeating: Float(0.4), count: 128)
    let engine = MixerEngine()
    engine.prepareRenderForTest(
        voices: [voice, voice],
        stereos: [bed],
        playhead: playhead,
        recording: recording,
        inputMetering: inputMetering
    )
    return engine
}

private func peak(_ samples: [Float]) -> Float {
    samples.map { abs($0) }.max() ?? 0
}

@Test func standbyHoldsThePlayheadAndOutputsSilence() {
    let engine = audibleSession(playhead: 8, recording: false, inputMetering: true)
    engine.setRecordRoutingForTest(inputs: [0, 1], recordEnabled: [true, false])
    engine.plantInputPeakForTest(voice: 0, peak: 0.8)
    engine.plantInputPeakForTest(voice: 1, peak: 0.35)

    let rendered = engine.renderForTest(frames: 16)

    #expect(rendered.playhead == 8)
    #expect(rendered.left.allSatisfy { $0 == 0 })
    #expect(rendered.right.allSatisfy { $0 == 0 })
    #expect(engine.preMeterForTest(voice: 0) >= 0.8)
    #expect(engine.preMeterForTest(voice: 1) >= 0.35)
    #expect(engine.indicesThatWillRecordForTest() == [0])
}

@Test func playbackStillRendersAudioAndAdvancesThePlayhead() {
    let engine = audibleSession(playhead: 8, recording: false, inputMetering: false)
    let rendered = engine.renderForTest(frames: 16)
    #expect(rendered.playhead == 24)
    #expect(peak(rendered.left) > 0.05)
    #expect(peak(rendered.right) > 0.05)
}

@Test func recordStillRendersAndAdvancesWhileInputMetersAreOn() {
    let engine = audibleSession(playhead: 8, recording: true, inputMetering: true)
    engine.setRecordRoutingForTest(inputs: [0, 1], recordEnabled: [true, false])
    let rendered = engine.renderForTest(frames: 16)
    #expect(rendered.playhead == 24)
    #expect(peak(rendered.left) > 0.05)
    #expect(peak(rendered.right) > 0.05)
}
