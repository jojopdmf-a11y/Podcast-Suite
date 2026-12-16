import AppKit
import AVFoundation
import Foundation
import SwiftUI
import Testing
@testable import PodStripperKit

@Test @MainActor func loungePreviewButtonsStayOffUntilAPreviewerIsSupplied() {
    #expect(StripperLoungeModel.showsPreviewButton(chrome: .standalone, previewToggleIsSet: false) == false)
    #expect(StripperLoungeModel.showsPreviewButton(chrome: .standalone, previewToggleIsSet: true) == false)
    #expect(StripperLoungeModel.showsPreviewButton(chrome: .lounge, previewToggleIsSet: false) == false)
    #expect(StripperLoungeModel.showsPreviewButton(chrome: .lounge, previewToggleIsSet: true))
    #expect(StripperLoungeModel.showsNamingCardPlayButton(chrome: .lounge) == false)
    #expect(StripperLoungeModel.showsNamingCardPlayButton(chrome: .standalone) == false)
    let model = StripperLoungeModel(chrome: .standalone)
    #expect(model.previewToggle == nil)
    #expect(model.isPreviewing == nil)
    #expect(model.stopPreview == nil)
}

@Test @MainActor func loungeHidesTheOutputFolderPicker() {
    #expect(StripperLoungeModel.showsChooseButton(inLounge: false))
    #expect(StripperLoungeModel.showsChooseButton(inLounge: true) == false)
    #expect(StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor").saveToLabel == "TheValet")
}

@Test @MainActor func stripperAboutNamesTheSuiteItIsGiven() {
    #expect(SpeakerModelCredit.partOfLine() == "Part of ClubPod")
    #expect(SpeakerModelCredit.partOfLine(suiteName: "PodParlor") == "Part of PodParlor")
    #expect(StripperLoungeModel(chrome: .standalone).suiteName == "ClubPod")
    #expect(StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor").suiteName == "PodParlor")
}

@Test func roomToneSliderSpeaksTheEngineValues() {
    #expect(RoomToneSetting.cliValue(for: 1) == "natural")
    #expect(RoomToneSetting.cliValue(for: 0) == "off")
    #expect(RoomToneSetting.cliValue(for: 0.5) == "-20")
    #expect(RoomToneSetting.caption(for: 1) == "NATURAL")
    #expect(RoomToneSetting.caption(for: 0) == "OFF")
}

@Test func introEndFieldAcceptsAClockOrStaysEmpty() {
    #expect(IntroEndField.parse("") == .automatic)
    #expect(IntroEndField.parse("   ") == .automatic)
    #expect(IntroEndField.parse("1:05") == .seconds(65))
    #expect(IntroEndField.parse("90") == .seconds(90))
    #expect(IntroEndField.parse("1:60") == .invalid)
    #expect(IntroEndField.parse("nope") == .invalid)
}

@Test @MainActor func elapsedClockStaysReadable() {
    #expect(EngineRunner.formatElapsed(0) == "0s")
    #expect(EngineRunner.formatElapsed(75) == "1m 15s")
    #expect(EngineRunner.formatElapsed(3661) == "1h 1m 01s")
}

@Test func stemRowsFillThePanelAndGrowWithIt() {
    let floor = StripStemLayout.minimumPanelHeight(laneCount: 3)
    #expect(floor > 100)
    let inner = floor - StripStemLayout.verticalInset
    let atFloor = StripStemLayout.rowHeights(innerHeight: inner, laneCount: 3, showsSource: true)
    #expect(atFloor.lane + 0.01 >= StripStemLayout.minimumLaneHeight)
    #expect(abs(atFloor.source + atFloor.lane * 3 - inner) < 0.01)

    let tall = StripStemLayout.rowHeights(innerHeight: 420, laneCount: 3, showsSource: true)
    #expect(tall.source == StripStemLayout.sourceRowHeight)
    #expect(tall.lane > atFloor.lane + 40)
    #expect(abs(tall.source + tall.lane * 3 - 420) < 0.01)

    let shorterWindow = StripStemLayout.rowHeights(innerHeight: 240, laneCount: 3, showsSource: true)
    #expect(shorterWindow.lane > StripStemLayout.minimumLaneHeight)
    #expect(shorterWindow.lane < tall.lane)
}

