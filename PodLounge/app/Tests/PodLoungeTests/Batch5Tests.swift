import AppKit
import Foundation
import SwiftUI
import Testing
@testable import PodLounge
@testable import PodLoungeCore
@testable import PodStripperKit

@Test func newProjectsStoreAudioInTheValetFolder() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let package = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Show.podlounge"),
        name: "Show"
    )
    #expect(package.mediaFolderName == "theValet")
    #expect(FileManager.default.fileExists(atPath: package.rootURL.appendingPathComponent("theValet/originals").path))
    #expect(FileManager.default.fileExists(atPath: package.rootURL.appendingPathComponent("theValet/results").path))
    #expect(FileManager.default.fileExists(atPath: package.rootURL.appendingPathComponent("depot").path) == false)

    let source = try scratch.file("Guest.wav", "guest-bytes")
    let asset = try package.importMedia(from: source, kind: .original, producedBy: nil)
    #expect(asset.relativePath == "theValet/originals/Guest.wav")
    #expect(try Data(contentsOf: package.resolvedURL(for: asset)) == Data("guest-bytes".utf8))
    #expect(try Data(contentsOf: source) == Data("guest-bytes".utf8))
}

@Test func oldDepotFolderStillOpensAndIsNotMoved() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let created = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Legacy.podlounge"),
        name: "Legacy"
    )
    let root = created.rootURL
    try FileManager.default.moveItem(
        at: root.appendingPathComponent("theValet"),
        to: root.appendingPathComponent("depot")
    )
    let audio = root.appendingPathComponent("depot/originals/episode.wav")
    let bytes = Data("keep-these-bytes".utf8)
    try bytes.write(to: audio)
    let date = try FileManager.default.attributesOfItem(atPath: audio.path)[.modificationDate] as? Date
    created.manifest.assets = [
        DepotAsset(
            id: "legacy-asset",
            displayName: "episode.wav",
            kind: .original,
            relativePath: "depot/originals/episode.wav",
            byteCount: Int64(bytes.count),
            importedAt: Date(timeIntervalSince1970: 0),
            producedBy: nil
        ),
    ]
    try created.save()

    let opened = try ProjectPackage.open(at: root)
    #expect(opened.mediaFolderName == "depot")
    #expect(opened.missingAssetIDs.isEmpty)
    #expect(try Data(contentsOf: opened.resolvedURL(for: opened.manifest.assets[0])) == bytes)
    #expect(try FileManager.default.attributesOfItem(atPath: audio.path)[.modificationDate] as? Date == date)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("theValet").path) == false)

    let extra = try scratch.file("notes.wav", "new-bytes")
    let imported = try opened.importMedia(from: extra, kind: .original, producedBy: nil)
    #expect(imported.relativePath == "depot/originals/notes.wav")
    #expect(try Data(contentsOf: audio) == bytes)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("theValet").path) == false)

    let copy = try opened.saveAs(to: scratch.root.appendingPathComponent("Copy.podlounge"))
    #expect(copy.mediaFolderName == "depot")
    #expect(try Data(contentsOf: copy.resolvedURL(for: copy.manifest.assets[0])) == bytes)
    #expect(try Data(contentsOf: audio) == bytes)
}

@Test func whenBothFoldersExistTheValetIsUsedAndTheOldFileStays() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let package = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Both.podlounge"),
        name: "Both"
    )
    let old = package.rootURL.appendingPathComponent("depot/originals/old.wav")
    try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = Data("old-bytes".utf8)
    try bytes.write(to: old)
    package.manifest.assets = [
        DepotAsset(
            id: "old-asset",
            displayName: "old.wav",
            kind: .original,
            relativePath: "depot/originals/old.wav",
            byteCount: Int64(bytes.count),
            importedAt: Date(timeIntervalSince1970: 0),
            producedBy: nil
        ),
    ]
    try package.save()

    let opened = try ProjectPackage.open(at: package.rootURL)
    #expect(opened.mediaFolderName == "theValet")
    #expect(try Data(contentsOf: opened.resolvedURL(for: opened.manifest.assets[0])) == bytes)
    let source = try scratch.file("new.wav", "new-bytes")
    let imported = try opened.importMedia(from: source, kind: .original, producedBy: nil)
    #expect(imported.relativePath.hasPrefix("theValet/originals/"))
    #expect(try Data(contentsOf: old) == bytes)
    #expect(FileManager.default.fileExists(atPath: old.path))
}

