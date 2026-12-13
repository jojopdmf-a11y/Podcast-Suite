import Foundation
import PodStripperKit
import Testing
@testable import PodLounge
@testable import PodLoungeCore

@Test func audioDropKeepsAudioExtensionsAndSkipsTheRest() {
    let wav = URL(fileURLWithPath: "/batch3-not-created/Guest.WAV")
    let text = URL(fileURLWithPath: "/batch3-not-created/notes.txt")
    #expect(DepotAudioFiles.isAudio(wav))
    #expect(DepotAudioFiles.isAudio(text) == false)
    #expect(DepotAudioFiles.audioURLs(in: [text, wav, text]).map(\.pathExtension) == ["WAV"])
}

@Test func addSelectedUsesTheFirstEmptyLane() {
    #expect(CutAddSelected.isEnabled(relativePath: nil) == false)
    #expect(CutAddSelected.isEnabled(relativePath: "depot/originals/notes.txt") == false)
    #expect(CutAddSelected.isEnabled(relativePath: "depot/originals/Guest.wav"))
    #expect(CutAddSelected.isEnabled(relativePath: "depot/originals/Guest.MP3"))

    let empty = CutAddSelected.placement(clips: [])
    #expect(empty.track == .episodeMix)
    #expect(empty.time == 0)

    let next = CutAddSelected.placement(clips: [(track: .episodeMix, end: 12)])
    #expect(next.track == .introsOutrosAds)
    #expect(next.time == 0)

    let full = CutAddSelected.placement(clips: [
        (track: .episodeMix, end: 8),
        (track: .introsOutrosAds, end: 3),
        (track: .musicBeds, end: 20),
    ])
    #expect(full.track == .episodeMix)
    #expect(full.time == 8)
}

@Test func onePreviewKeyReplacesTheOtherAndStopClearsIt() {
    var preview = LoungePreviewState()
    preview.start("asset-a")
    #expect(preview.isPlaying("asset-a"))
    preview.start("url:/tmp/stem.wav")
    #expect(preview.isPlaying("asset-a") == false)
    #expect(preview.isPlaying("url:/tmp/stem.wav"))
    preview.stop()
    #expect(preview.key == nil)
    preview.start("url:/tmp/stem.wav")
    preview.stopForRoomChange()
    #expect(preview.key == nil)
}

@Test @MainActor func importAudioAndAFinderDropShareOneCopyPath() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let suite = "podlounge-batch3-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let session = ProjectSession(recentDefaults: defaults)
    let package = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Show.podlounge"),
        name: "Show"
    )
    session.package = package

    let folderA = scratch.root.appendingPathComponent("a", isDirectory: true)
    let folderB = scratch.root.appendingPathComponent("b", isDirectory: true)
    let guestA = try scratch.file("Guest.wav", "guest-a", in: folderA)
    let guestB = try scratch.file("Guest.wav", "guest-b", in: folderB)
    let notes = try scratch.file("notes.txt", "hello")

    let imported = session.importAudio(urls: [guestA, notes, guestB])
    #expect(imported.count == 2)
    #expect(session.assets.count == 2)
    #expect(session.assets.contains { $0.relativePath.hasSuffix("notes.txt") } == false)
    #expect(session.assets[0].relativePath.hasSuffix("/Guest.wav"))
    #expect(session.assets[1].relativePath.hasSuffix("/Guest 2.wav"))
    #expect(session.selectedAssetID == imported.last?.id)
    let storedA = try package.resolvedURL(for: session.assets[0])
    #expect(try Data(contentsOf: storedA) == Data("guest-a".utf8))
    #expect(try Data(contentsOf: guestA) == Data("guest-a".utf8))

    let rejected = session.importAudio(urls: [notes])
    #expect(rejected.isEmpty)
    #expect(session.assets.count == 2)
    #expect(session.alertMessage?.contains("not audio") == true)

    let again = session.importFinderAudio([storedA, notes])
    #expect(again.count == 1)
    #expect(again[0].id == session.assets[0].id)
    #expect(session.assets.count == 2)
    #expect(session.selectedAssetID == session.assets[0].id)
}

@Test @MainActor func leavingTheRoomOrStartingASplitStopsPreview() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let suite = "podlounge-batch3-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = ProjectSession(recentDefaults: defaults)
    let wav = try scratch.file("stem.wav", "")
    try Data(silentWAV(frames: 4_800, rate: 48_000)).write(to: wav)

    let played = (try? session.depotPlayer.play(key: "a", url: wav)) != nil
    if played {
        try session.depotPlayer.play(key: "b", url: wav)
        #expect(session.depotPlayer.playingAssetID == "b")
    } else {
        #expect(session.depotPlayer.playingAssetID == nil)
    }

    session.noteStripperRunning(true)
    #expect(session.stripperRunning)
    #expect(session.depotPlayer.playingAssetID == nil)
    session.noteStripperRunning(false)

    if played {
        try session.depotPlayer.play(key: "stem", url: wav)
        #expect(session.depotPlayer.playingAssetID == "stem")
    }
    session.leaveWorkspace()
    #expect(session.activeWorkspace == nil)
    #expect(session.depotPlayer.playingAssetID == nil)

    if played {
        try session.depotPlayer.play(key: "stem", url: wav)
    }
    let model = StripperLoungeModel(chrome: .lounge, suiteName: "PodParlor")
    model.namingVisible = true
    session.discardStripperNaming(model)
    #expect(model.namingVisible == false)
    #expect(session.depotPlayer.playingAssetID == nil)
    #expect(DepotPreviewPlayer.isAssetKey("asset-1"))
    #expect(DepotPreviewPlayer.isAssetKey(DepotPreviewPlayer.key(for: wav)) == false)
}

private func silentWAV(frames: Int, rate: Int) -> Data {
    let channels = 1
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

private func uint16(_ value: UInt16) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 2)
}

private func uint32(_ value: UInt32) -> Data {
    var little = value.littleEndian
    return Data(bytes: &little, count: 4)
}