@Test func sixLanesKeepTheReadableFloorByScrolling() {
    let three = StripStemLayout.minimumPanelHeight(laneCount: 3)
    let six = StripStemLayout.minimumPanelHeight(laneCount: 6)
    #expect(three > 100)
    #expect(six < three)
    #expect(six == StripStemLayout.verticalInset + StripStemLayout.sourceRowHeight + StripStemLayout.minimumLaneHeight)

    let roomy = StripStemLayout.lanePlan(innerHeight: 400, laneCount: 6, showsSource: true)
    #expect(roomy.scrolls == false)
    #expect(roomy.source == StripStemLayout.sourceRowHeight)
    #expect(roomy.lane > StripStemLayout.minimumLaneHeight)
    #expect(abs(roomy.source + roomy.lane * 6 - 400) < 0.01)

    let tight = StripStemLayout.lanePlan(innerHeight: 140, laneCount: 6, showsSource: true)
    #expect(tight.scrolls)
    #expect(tight.lane == StripStemLayout.minimumLaneHeight)
    #expect(tight.source == StripStemLayout.sourceRowHeight)

    let threeStayPut = StripStemLayout.lanePlan(innerHeight: 140, laneCount: 3, showsSource: true)
    #expect(threeStayPut.scrolls == false)
}

@Test @MainActor func sixLanesStayReadableInTheLoungeColumn() {
    // Measured stripper column inside Lounge: 1280×840 → 948×743, 1280×800 → 948×703.
    // Depot at its default 332 pt. The room title sits above this column.
    let sizes: [(name: String, width: CGFloat, height: CGFloat)] = [
        ("default", 948, 743),
        ("short", 948, 703),
    ]
    var lines: [String] = []
    for size in sizes {
        let before = measureStemHost(width: size.width, height: size.height, lanes: 0, finished: false)
        let three = measureStemHost(width: size.width, height: size.height, lanes: 3, finished: true)
        let six = measureStemHost(width: size.width, height: size.height, lanes: 6, finished: true)
        lines.append(
            "\(size.name) \(Int(size.width))x\(Int(size.height)) before=\(fmt(before.panel)) three=\(fmt(three.panel)) lane=\(fmt(three.lane)) six=\(fmt(six.panel)) lane=\(fmt(six.lane)) scroll=\(six.scrolls) overflow3=\(fmt(three.overflow)) overflow6=\(fmt(six.overflow))"
        )
        #expect(before.panel > three.panel)
        #expect(three.panel > 100)
        #expect(three.scrolls == false)
        #expect(three.lane + 0.5 >= StripStemLayout.minimumLaneHeight)
        #expect(three.laneCount == 3)
        #expect(three.finder)
        #expect(three.tracksReady == false)
        #expect(six.panel > 40)
        #expect(six.laneCount == 6)
        #expect(six.lane + 0.5 >= StripStemLayout.minimumLaneHeight)
        #expect(six.finder)
        #expect(six.tracksReady == false)
        #expect(six.overflow < 1)
        #expect(three.overflow < 1)
        #expect(six.lanesOverlap == false)
        #expect(three.lanesOverlap == false)
        if six.scrolls {
            #expect(abs(six.lane - StripStemLayout.minimumLaneHeight) < 0.6)
        }
    }
    let short = measureStemHost(width: 948, height: 706, lanes: 6, finished: true)
    let tall = measureStemHost(width: 948, height: 946, lanes: 6, finished: true)
    #expect(tall.panel > short.panel + 80)
    print(lines.joined(separator: "\n"))
    print("short6 \(fmt(short.panel)) lane \(fmt(short.lane)) scroll \(short.scrolls); tall6 \(fmt(tall.panel)) lane \(fmt(tall.lane)) scroll \(tall.scrolls)")
}