@Test func addSelectedLandsOnTheSelectedTrackAtThePlayhead() {
    let spot = CutAddSelected.placement(
        clips: [(track: .episodeMix, end: 12)],
        selectedTrack: .musicBeds,
        playhead: 4.5
    )
    #expect(spot.track == .musicBeds)
    #expect(abs(spot.time - 4.5) < 0.000_1)

    let occupied = CutAddSelected.placement(
        clips: [(track: .musicBeds, end: 10)],
        selectedTrack: .musicBeds,
        playhead: 3
    )
    #expect(occupied.track == .musicBeds)
    #expect(occupied.time == 3)

    let negative = CutAddSelected.placement(clips: [], selectedTrack: .episodeMix, playhead: -8)
    #expect(negative.track == .episodeMix)
    #expect(negative.time == 0)

    let fallback = CutAddSelected.placement(
        clips: [(track: .episodeMix, end: 5)],
        selectedTrack: nil,
        playhead: 2
    )
    #expect(fallback.track == .introsOutrosAds)
    #expect(fallback.time == 2)

    let full = CutAddSelected.placement(
        clips: [
            (track: .episodeMix, end: 8),
            (track: .introsOutrosAds, end: 3),
            (track: .musicBeds, end: 20),
        ],
        selectedTrack: nil,
        playhead: 4
    )
    #expect(full.track == .episodeMix)
    #expect(full.time == 8)
}

@Test @MainActor func placingOnAnOccupiedSpotOverlapsAndUndoes() {
    let editor = TrimmerEditor()
    let existing = TrimmerClip(
        assetID: "first",
        track: .musicBeds,
        start: 0,
        inOffset: 0,
        length: 10,
        sourceDuration: 10
    )
    let spot = CutAddSelected.placement(
        clips: [(track: existing.track, end: existing.end)],
        selectedTrack: .musicBeds,
        playhead: 3
    )
    let added = TrimmerClip(
        assetID: "second",
        track: spot.track,
        start: spot.time,
        inOffset: 0,
        length: 4,
        sourceDuration: 4
    )
    editor.apply(label: "Place Clip", editor.document.placing(existing))
    editor.apply(label: "Place Clip", editor.document.placing(added))
    #expect(editor.document.clips.count == 2)
    #expect(editor.document.clips[0].assetID == "first")
    #expect(editor.document.clips[1].assetID == "second")
    #expect(abs(editor.document.clips[1].start - 3) < 0.000_1)
    editor.undoManager.undo()
    #expect(editor.document.clips.count == 1)
    #expect(editor.document.clips[0].assetID == "first")
}

@Test func leaveCopyNamesTheSourceAndTheTrackCount() {
    #expect(StripperLeaveCopy.title == "Add the new tracks to TheValet?")
    #expect(
        StripperLeaveCopy.message(sourceName: "Macro Short.wav", trackCount: 3)
            == "You split Macro Short.wav into 3 tracks but haven't added them. If you leave now, they'll be lost."
    )
    #expect(StripperLeaveCopy.shouldPrompt(inStripper: true, trackCount: 2))
    #expect(StripperLeaveCopy.shouldPrompt(inStripper: false, trackCount: 2) == false)
    #expect(StripperLeaveCopy.shouldPrompt(inStripper: true, trackCount: 0) == false)
    #expect(ValetColumns.kind < 58)
    #expect(ValetColumns.kind >= 40)
    #expect(ValetColumns.length == 50)
    #expect(AssetKind.original.label == "Original")
    #expect(AssetKind.result.label.count <= AssetKind.original.label.count)
}

