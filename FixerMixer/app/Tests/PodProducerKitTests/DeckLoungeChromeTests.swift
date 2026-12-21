import AppKit
import Foundation
import SwiftUI
import Testing
@testable import PodProducerKit

@Test func selectingAChannelOrMasterLeavesAllTracksAlone() {
    var allTracks = DeckWaveformScope()
    allTracks.showAll()
    #expect(allTracks.showAllTracks)
    allTracks.selectChannel()
    #expect(allTracks.showAllTracks)
    allTracks.selectChannel()
    #expect(allTracks.showAllTracks)

    var oneTrack = DeckWaveformScope()
    #expect(oneTrack.showAllTracks == false)
    oneTrack.selectChannel()
    #expect(oneTrack.showAllTracks == false)
    oneTrack.showAll()
    oneTrack.showOne()
    #expect(oneTrack.showAllTracks == false)
    oneTrack.selectChannel()
    #expect(oneTrack.showAllTracks == false)
}

@Test func selectingAChannelLeavesDSPVisibilityAlone() {
    var hidden = DeckDSPChrome(allowHiding: true)
    hidden.hide()
    hidden.selectChannel()
    #expect(hidden.hidden)
    #expect(hidden.panelVisible == false)
    #expect(hidden.showsShowButton)
    hidden.show()
    hidden.selectChannel()
    #expect(hidden.panelVisible)
    #expect(hidden.showsHideButton)
    #expect(hidden.hidden == false)

    var shown = DeckDSPChrome(allowHiding: true)
    shown.selectChannel()
    #expect(shown.hidden == false)
    #expect(shown.panelVisible)

    var locked = DeckDSPChrome(allowHiding: false)
    locked.hide()
    locked.selectChannel()
    #expect(locked.panelVisible)
    #expect(locked.hidden == false)
}

@Test func meterMarksUseTheFaderDbListOnTheSixtyDbScale() {
    #expect(MeterDbScaleMarks.faderMarks == [12, 0, -12, -24, -36, -48, -60])
    #expect(MeterDbScaleMarks.marks == [0, -12, -24, -36, -48, -60])
    #expect(MeterDbScaleMarks.marks == MeterDbScaleMarks.faderMarks.filter { $0 <= 0 && $0 >= -MeterDbScaleMarks.spanDb })
    #expect(MeterDbScaleMarks.fractionFromTop(0) == 0)
    #expect(abs(MeterDbScaleMarks.fractionFromTop(-12) - 0.2) < 0.0001)
    #expect(abs(MeterDbScaleMarks.fractionFromTop(-30) - 0.5) < 0.0001)
    #expect(MeterDbScaleMarks.fractionFromTop(-60) == 1)
    #expect(MeterDbScaleMarks.label(0) == "0")
    #expect(MeterDbScaleMarks.label(-12) == "-12")
    #expect(MeterDbScaleMarks.label(-60) == "-60")
    // 0 dBFS is the top of the meter. The fader’s 0 is lower, because +12 is the top of the cap.
    #expect(abs(MeterDbScaleMarks.faderFractionFromTop(0) - (12.0 / 72.0)) < 0.0001)
    #expect(MeterDbScaleMarks.fractionFromTop(0) != MeterDbScaleMarks.faderFractionFromTop(0))
}

@Test @MainActor func meterNumbersSitBetweenEachMeterAndTheFader() {
    let slots = MeterDbScaleMarks.slots
    #expect(slots.leftNumbers.lowerBound - slots.inMeter.upperBound == MeterDbScaleMarks.columnGap)
    #expect(slots.fader.lowerBound - slots.leftNumbers.upperBound == MeterDbScaleMarks.columnGap)
    #expect(slots.rightNumbers.lowerBound - slots.fader.upperBound == MeterDbScaleMarks.columnGap)
    #expect(slots.outMeter.lowerBound - slots.rightNumbers.upperBound == MeterDbScaleMarks.columnGap)
    #expect(slots.leftNumbers.upperBound - slots.leftNumbers.lowerBound == MeterDbScaleMarks.labelWidth)
    #expect(slots.rightNumbers.upperBound - slots.rightNumbers.lowerBound == MeterDbScaleMarks.labelWidth)
    #expect(slots.fader.upperBound - slots.fader.lowerBound == MeterDbScaleMarks.faderSlotWidth)
    #expect(VerticalFader.trackWidth == MeterDbScaleMarks.faderSlotWidth)
    #expect(slots.inMeter.lowerBound == 0)
    #expect(slots.outMeter.upperBound == MeterDbScaleMarks.reservedRowWidth)
    // 8pt padding on each side of the 133pt strip.
    #expect(MeterDbScaleMarks.reservedRowWidth <= ChannelStripView.stripWidth - 16)
    #expect(slots.leftNumbers.upperBound <= slots.fader.lowerBound)
    #expect(slots.fader.upperBound <= slots.rightNumbers.lowerBound)
}

