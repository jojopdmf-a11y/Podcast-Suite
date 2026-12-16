import AppKit
import SwiftUI
import Testing
@testable import PodProducerKit

/// A real mouse click is not sent. The fader’s drag handler and the strip’s tap
/// call `DeckStripSelection.apply`. This checks that call, and that the strip’s
/// hit marker fills the strip without opening a window (an extra window in the
/// parallel suite segfaults the runner).
@Test func faderResetsOnDoubleClickOrOptionAndIgnoresCommand() {
    #expect(FaderPointerReset.unityDb == 0)

    #expect(FaderPointerReset.shouldReset(clickCount: 1, option: false) == false)
    #expect(FaderPointerReset.shouldReset(clickCount: 2, option: false) == true)
    #expect(FaderPointerReset.shouldReset(clickCount: 3, option: false) == true)
    #expect(FaderPointerReset.shouldReset(clickCount: 1, option: true) == true)
    #expect(FaderPointerReset.shouldReset(clickCount: 2, option: true) == true)

    // Command-click still drags. Command does not cancel a double-click or an Option-click.
    #expect(FaderPointerReset.shouldReset(clickCount: 1, option: false, command: true) == false)
    #expect(FaderPointerReset.shouldReset(clickCount: 2, option: false, command: true) == true)
    #expect(FaderPointerReset.shouldReset(clickCount: 1, option: true, command: true) == true)

    #expect(FaderPointerReset.restoredDb(4.5, clickCount: 1, option: false) == 4.5)
    #expect(FaderPointerReset.restoredDb(4.5, clickCount: 2, option: false) == 0)
    #expect(FaderPointerReset.restoredDb(-12, clickCount: 1, option: true) == 0)
    #expect(FaderPointerReset.restoredDb(4.5, clickCount: 1, option: false, command: true) == 4.5)
    #expect(FaderPointerReset.restoredDb(6, clickCount: 2, option: false, defaultValue: -3) == -3)
}

@Test func panCentersOnDoubleClickOnly() {
    #expect(PanPointerReset.center == 0)
    #expect(PanPointerReset.shouldCenter(clickCount: 1) == false)
    #expect(PanPointerReset.shouldCenter(clickCount: 2) == true)
    // Option resets the fader, not the pan.
    #expect(PanPointerReset.shouldCenter(clickCount: 1, option: true) == false)
    #expect(PanPointerReset.shouldCenter(clickCount: 2, option: true) == true)
    #expect(PanPointerReset.restored(-0.4, clickCount: 1) == -0.4)
    #expect(PanPointerReset.restored(-0.4, clickCount: 2) == 0)
    #expect(PanPointerReset.restored(0.8, clickCount: 1, option: true) == 0.8)
}

@Test func stripNameRenamesOnDoubleClickOnly() {
    #expect(StripNamePointer.shouldRename(clickCount: 1, canRename: true) == false)
    #expect(StripNamePointer.shouldRename(clickCount: 2, canRename: true) == true)
    #expect(StripNamePointer.shouldRename(clickCount: 2, canRename: false) == false)
}

@Test func pointerSelectsTheStripAndMaster() {
    #expect(DeckStripSelection.showsSelectButton == false)
    #expect(DeckStripSelection.selectsStrip(on: .background))
    #expect(DeckStripSelection.selectsStrip(on: .faderDrag))
    #expect(DeckStripSelection.selectsStrip(on: .control))

    var selected = 2
    DeckStripSelection.apply(.background) { selected = 1 }
    #expect(selected == 1)
    DeckStripSelection.apply(.faderDrag) { selected = 2 }
    #expect(selected == 2)
    DeckStripSelection.apply(.control) { selected = ChannelStripState.masterID }
    #expect(selected == ChannelStripState.masterID)
}

@Test @MainActor func channelStripHitTargetFillsTheStripWithoutASelectButton() {
    let plain = layOutStrip(noiseReduction: false)
    #expect(plain.sel == false)
    #expect(plain.nr == false)
    #expect(abs(plain.hitWidth - ChannelStripView.stripWidth) < 2)
    #expect(plain.hitHeight > 280)

    let cleaned = layOutStrip(noiseReduction: true)
    #expect(cleaned.sel == false)
    #expect(cleaned.nr)
}

private struct SelectionProbe: View {
    var noiseReduction = false
    @State private var channel = ChannelStripState.voice(slot: 1, speakerNumber: 1, name: "Host")

    var body: some View {
        ChannelStripView(
            channel: $channel,
            faderDb: Binding(get: { channel.faderDb }, set: { channel.faderDb = $0 }),
            autoDriven: false,
            isSelected: false,
            hardwareInputChannels: 2,
            onSelect: {},
            onChange: {},
            showsNoiseReduction: noiseReduction
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}

private struct LaidOutStrip {
    var hitWidth: CGFloat
    var hitHeight: CGFloat
    var nr: Bool
    var sel: Bool
}

@MainActor
private func layOutStrip(noiseReduction: Bool) -> LaidOutStrip {
    let host = NSHostingView(
        rootView: SelectionProbe(noiseReduction: noiseReduction).frame(width: ChannelStripView.stripWidth)
    )
    let width = ChannelStripView.stripWidth
    host.frame = NSRect(x: 0, y: 0, width: width, height: 800)
    host.layoutSubtreeIfNeeded()
    let hit = findMarker("decks.strip.hit", in: host)
    let texts = markerNames(in: host)
    return LaidOutStrip(
        hitWidth: hit?.bounds.width ?? -1,
        hitHeight: hit?.bounds.height ?? -1,
        nr: findMarker("decks.nr.slot", in: host) != nil,
        sel: texts.contains("SEL")
    )
}

@MainActor
private func findMarker(_ identifier: String, in view: NSView) -> NSView? {
    if view.identifier?.rawValue == identifier { return view }
    for child in view.subviews {
        if let found = findMarker(identifier, in: child) { return found }
    }
    return nil
}

@MainActor
private func markerNames(in view: NSView) -> [String] {
    var found: [String] = []
    func visit(_ view: NSView) {
        if let id = view.identifier?.rawValue { found.append(id) }
        if let text = view as? NSTextField { found.append(text.stringValue) }
        for child in view.subviews { visit(child) }
    }
    visit(view)
    return found
}