@Test @MainActor func valetColumnsSitOnTheKindAndLengthText() {
    func width(_ text: String, size: CGFloat, mono: Bool) -> CGFloat {
        let host = NSHostingView(rootView: Text(text)
            .font(mono ? .system(size: size, design: .monospaced) : .system(size: size, weight: .semibold))
            .lineLimit(1)
            .fixedSize())
        host.frame = NSRect(x: 0, y: 0, width: 400, height: 40)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.width
    }

    let kindLabels = [AssetKind.original.label, AssetKind.result.label, "KIND"]
    let kindNeed = kindLabels.map { width($0, size: 10, mono: false) }.max() ?? 0
    let lengthNeed = max(
        width("LENGTH", size: 10, mono: false),
        width("1:02:45", size: 11, mono: true),
        width("12:34", size: 11, mono: true)
    )
    #expect(kindLabels == ["Original", "Result", "KIND"])
    #expect(ValetColumns.kind >= kindNeed)
    #expect(ValetColumns.kind - kindNeed <= 4)
    #expect(ValetColumns.length >= lengthNeed)
    #expect(ValetColumns.length - lengthNeed <= 4)
    #expect(ValetColumns.columnSpacing == 4)
    #expect(ValetColumns.leadingGap == 4)
    #expect(ValetColumns.leadingSlot == 22)
    #expect(ValetColumns.rowInset == 6)
    #expect(width("10:00:00", size: 11, mono: true) > ValetColumns.length)
}

@Test func leaveChoiceResolvesOnceAndContinuesOrCancels() {
    func run(_ choice: StripperLeaveChoice, adds: inout Int, discards: inout Int) -> Bool {
        var ticket = StripperLeaveTicket()
        guard let plan = ticket.resolve(choice) else { return false }
        let proceeded = StripperLeave.apply(plan) {
            adds += 1
            return true
        } discard: {
            discards += 1
        }
        #expect(ticket.resolve(choice) == nil)
        #expect(ticket.choice == choice)
        return proceeded
    }

    var adds = 0
    var discards = 0
    #expect(run(.addThenLeave, adds: &adds, discards: &discards))
    #expect(adds == 1)
    #expect(discards == 0)

    #expect(run(.leaveWithoutAdding, adds: &adds, discards: &discards))
    #expect(adds == 1)
    #expect(discards == 1)

    #expect(run(.cancel, adds: &adds, discards: &discards) == false)
    #expect(adds == 1)
    #expect(discards == 1)

    var failed = StripperLeaveTicket()
    let plan = failed.resolve(.addThenLeave)
    let stayed = StripperLeave.apply(plan!) {
        false
    } discard: {
        discards += 1
    }
    #expect(stayed == false)
    #expect(discards == 1)
    #expect(failed.resolve(.leaveWithoutAdding) == nil)
}

@Test @MainActor func leaveAlertMapsReturnToAddAndEscapeToCancel() {
    let alert = StripperLeavePrompt.makeAlert(sourceName: "Macro Short.wav", trackCount: 3)
    #expect(alert.messageText == StripperLeaveCopy.title)
    #expect(alert.informativeText.contains("Macro Short.wav"))
    #expect(alert.informativeText.contains("3 tracks"))
    #expect(alert.buttons.map(\.title) == ["Add to TheValet", "Cancel", "Leave Without Adding"])
    #expect(alert.buttons[0].keyEquivalent == "\r")
    #expect(alert.buttons[1].keyEquivalent == "\u{1b}")
    #expect(alert.buttons[2].keyEquivalent == "")
    #expect(StripperLeavePrompt.choice(for: .alertFirstButtonReturn) == .addThenLeave)
    #expect(StripperLeavePrompt.choice(for: .alertSecondButtonReturn) == .cancel)
    #expect(StripperLeavePrompt.choice(for: .alertThirdButtonReturn) == .leaveWithoutAdding)
    #expect(StripperLeavePrompt.choice(for: .cancel) == .cancel)
    #expect(StripperLeavePrompt.choice(for: .abort) == .cancel)
}

@Test @MainActor func unaddedSplitLeaveCanCancelAddOrDiscard() {
    let suite = "podlounge-batch5-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = ProjectSession(recentDefaults: defaults)
    session.activeWorkspace = .stripper
    var added = false
    var discarded = false
    session.setUnaddedStripperSplit(
        sourceName: "Macro Short.wav",
        trackCount: 3,
        add: {
            added = true
            return true
        },
        discard: { discarded = true }
    )

    session.stripperLeaveChoiceForTesting = { .cancel }
    session.leaveWorkspace()
    #expect(session.activeWorkspace == .stripper)
    #expect(added == false)
    #expect(discarded == false)

    session.stripperLeaveChoiceForTesting = { .addThenLeave }
    session.leaveWorkspace()
    #expect(added)
    #expect(discarded == false)
    #expect(session.activeWorkspace == nil)

    session.activeWorkspace = .stripper
    added = false
    session.setUnaddedStripperSplit(
        sourceName: "Macro Short.wav",
        trackCount: 3,
        add: { false },
        discard: { discarded = true }
    )
    session.stripperLeaveChoiceForTesting = { .addThenLeave }
    session.leaveWorkspace()
    #expect(session.activeWorkspace == .stripper)
    #expect(discarded == false)

    session.stripperLeaveChoiceForTesting = { .leaveWithoutAdding }
    session.leaveWorkspace()
    #expect(discarded)
    #expect(session.activeWorkspace == nil)
}