@Test @MainActor func hidingDSPIsOffUntilTheLoungeTurnsItOn() {
    let standalone = MixerSession()
    #expect(standalone.allowHidingDSP == false)
    #expect(standalone.exportIntoValet == false)

    var locked = DeckDSPChrome(allowHiding: false)
    #expect(locked.panelVisible)
    #expect(locked.showsHideButton == false)
    #expect(locked.showsShowButton == false)
    locked.hide()
    #expect(locked.panelVisible)
    #expect(locked.hidden == false)

    var lounge = DeckDSPChrome(allowHiding: true)
    #expect(lounge.panelVisible)
    #expect(lounge.showsHideButton)
    #expect(lounge.showsShowButton == false)
    lounge.hide()
    #expect(lounge.panelVisible == false)
    #expect(lounge.showsShowButton)
    lounge.show()
    #expect(lounge.panelVisible)
    #expect(lounge.showsHideButton)
    lounge.hide()
    lounge.selectChannel()
    #expect(lounge.panelVisible == false)
    #expect(lounge.showsShowButton)

    let session = MixerSession()
    session.allowHidingDSP = true
    session.masterComp.bypass = true
    var chrome = DeckDSPChrome(allowHiding: session.allowHidingDSP)
    chrome.hide()
    chrome.show()
    chrome.selectChannel()
    #expect(session.masterComp.bypass)
    #expect(session.voices.isEmpty)

    let model = ProducerLoungeModel()
    #expect(model.session.allowHidingDSP)
    #expect(model.session.exportIntoValet)
    #expect(model.session.suppressExportReveal)
    #expect(model.session.hideStripRemoveButton)
    #expect(model.session.compactLoungeStrips)
    #expect(MixerSession().compactLoungeStrips == false)
}

@Test @MainActor func textFocusKeepsSpaceForNotesAndReleasesTheProjectName() {
    let notes = NSTextView()
    notes.isEditable = true
    notes.isFieldEditor = false
    #expect(DeckTextFocus.isActivelyEditing(notes))
    notes.isEditable = false
    #expect(DeckTextFocus.isActivelyEditing(notes) == false)

    let editor = NSTextView()
    editor.isEditable = true
    editor.isFieldEditor = true
    #expect(DeckTextFocus.isActivelyEditing(editor))

    let field = NSTextField(string: "Macro Dirt Fix 2")
    #expect(DeckTextFocus.isActivelyEditing(field) == false)
    #expect(DeckTextFocus.isActivelyEditing(nil) == false)
    #expect(DeckTextFocus.isActivelyEditing(NSButton()) == false)

    let host = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
    field.frame = NSRect(x: 0, y: 0, width: 100, height: 22)
    host.addSubview(field)
    #expect(DeckTextFocus.hitIsTextInput(field))
    #expect(DeckTextFocus.hitIsTextInput(host) == false)

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 120, height: 28),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    // isReleasedWhenClosed defaults to true, so close() would release the window
    // and ARC would release it again. Turn that off, then close once at the end.
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    window.makeFirstResponder(field)
    DeckTextFocus.resign(in: window)
    #expect(window.firstResponder !== field)
    #expect(DeckTextFocus.isActivelyEditing(window.firstResponder) == false)

    #expect(LoungeProjectNameFocus.shouldRelease(on: .submit))
    #expect(LoungeProjectNameFocus.shouldRelease(on: .escape))
}

@Test @MainActor func textInputHitCoversATextEditorScrollChainButNotAPlainScrollView() {
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 180, height: 40))
    text.isEditable = true
    text.string = "Project notes"
    let editor = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
    editor.documentView = text
    let clip = editor.contentView
    #expect(clip.documentView is NSTextView)

    #expect(DeckTextFocus.hitIsTextInput(text))
    #expect(DeckTextFocus.hitIsTextInput(editor))
    #expect(DeckTextFocus.hitIsTextInput(clip))

    let plainDocument = NSView(frame: NSRect(x: 0, y: 0, width: 180, height: 400))
    let plain = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
    plain.documentView = plainDocument
    #expect(plain.documentView is NSTextView == false)
    #expect(DeckTextFocus.hitIsTextInput(plain) == false)
    #expect(DeckTextFocus.hitIsTextInput(plain.contentView) == false)
    #expect(DeckTextFocus.hitIsTextInput(plainDocument) == false)
}