@Test @MainActor func stemPanelKeepsTheDropZoneSlotWhenTheWindowChanges() {
    let short = measureDropZone(height: 760, stems: false)
    let tall = measureDropZone(height: 960, stems: false)
    let shortStems = measureDropZone(height: 760, stems: true)
    let tallStems = measureDropZone(height: 960, stems: true)
    #expect(short > 200)
    #expect(tall > short + 80)
    #expect(shortStems > 180)
    #expect(tallStems > shortStems + 80)
    // The naming card takes some of the slot. The panel must not collapse to a thin strip.
    #expect(shortStems > short * 0.45)
    #expect(shortStems < short)
    #expect(tallStems < tall)
}

@Test func playheadFractionClampsAndSeekMapsAcrossTheWaveform() {
    #expect(StripPlayhead.fraction(time: 0, duration: 0) == 0)
    #expect(StripPlayhead.fraction(time: 5, duration: 10) == 0.5)
    #expect(StripPlayhead.fraction(time: -2, duration: 10) == 0)
    #expect(StripPlayhead.fraction(time: 40, duration: 10) == 1)
    let middle = StripPlayhead.time(atX: 150, waveformOrigin: 50, waveformWidth: 200, duration: 8)
    #expect(abs((middle ?? -1) - 4) < 0.000_1)
    #expect(StripPlayhead.time(atX: 10, waveformOrigin: 50, waveformWidth: 200, duration: 8) == 0)
    #expect(StripPlayhead.time(atX: 10, waveformOrigin: 0, waveformWidth: 0, duration: 8) == nil)
}

@Test func waveformPeaksComeFromTheFileOffAFlatSilence() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("strip-peaks-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("tone.wav")
    try Data(peakedWAV()).write(to: url)
    let peaks = StripWaveformPeaksLoader.load(url: url, buckets: 8)
    #expect(peaks.duration > 0.4)
    #expect(peaks.duration < 0.7)
    #expect(peaks.peaks.count >= 4)
    let first = peaks.peaks.first ?? 1
    let last = peaks.peaks.last ?? 0
    #expect(last > first)
}

@Test func stubSplitWritesTracksWithoutAModelDownload() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("stripper-stub-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("episode.wav")
    let output = root.appendingPathComponent("out", isDirectory: true)
    try Data(silentWAV(frames: 48_000, rate: 48_000)).write(to: input)
    let written = try StripperStubJob.write(input: input, outputDir: output, audioFormat: .wav16)
    #expect(written.tracks.count == 3)
    let speaker = try AVAudioFile(forReading: written.tracks[0])
    #expect(speaker.length == 48_000)
    let json = try String(contentsOf: written.speakersJSON, encoding: .utf8)
    #expect(json.contains("Speaker_1"))
    #expect(json.contains("Music_and_SFX"))
}

/// One second-ish clip: silence, then a loud half, so the later buckets are taller.
private func peakedWAV() -> Data {
    let rate = 8_000
    let frames = 4_000
    let channels = 1
    let bits = 16
    let block = channels * bits / 8
    let dataBytes = frames * block
    var bytes = Data(count: 44 + dataBytes)
    func write(_ text: String, at offset: Int) {
        bytes.replaceSubrange(offset ..< (offset + text.count), with: Data(text.utf8))
    }
    write("RIFF", at: 0)
    write("WAVE", at: 8)
    write("fmt ", at: 12)
    write("data", at: 36)
    bytes.replaceSubrange(4 ..< 8, with: uint32(UInt32(36 + dataBytes)))
    bytes.replaceSubrange(16 ..< 20, with: uint32(16))
    bytes.replaceSubrange(20 ..< 22, with: uint16(1))
    bytes.replaceSubrange(22 ..< 24, with: uint16(UInt16(channels)))
    bytes.replaceSubrange(24 ..< 28, with: uint32(UInt32(rate)))
    bytes.replaceSubrange(28 ..< 32, with: uint32(UInt32(rate * block)))
    bytes.replaceSubrange(32 ..< 34, with: uint16(UInt16(block)))
    bytes.replaceSubrange(34 ..< 36, with: uint16(UInt16(bits)))
    bytes.replaceSubrange(40 ..< 44, with: uint32(UInt32(dataBytes)))
    for frame in frames / 2 ..< frames {
        var sample = Int16(12_000).littleEndian
        let start = 44 + frame * block
        bytes.replaceSubrange(start ..< (start + 2), with: Data(bytes: &sample, count: 2))
    }
    return bytes
}