@Test @MainActor func seekKeepsAStoppedPlayheadAndValetPlaybackStartsAtZero() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let wav = try scratch.file("stem.wav", "")
    try Data(previewWAV(frames: 48_000, rate: 48_000)).write(to: wav)
    let player = DepotPreviewPlayer()
    player.seek(to: 0.4)
    #expect(abs(player.playhead - 0.4) < 0.001)
    player.seek(to: -3)
    #expect(player.playhead == 0)

    player.seek(to: 0.35)
    let valet = (try? player.play(assetID: "asset-1", url: wav)) != nil
    if valet {
        #expect(abs(player.playhead - 0.35) < 0.001)
        player.stop()
        #expect(player.playingAssetID == nil)
        #expect(abs(player.playhead - 0.35) < 0.001)
        try player.play(key: DepotPreviewPlayer.key(for: wav), url: wav)
        #expect(player.playhead < 0.55)
        #expect(player.playhead > 0.05)
        player.seek(to: 0.15)
        #expect(player.playhead < 0.3)
        player.pauseKeepingPlayhead()
        #expect(player.playingAssetID == nil)
        #expect(player.playhead > 0.05)
        player.stopAndResetPlayhead()
        #expect(player.playhead == 0)
    } else {
        #expect(player.playingAssetID == nil)
        #expect(abs(player.playhead - 0.35) < 0.001)
    }
}

@Test @MainActor func sixStemLanesFitTheDefaultAndShortLoungeWindows() {
    // Stripper column measured inside ContentView at the Lounge window sizes,
    // depot at 332 pt: 1280×840 → 948×743, and the short window 1280×800 → 948×703.
    let columns: [(name: String, width: CGFloat, height: CGFloat)] = [
        ("default", 948, 743),
        ("short", 948, 703),
    ]
    for column in columns {
        let three = loungeStemPanel(width: column.width, height: column.height, lanes: 3)
        let six = loungeStemPanel(width: column.width, height: column.height, lanes: 6)
        print("\(column.name) \(fmtPt(column.width))x\(fmtPt(column.height)) three=\(fmtPt(three.panel)) lane=\(fmtPt(three.lane)) six=\(fmtPt(six.panel)) lane=\(fmtPt(six.lane)) scroll=\(six.scrolls) overflow=\(fmtPt(six.overflow))")
        #expect(three.laneCount == 3)
        #expect(three.scrolls == false)
        #expect(three.lane + 0.5 >= StripStemLayout.minimumLaneHeight)
        #expect(three.finder)
        #expect(three.tracksReady == false)
        #expect(three.overflow < 1)
        #expect(six.laneCount == 6)
        #expect(six.lane + 0.5 >= StripStemLayout.minimumLaneHeight)
        #expect(six.finder)
        #expect(six.tracksReady == false)
        #expect(six.overflow < 1)
        #expect(six.overlap == false)
    }
    let grown = loungeStemPanel(width: 948, height: 943, lanes: 6)
    let shortSix = loungeStemPanel(width: 948, height: 703, lanes: 6)
    #expect(grown.panel > shortSix.panel + 80)
    #expect(grown.scrolls == false)
    #expect(grown.lane > StripStemLayout.minimumLaneHeight)
}

private func fmtPt(_ value: CGFloat) -> String {
    String(format: "%.1f", value)
}

private struct LoungeStemMeasure {
    var panel: CGFloat
    var lane: CGFloat
    var laneCount: Int
    var scrolls: Bool
    var overflow: CGFloat
    var finder: Bool
    var tracksReady: Bool
    var overlap: Bool
}