@Test @MainActor func exportDefaultsStayPutAndALoungeMixLandsBesideTheSource() async throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("deck-export-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let empty = MixerSession()
    empty.suppressExportReveal = true
    let refused = scratch.appendingPathComponent("refused", isDirectory: true)
    empty.bounce(items: empty.makeExportItems(), folder: refused, sampleRate: .native, format: .wav16)
    #expect(empty.isBouncing == false)
    #expect(empty.status == "Load tracks before exporting.")
    #expect(FileManager.default.fileExists(atPath: refused.path) == false)

    #expect(DeckExportAccess.canPresent(
        blocksWhileRecording: true, hasSession: true, frameCount: 48, isRecording: true, isBouncing: false
    ) == false)
    #expect(DeckExportAccess.canPresent(
        blocksWhileRecording: false, hasSession: true, frameCount: 48, isRecording: true, isBouncing: false
    ))
    #expect(DeckExportAccess.canPresent(
        blocksWhileRecording: true, hasSession: true, frameCount: 0, isRecording: false, isBouncing: false
    ) == false)
    #expect(DeckExportAccess.canPresent(
        blocksWhileRecording: true, hasSession: false, frameCount: 48, isRecording: false, isBouncing: false
    ) == false)
    #expect(DeckExportAccess.canPresent(
        blocksWhileRecording: true, hasSession: true, frameCount: 48, isRecording: false, isBouncing: true
    ) == false)

    let standalone = MixerSession()
    standalone.sourceFolder = scratch
    let suggested = standalone.suggestedExportFolder()
    #expect(suggested.standardizedFileURL.path == scratch.appendingPathComponent("FixerMixer_bounce").standardizedFileURL.path)
    #expect(FileManager.default.fileExists(atPath: suggested.path) == false)
    #expect(standalone.exportIntoValet == false)

    let source = scratch.appendingPathComponent("host.wav")
    let frames = 4_800
    try WAVIO.write(
        url: source,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: Array(repeating: 0.2, count: frames))
    )
    let original = try Data(contentsOf: source)

    let session = MixerSession()
    session.suppressExportReveal = true
    session.exportIntoValet = true
    session.recordDirectoryOverride = scratch.appendingPathComponent("recovery", isDirectory: true)
    session.importAudioFiles([source], append: false)
    #expect(session.frameCount > 0)
    let all = session.makeExportItems()
    let allOn = all.allSatisfy { $0.enabled }
    #expect(allOn)
    let mixChecked = all.contains { $0.kind == .mix && $0.enabled }
    #expect(mixChecked)
    let mixOnly = session.makeExportItems(mixOnly: true)
    let stemsOff = mixOnly.allSatisfy { $0.kind == .mix || $0.enabled == false }
    #expect(stemsOff)
    let onlyMix = mixOnly.first { $0.kind == .mix }?.enabled == true
    #expect(onlyMix)

    final class FolderBox: @unchecked Sendable {
        var url: URL?
    }
    let box = FolderBox()
    session.onBounceFinished = { box.url = $0 }
    let folder = session.suggestedExportFolder()
    session.bounce(items: mixOnly, folder: folder, sampleRate: .native, format: .wav16)

    let deadline = Date().addingTimeInterval(25)
    while session.isBouncing, Date() < deadline {
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    #expect(session.isBouncing == false)
    let written = try #require(box.url)
    #expect(session.status.contains("TheValet"))
    let files = try FileManager.default.contentsOfDirectory(at: written, includingPropertiesForKeys: nil)
    let audio = files.filter { ["wav", "aiff", "aif"].contains($0.pathExtension.lowercased()) }
    #expect(audio.map { $0.deletingPathExtension().lastPathComponent } == ["mix"])
    #expect(try Data(contentsOf: source) == original)
}

