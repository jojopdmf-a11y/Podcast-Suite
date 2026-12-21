import Foundation
import Testing
@testable import PodProducerKit

@Test func rtaLogPositionMatchesFortyToSixteenKilohertz() {
    #expect(RTAAnalyzer.fMin == 40)
    #expect(RTAAnalyzer.fMax == 16_000)
    #expect(RTAAnalyzer.displayBins == 52)
    #expect(abs(RTAAnalyzer.normalizedX(forHz: 40) - 0) < 0.000_000_1)
    #expect(abs(RTAAnalyzer.normalizedX(forHz: 16_000) - 1) < 0.000_000_1)

    let mid = (40.0 * 16_000.0).squareRoot()
    #expect(abs(RTAAnalyzer.normalizedX(forHz: mid) - 0.5) < 0.000_000_1)

    let expected63 = log(63.0 / 40.0) / log(16_000.0 / 40.0)
    #expect(abs(RTAAnalyzer.normalizedX(forHz: 63) - expected63) < 0.000_000_1)
    #expect(RTAAnalyzer.normalizedX(forHz: 20) == 0)
    #expect(RTAAnalyzer.normalizedX(forHz: 20_000) == 1)
}

@Test func rtaBinCentersFollowLogSpacing() {
    #expect(abs(RTAAnalyzer.centerFrequency(bin: 0) - 40.0 * pow(400.0, 0.5 / 52.0)) < 0.000_1)
    #expect(abs(RTAAnalyzer.centerFrequency(bin: 51) - 40.0 * pow(400.0, 51.5 / 52.0)) < 0.000_1)

    var previous = 0.0
    for bin in 0..<RTAAnalyzer.displayBins {
        let hz = RTAAnalyzer.centerFrequency(bin: bin)
        let expected = 40.0 * pow(16_000.0 / 40.0, (Double(bin) + 0.5) / 52.0)
        #expect(abs(hz - expected) < 0.000_1)
        #expect(hz > previous)
        #expect(hz > 40)
        #expect(hz < 16_000)
        previous = hz
    }
}

@Test func rtaNormalizedHeightConvertsToAnalyzerDecibels() {
    #expect(RTAAnalyzer.dbMin == -80)
    #expect(RTAAnalyzer.dbMax == -10)
    #expect(abs(RTAAnalyzer.db(forNormalizedHeight: 0) - (-80)) < 0.000_1)
    #expect(abs(RTAAnalyzer.db(forNormalizedHeight: 1) - (-10)) < 0.000_1)
    #expect(abs(RTAAnalyzer.db(forNormalizedHeight: 0.5) - (-45)) < 0.000_1)

    let minus34 = Float((-34.0 + 80.0) / 70.0)
    #expect(abs(RTAAnalyzer.db(forNormalizedHeight: minus34) - (-34)) < 0.001)
}

@Test func rtaHoverReadoutFormatsFrequencyAndLevel() {
    #expect(RTAAnalyzer.formatHoverFrequency(63) == "63 Hz")
    #expect(RTAAnalyzer.formatHoverFrequency(250) == "250 Hz")
    #expect(RTAAnalyzer.formatHoverFrequency(1_250) == "1.25 kHz")
    #expect(RTAAnalyzer.formatHoverFrequency(12_600) == "12.6 kHz")

    #expect(RTAAnalyzer.formatHoverDecibels(normalizedHeight: 0) == "−∞ dB")
    let minus34 = Float((-34.0 + 80.0) / 70.0)
    #expect(RTAAnalyzer.formatHoverDecibels(normalizedHeight: minus34) == "−34 dB")
    #expect(RTAAnalyzer.formatHoverDecibels(normalizedHeight: 1) == "−10 dB")

    let silent = RTAAnalyzer.hoverReadout(bin: 0, normalizedHeight: 0)
    let loud = RTAAnalyzer.hoverReadout(bin: 51, normalizedHeight: 1)
    #expect(silent.contains("−∞ dB"))
    #expect(loud.contains("−10 dB"))
    #expect(silent.count == loud.count)
    #expect(RTAAnalyzer.defaultRangeLabel == "40 Hz  →  16 kHz")
}

@Test func rtaOctaveTicksAreOrderedIsoLandmarks() {
    let ticks = RTAAnalyzer.octaveTickPositions()
    #expect(ticks.map(\.hz) == [63, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000])
    #expect(ticks.map(\.label) == ["63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"])

    var previous = -1.0
    for tick in ticks {
        #expect(tick.x > previous)
        #expect(tick.x >= 0)
        #expect(tick.x <= 1)
        #expect(abs(tick.x - RTAAnalyzer.normalizedX(forHz: tick.hz)) < 0.000_000_1)
        previous = tick.x
    }
    #expect(abs(ticks.last!.x - 1) < 0.000_000_1)
    #expect(ticks.first!.x > 0)
}

@Test func rtaAxisLabelsStayInsideAndDoNotCollide() {
    for width in [180.0, 240.0, 320.0, 420.0] {
        let placements = RTAAnalyzer.axisLabelPlacements(width: width)
        #expect(!placements.isEmpty)
        #expect(placements.first?.label == "63")
        #expect(placements.last?.label == "16k")
        #expect(placements.first!.leadingX >= 0)
        #expect(placements.last!.trailingX <= width + 0.000_1)

        for i in 1..<placements.count {
            #expect(placements[i].hz > placements[i - 1].hz)
            #expect(placements[i].leadingX >= placements[i - 1].trailingX + 3 - 0.000_1)
        }
    }

    let wide = RTAAnalyzer.axisLabelPlacements(width: 420)
    #expect(wide.count == 9)
}

@Test func rtaHoverBinTracksBarColumns() {
    let width = 416.0
    let layout = RTAAnalyzer.barLayout(width: width)
    #expect(layout.count == 52)
    #expect(RTAAnalyzer.displayBinIndex(x: 0, width: width) == 0)
    #expect(RTAAnalyzer.displayBinIndex(x: width - 0.1, width: width) == 51)
    #expect(RTAAnalyzer.displayBinIndex(x: layout.x(forBin: 10) + layout.barWidth / 2, width: width) == 10)
}