@MainActor
private func loungeStemPanel(width: CGFloat, height: CGFloat, lanes: Int) -> LoungeStemMeasure {
    let model = StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor")
    model.inputURL = URL(fileURLWithPath: "/tmp/Macro Short.wav")
    model.inputTitle = "Macro Short.wav"
    model.inputDetail = "File selected in TheValet"
    model.previewToggle = { _ in }
    model.isPreviewing = { _ in false }
    model.previewPlayhead = { 0 }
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
    let runner = EngineRunner()
    runner.result = EngineResult(
        outputDir: URL(fileURLWithPath: "/tmp/strip-out"),
        tracks: (0 ..< lanes).map { URL(fileURLWithPath: "/tmp/track-\($0).wav") }
    )
    runner.elapsedSeconds = 136
    runner.percent = 100
    runner.message = "Saved 2 speaker tracks and a music/SFX track. Took 2m 16s."
    let host = NSHostingView(
        rootView: StripperRootView(model: model, runner: runner).frame(width: width, height: height)
    )
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    // isReleasedWhenClosed defaults to true. Closing while that is set releases the
    // window out from under ARC and crashes a later test when the pool drains.
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()
    let panel = loungeFind("stripper.dropZone.slot", in: host)?.bounds.height ?? -1
    let laneViews = (0 ..< lanes).compactMap { loungeFind("stripper.lane.slot.\($0)", in: host) }
    let lane = laneViews.map(\.bounds.height).min() ?? -1
    let frames = laneViews.map { $0.convert($0.bounds, to: host) }.sorted { $0.maxY > $1.maxY }
    var overlap = false
    if frames.count >= 2 {
        for index in 1 ..< frames.count where frames[index].maxY > frames[index - 1].minY + 0.5 {
            overlap = true
        }
    }
    var overflow: CGFloat = 0
    func walk(_ view: NSView) {
        if view !== host, loungeInScroll(view) == false {
            let frame = view.convert(view.bounds, to: host)
            if frame.maxY > host.bounds.height + 1 { overflow = max(overflow, frame.maxY - host.bounds.height) }
            if frame.minY < -1 { overflow = max(overflow, -frame.minY) }
        }
        for child in view.subviews where (child is NSClipView) == false {
            walk(child)
        }
    }
    walk(host)
    let scrolls = loungeHasScroll(host)
    let finder = loungeFind("stripper.showInFinder.slot", in: host) != nil
    let tracksReady = loungeFind("stripper.tracksReady.slot", in: host) != nil
    return LoungeStemMeasure(
        panel: panel,
        lane: lane,
        laneCount: laneViews.count,
        scrolls: scrolls,
        overflow: overflow,
        finder: finder,
        tracksReady: tracksReady,
        overlap: overlap
    )
}

@MainActor
private func loungeFind(_ identifier: String, in view: NSView) -> NSView? {
    if view.identifier?.rawValue == identifier { return view }
    for child in view.subviews {
        if let found = loungeFind(identifier, in: child) { return found }
    }
    return nil
}

@MainActor
private func loungeHasScroll(_ view: NSView) -> Bool {
    if view is NSScrollView { return true }
    return view.subviews.contains { loungeHasScroll($0) }
}

@MainActor
private func loungeInScroll(_ view: NSView) -> Bool {
    var current = view.superview
    while let node = current {
        if node is NSClipView { return true }
        current = node.superview
    }
    return false
}

private func previewWAV(frames: Int, rate: Int) -> Data {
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
    bytes.replaceSubrange(4 ..< 8, with: uint32LE(UInt32(36 + dataBytes)))
    bytes.replaceSubrange(16 ..< 20, with: uint32LE(16))
    bytes.replaceSubrange(20 ..< 22, with: uint16LE(1))
    bytes.replaceSubrange(22 ..< 24, with: uint16LE(UInt16(channels)))
    bytes.replaceSubrange(24 ..< 28, with: uint32LE(UInt32(rate)))
    bytes.replaceSubrange(28 ..< 32, with: uint32LE(UInt32(rate * block)))
    bytes.replaceSubrange(32 ..< 34, with: uint16LE(UInt16(block)))
    bytes.replaceSubrange(34 ..< 36, with: uint16LE(UInt16(bits)))
    bytes.replaceSubrange(40 ..< 44, with: uint32LE(UInt32(dataBytes)))
    return bytes
}

private func uint16LE(_ value: UInt16) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 2)
}

private func uint32LE(_ value: UInt32) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 4)
}