@Test @MainActor func newStripsLeaveDeEssBypassedUntilTheLoungeAsks() {
    let standalone = MixerSession()
    #expect(standalone.deEssEngagedOnNewStrips == false)
    #expect(standalone.capAllTracksWaveform == false)
    #expect(standalone.addSelectedLivesInValet == false)
    #expect(standalone.hideStripRemoveButton == false)
    var quiet = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Host")
    standalone.applyNewSpeakerDefaults(to: &quiet)
    #expect(quiet.deess.bypass)
    #expect(quiet.voice.deVerbBypass == false)

    let lounge = MixerSession()
    lounge.deEssEngagedOnNewStrips = true
    var engaged = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Host")
    lounge.applyNewSpeakerDefaults(to: &engaged)
    #expect(engaged.deess.bypass == false)

    var storedOff = engaged
    storedOff.deess.bypass = true
    var loaded = engaged
    MixerMixFile.apply(MixerMixFile.snapshot(storedOff), to: &loaded)
    #expect(loaded.deess.bypass)

    var storedOn = engaged
    storedOn.deess.bypass = false
    var loadedOn = quiet
    MixerMixFile.apply(MixerMixFile.snapshot(storedOn), to: &loadedOn)
    #expect(loadedOn.deess.bypass == false)
}

@Test func allTracksKeepsTheOneTrackHeightWhenTheLoungeCapsIt() {
    #expect(DeckWaveformColumn.reservedWaveHeight(showAllTracks: false, capAllTracks: false) == DeckWaveformColumn.oneTrack)
    #expect(DeckWaveformColumn.reservedWaveHeight(showAllTracks: true, capAllTracks: false) == DeckWaveformColumn.allTracks)
    #expect(DeckWaveformColumn.reservedWaveHeight(showAllTracks: true, capAllTracks: true) == DeckWaveformColumn.oneTrack)

    let open = DeckWaveformColumn.columnHeights(available: 720, showAllTracks: false, capAllTracks: false)
    let capped = DeckWaveformColumn.columnHeights(available: 720, showAllTracks: true, capAllTracks: true)
    let growing = DeckWaveformColumn.columnHeights(available: 720, showAllTracks: true, capAllTracks: false)
    #expect(capped.wave == open.wave)
    #expect(capped.bay == open.bay)
    #expect(capped.wave < growing.wave || capped.bay >= DeckWaveformColumn.minimumBay)
    #expect(capped.bay + 0.1 >= DeckWaveformColumn.minimumBay)
    #expect(capped.wave + capped.bay <= 720)
}

@Test func shortLoungeRoomCapsTheWaveAndScrollsTheStrips() {
    let floor = ChannelStripBayFloor.lounge
    let two = DeckWaveformColumn.twoLaneBox
    let three = DeckWaveformColumn.threeLaneBox
    #expect(two >= DeckWaveformColumn.loungeWaveFloor)
    #expect(three > two)
    #expect(DeckWaveformColumn.overviewBox(lanes: 2) == two)

    let tall = DeckWaveformColumn.loungeFit(viewport: 980)
    #expect(tall.needsScroll == false)
    #expect(tall.wave == three)
    #expect(abs(tall.contentHeight - 980) < 0.01)
    #expect(tall.row >= floor)

    // Two lanes plus the strip are taller than this desk. The waveform shortens
    // to its floor before the room scrolls. This desk is too short even for that.
    let laptop = DeckWaveformColumn.loungeFit(viewport: 640)
    #expect(laptop.needsScroll)
    #expect(laptop.wave == DeckWaveformColumn.loungeWaveFloor)
    #expect(laptop.row >= floor)
    #expect(laptop.contentHeight > 640)

    let tight = DeckWaveformColumn.loungeFit(viewport: 400)
    #expect(tight.needsScroll)
    #expect(tight.wave == DeckWaveformColumn.loungeWaveFloor)
    #expect(tight.row >= floor)

    // One track and All Tracks call this same fit.
    #expect(DeckWaveformColumn.loungeFit(viewport: 400) == tight)

    let maximized = DeckWaveformColumn.loungeFit(viewport: 1100)
    #expect(maximized.needsScroll == false)
    #expect(maximized.wave == three)

    let justFitsTwo = two + DeckWaveformColumn.spacing + floor
    let atTwo = DeckWaveformColumn.loungeFit(viewport: justFitsTwo)
    #expect(atTwo.needsScroll == false)
    #expect(abs(atTwo.wave - two) < 0.01)
    #expect(atTwo.row + 0.1 >= floor)
}

