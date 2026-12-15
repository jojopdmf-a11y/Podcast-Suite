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
    window.contentView = host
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
