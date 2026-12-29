import AppKit
import SwiftUI
import Testing
@testable import PodProducerKit

@Test func sampleRateLabelDropsTheDecimalOnWholeKilohertz() {
    #expect(DeckSampleRateFormat.label(48_000) == "48 kHz")
    #expect(DeckSampleRateFormat.label(96_000) == "96 kHz")
    #expect(DeckSampleRateFormat.label(44_100) == "44.1 kHz")
    #expect(DeckSampleRateFormat.label(88_200) == "88.2 kHz")
    #expect(DeckSampleRateFormat.label(22_050) == "22.1 kHz")
    #expect(DeckSampleRateFormat.label(0) == "— kHz")
}

@Test @MainActor func sampleRateReadoutStaysCompactAtMinimumWindowWidth() {
    let host = NSHostingView(rootView: DeckSampleRateReadout(sampleRate: 44_100))
    host.frame = NSRect(x: 0, y: 0, width: 960, height: 40)
    host.layoutSubtreeIfNeeded()
    let fitted = host.fittingSize
    #expect(fitted.width > 20)
    #expect(fitted.width < 90)
    #expect(fitted.height < 28)
    #expect(DeckSampleRateFormat.label(44_100).contains("kHz"))
}