private func silentWAV(frames: Int, rate: Int) -> Data {
    let channels = 2
    let bits = 16
    let block = channels * bits / 8
    let dataBytes = frames * block
    var bytes = Data(count: 44 + dataBytes)
    func write(_ text: String, at offset: Int) {
        bytes.replaceSubrange(offset..<(offset + text.count), with: Data(text.utf8))
    }
    write("RIFF", at: 0)
    write("WAVE", at: 8)
    write("fmt ", at: 12)
    write("data", at: 36)
    bytes.replaceSubrange(4..<8, with: uint32(UInt32(36 + dataBytes)))
    bytes.replaceSubrange(16..<20, with: uint32(16))
    bytes.replaceSubrange(20..<22, with: uint16(1))
    bytes.replaceSubrange(22..<24, with: uint16(UInt16(channels)))
    bytes.replaceSubrange(24..<28, with: uint32(UInt32(rate)))
    bytes.replaceSubrange(28..<32, with: uint32(UInt32(rate * block)))
    bytes.replaceSubrange(32..<34, with: uint16(UInt16(block)))
    bytes.replaceSubrange(34..<36, with: uint16(UInt16(bits)))
    bytes.replaceSubrange(40..<44, with: uint32(UInt32(dataBytes)))
    return bytes
}

private struct StemHostMeasure {
    var panel: CGFloat
    var lane: CGFloat
    var scrolls: Bool
    var overflow: CGFloat
    var finder: Bool
    var tracksReady: Bool
    var lanesOverlap: Bool
    var laneCount: Int
}

@MainActor
private func measureStemHost(width: CGFloat, height: CGFloat, lanes: Int, finished: Bool) -> StemHostMeasure {
    let model = StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor")
    model.inputURL = URL(fileURLWithPath: "/tmp/Macro Short.wav")
    model.inputTitle = "Macro Short.wav"
    model.inputDetail = "File selected in TheValet"
    model.previewToggle = { _ in }
    model.isPreviewing = { _ in false }
    model.previewPlayhead = { 0 }
    if lanes > 0 {
        model.namingVisible = true
        model.namingRows = (0 ..< lanes).map { index in
            let role = index == lanes - 1 ? "Music & SFX" : "Speaker \(index + 1)"
            return StripperEditableTrack(
                id: role,
                sourceURL: URL(fileURLWithPath: "/tmp/\(role).wav"),
                roleLabel: role,
                displayName: role
            )
        }
    }
    let runner = EngineRunner()
    if finished {
        let tracks = (0 ..< max(lanes, 3)).map { URL(fileURLWithPath: "/tmp/track-\($0).wav") }
        runner.result = EngineResult(outputDir: URL(fileURLWithPath: "/tmp/strip-out"), tracks: tracks)
        runner.elapsedSeconds = 136
        runner.percent = 100
        runner.message = "Saved 2 speaker tracks and a music/SFX track. Took 2m 16s."
    }
    let host = NSHostingView(
        rootView: StripperRootView(model: model, runner: runner).frame(width: width, height: height)
    )
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    // A programmatic NSWindow defaults isReleasedWhenClosed to true. close() then
    // releases it, and ARC releases it again when this function returns. The extra
    // release stays in the autorelease pool and crashes the next test (signal 11).
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()
    let panel = findIdentified("stripper.dropZone.slot", in: host)?.frame.height ?? -1
    let laneViews = (0 ..< lanes).compactMap { findIdentified("stripper.lane.slot.\($0)", in: host) }
    let laneHeights = laneViews.map(\.bounds.height)
    let lane = laneHeights.min() ?? -1
    let scrolls = hostContainsScroll(host)
    let overlap = laneFramesOverlap(laneViews, in: host)
    let overflow = contentOverflow(host)
    let finder = findIdentified("stripper.showInFinder.slot", in: host) != nil
    let tracksReady = findIdentified("stripper.tracksReady.slot", in: host) != nil
    return StemHostMeasure(
        panel: panel,
        lane: lane,
        scrolls: scrolls,
        overflow: overflow,
        finder: finder,
        tracksReady: tracksReady,
        lanesOverlap: overlap,
        laneCount: laneViews.count
    )
}