@Test func hiddenDSPStillReachesThePan() {
    let quiet = ChannelStripBayFloor.points(showsRemoveButton: false)
    let withButton = ChannelStripBayFloor.points(showsRemoveButton: true)
    #expect(withButton - quiet == ChannelStripBayFloor.removeButton + ChannelStripBayFloor.sectionGap)
    #expect(quiet > DeckWaveformColumn.minimumBay)
    #expect(ChannelStripBayFloor.lounge == quiet)

    let room = DeckWaveformColumn.twoLaneBox + DeckWaveformColumn.spacing + quiet
    let fits = DeckWaveformColumn.loungeFit(viewport: room, bayFloor: quiet)
    #expect(fits.needsScroll == false)
    #expect(fits.row + 0.1 >= quiet)
    #expect(abs(fits.wave - DeckWaveformColumn.twoLaneBox) < 0.01)

    let short = DeckWaveformColumn.loungeFit(viewport: room - 40, bayFloor: quiet)
    #expect(short.needsScroll == false)
    #expect(short.row + 0.1 >= quiet)
    #expect(abs(short.wave - (DeckWaveformColumn.twoLaneBox - 40)) < 0.5)
    #expect(short.contentHeight + 0.1 >= short.wave + DeckWaveformColumn.spacing + short.row)

    // A desk just taller than the old 564 floor used to clip a strip that has the
    // Remove button. The waveform gives up height so the row can hold that strip
    // without scrolling.
    let desk = DeckWaveformColumn.oneTrack + DeckWaveformColumn.spacing + DeckWaveformColumn.minimumBay + 20
    let clipped = DeckWaveformColumn.loungeFit(viewport: desk, bayFloor: withButton)
    #expect(desk < DeckWaveformColumn.oneTrack + DeckWaveformColumn.spacing + withButton)
    #expect(clipped.needsScroll == false)
    #expect(clipped.row + 0.1 >= withButton)
    #expect(clipped.wave + 0.5 < DeckWaveformColumn.twoLaneBox)
    #expect(abs(clipped.contentHeight - desk) < 0.5)
}

@Test @MainActor func voiceStripMinimumFitsInTheBayFloor() {
    let host = NSHostingView(rootView: VoiceStripProbe().frame(width: ChannelStripView.stripWidth))
    host.frame = NSRect(x: 0, y: 0, width: ChannelStripView.stripWidth, height: 40)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: ChannelStripView.stripWidth, height: 40),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    // isReleasedWhenClosed defaults to true, so close() would release the window
    // and ARC would release it again. Turn that off, then close once at the end.
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    let measured = host.fittingSize.height
    let allowed = ChannelStripBayFloor.lounge - ChannelStripBayFloor.clusterPadding
    #expect(measured > 300)
    #expect(measured <= allowed + 2)
}

@Test @MainActor func compactLoungeStripIsShorterAndStillReachesThePan() {
    let standard = ChannelStripBayFloor.lounge
    let compact = ChannelStripBayFloor.loungeCompact
    #expect(standard - compact >= 40)
    #expect(compact > DeckWaveformColumn.minimumBay - 80)

    let full = DeckWaveformColumn.loungeFit(viewport: 720, bayFloor: compact)
    #expect(full.needsScroll == false)
    #expect(full.wave == DeckWaveformColumn.twoLaneBox)
    #expect(full.row + 0.1 >= compact)

    let between = DeckWaveformColumn.loungeFit(viewport: compact + 10 + 120, bayFloor: compact)
    #expect(between.needsScroll == false)
    #expect(abs(between.wave - 120) < 0.5)
    #expect(between.row + 0.1 >= compact)

    let host = NSHostingView(
        rootView: VoiceStripProbe(compact: true).frame(width: ChannelStripView.stripWidth)
    )
    host.frame = NSRect(x: 0, y: 0, width: ChannelStripView.stripWidth, height: 40)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: ChannelStripView.stripWidth, height: 40),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    // isReleasedWhenClosed defaults to true, so close() would release the window
    // and ARC would release it again. Turn that off, then close once at the end.
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    let measured = host.fittingSize.height
    let allowed = compact - ChannelStripBayFloor.clusterPadding
    #expect(measured > 280)
    #expect(measured <= allowed + 2)
    #expect(ChannelStripBayFloor.compactFaderMin == VerticalFader.compactMinSectionHeight)
    #expect(ChannelStripBayFloor.compactLinkGap < ChannelStripView.linkGap)
}

private struct VoiceStripProbe: View {
    var compact = false
    @State private var channel = ChannelStripState.voice(slot: 1, speakerNumber: 1, name: "Host")

