import AppKit
import Foundation
import Testing
@testable import PodProducerKit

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
    #expect(lounge.panelVisible)
    #expect(lounge.showsShowButton == false)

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
    window.contentView = host
    window.makeFirstResponder(field)
    DeckTextFocus.resign(in: window)
    #expect(window.firstResponder !== field)
    #expect(DeckTextFocus.isActivelyEditing(window.firstResponder) == false)

    #expect(LoungeProjectNameFocus.shouldRelease(on: .submit))
    #expect(LoungeProjectNameFocus.shouldRelease(on: .escape))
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