private func fmt(_ value: CGFloat) -> String {
    String(format: "%.1f", value)
}

@MainActor
private func findIdentified(_ identifier: String, in view: NSView) -> NSView? {
    if view.identifier?.rawValue == identifier { return view }
    for child in view.subviews {
        if let found = findIdentified(identifier, in: child) { return found }
    }
    return nil
}

@MainActor
private func hostContainsScroll(_ view: NSView) -> Bool {
    if view is NSScrollView { return true }
    return view.subviews.contains { hostContainsScroll($0) }
}

@MainActor
private func laneFramesOverlap(_ lanes: [NSView], in host: NSView) -> Bool {
    let frames = lanes.map { $0.convert($0.bounds, to: host) }.sorted { $0.maxY > $1.maxY }
    guard frames.count >= 2 else { return false }
    for index in 1 ..< frames.count {
        if frames[index].maxY > frames[index - 1].minY + 0.5 { return true }
    }
    return false
}

@MainActor
private func contentOverflow(_ host: NSView) -> CGFloat {
    var overflow: CGFloat = 0
    func walk(_ view: NSView) {
        if view !== host, viewIsInScrollDocument(view) == false {
            let frame = view.convert(view.bounds, to: host)
            overflow = max(overflow, host.bounds.height - frame.maxY < -1 ? frame.maxY - host.bounds.height : 0)
            overflow = max(overflow, frame.minY < -1 ? -frame.minY : 0)
            overflow = max(overflow, frame.maxX - host.bounds.width > 1 ? frame.maxX - host.bounds.width : 0)
            overflow = max(overflow, frame.minX < -1 ? -frame.minX : 0)
        }
        for child in view.subviews where (child is NSClipView) == false {
            walk(child)
        }
    }
    walk(host)
    return overflow
}

@MainActor
private func viewIsInScrollDocument(_ view: NSView) -> Bool {
    var current = view.superview
    while let node = current {
        if node is NSClipView { return true }
        current = node.superview
    }
    return false
}

@MainActor
private func measureDropZone(height: CGFloat, stems: Bool) -> CGFloat {
    let model = StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor")
    model.inputURL = URL(fileURLWithPath: "/tmp/Macro Short.wav")
    model.inputTitle = "Macro Short.wav"
    model.inputDetail = "File selected in TheValet"
    model.previewToggle = { _ in }
    model.isPreviewing = { _ in false }
    model.previewPlayhead = { 0 }
    if stems {
        model.namingVisible = true
        model.namingRows = ["Speaker 1", "Speaker 2", "Music & SFX"].map { role in
            StripperEditableTrack(
                id: role,
                sourceURL: URL(fileURLWithPath: "/tmp/\(role).wav"),
                roleLabel: role,
                displayName: role
            )
        }
    }
    let host = NSHostingView(rootView: StripperRootView(model: model).frame(width: 980, height: height))
    host.frame = NSRect(x: 0, y: 0, width: 980, height: height)
    let window = NSWindow(
        contentRect: host.frame,
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    // Same as measureStemHost: keep the window alive for ARC, then close it once.
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()
    return findSlot(in: host)?.frame.height ?? -1
}

@MainActor
private func findSlot(in view: NSView) -> NSView? {
    if view.identifier?.rawValue == "stripper.dropZone.slot" { return view }
    for child in view.subviews {
        if let found = findSlot(in: child) { return found }
    }
    return nil
}

private func uint16(_ value: UInt16) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 2)
}

private func uint32(_ value: UInt32) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 4)
}