    var body: some View {
        ChannelStripView(
            channel: $channel,
            faderDb: Binding(
                get: { channel.faderDb },
                set: { channel.faderDb = $0 }
            ),
            autoDriven: false,
            isSelected: true,
            hardwareInputChannels: 2,
            onSelect: {},
            onChange: {},
            compactVertical: compact
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}

@Test @MainActor func stripFloorUsesTheLiveFaderAndLinkGap() {
    #expect(ChannelStripBayFloor.linkGap == ChannelStripView.linkGap)
    #expect(ChannelStripBayFloor.faderMin == VerticalFader.minSectionHeight)
}

@Test @MainActor func laterSpeakerStripsInTheLoungeAlsoStartWithDeEssOn() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("deess-paths-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    func mono(_ name: String) throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try WAVIO.write(
            url: url,
            buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: Array(repeating: 0.1, count: 4_800))
        )
        return url
    }

    let host = try mono("host.wav")
    let guest = try mono("guest.wav")
    let third = try mono("third.wav")

    let standalone = MixerSession()
    standalone.importAudioFiles([host, guest], append: false)
    #expect(standalone.voices.count == 2)
    #expect(standalone.voices.allSatisfy { $0.deess.bypass })

    let lounge = MixerSession()
    lounge.deEssEngagedOnNewStrips = true
    lounge.importAudioFiles([host, guest], append: false)
    #expect(lounge.voices.count == 2)
    #expect(lounge.voices.allSatisfy { $0.deess.bypass == false })

    lounge.voices[0].deess.bypass = true
    lounge.importAudioFiles([third], append: true)
    #expect(lounge.voices.count == 3)
    #expect(lounge.voices[0].deess.bypass)
    #expect(lounge.voices[1].deess.bypass == false)
    #expect(lounge.voices[2].deess.bypass == false)

    let folder = scratch.appendingPathComponent("speakers", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in ["Speaker_1.wav", "Speaker_2.wav"] {
        try WAVIO.write(
            url: folder.appendingPathComponent(name),
            buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: Array(repeating: 0.1, count: 4_800))
        )
    }
    let fromStrip = MixerSession()
    fromStrip.deEssEngagedOnNewStrips = true
    fromStrip.loadStripperFolder(folder)
    #expect(fromStrip.voices.count == 2)
    #expect(fromStrip.voices.allSatisfy { $0.deess.bypass == false })

    let model = ProducerLoungeModel()
    model.session.newTrack()
    model.session.newTrack()
    #expect(model.session.voices.count == 2)
    #expect(model.session.voices.allSatisfy { $0.deess.bypass == false })
    model.session.voices[0].inputChannel = 0
    let order = model.session.displayChannelOrder
    model.session.moveChannel(fromID: order[1], toID: order[0])
    #expect(model.session.voices.allSatisfy { $0.deess.bypass == false })

    model.session.voices[1].deess.bypass = true
    let saved = model.captureDocument()
    let restored = ProducerLoungeModel()
    restored.restore(document: saved) { _ in nil }
    let keptOn = restored.session.voices.first { $0.speakerNumber == 1 }
    let keptOff = restored.session.voices.first { $0.speakerNumber == 2 }
    #expect(keptOn?.deess.bypass == false)
    #expect(keptOff?.deess.bypass == true)

    let old = MixerSession()
    old.newTrack()
    old.newTrack()
    #expect(old.voices.allSatisfy { $0.deess.bypass })
    let opened = ProducerLoungeModel()
    opened.restore(document: old.producerDocument()) { _ in nil }
    #expect(opened.session.voices.count == 2)
    #expect(opened.session.voices.allSatisfy { $0.deess.bypass })

    let dropped = ProducerLoungeModel()
    dropped.importDepotFiles(
        [ProducerDepotFile(url: host, assetID: "host", displayName: "Host")],
        append: false
    )
    #expect(dropped.session.voices.count == 1)
    #expect(dropped.session.voices[0].deess.bypass == false)
    dropped.setRecordingForTest(true)
    dropped.importDepotFiles(
        [ProducerDepotFile(url: guest, assetID: "guest", displayName: "Guest")],
        append: true
    )
    #expect(dropped.session.voices.count == 1)
    dropped.setRecordingForTest(false)
    dropped.importDepotFiles(
        [ProducerDepotFile(url: guest, assetID: "guest", displayName: "Guest")],
        append: true
    )
    #expect(dropped.session.voices.count == 2)
    #expect(dropped.session.voices[1].deess.bypass == false)
}
