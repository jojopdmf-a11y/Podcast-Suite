import Foundation
import Testing
@testable import PodProducerKit

private func presetScratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("channel-presets-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func paintVoice(_ channel: inout ChannelStripState) {
    channel.inputGainDb = 4.5
    channel.dspBypass = true
    channel.eq.gains = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
    channel.eq.bypass = true
    channel.eq.hpfHz = 80
    channel.para.freqHz = 2_400
    channel.para.gainDb = -3
    channel.para.width = .wide
    channel.para.bypass = true
    channel.para.placement = .pre
    channel.deess.freqHz = 7_200
    channel.deess.width = .notch
    channel.deess.thresholdDb = -18
    channel.deess.bypass = false
    channel.voice.deVerb = 0.4
    channel.voice.deVerbBypass = true
    channel.voice.wetter = 0.3
    channel.voice.wetterBypass = true
    channel.voice.wetterRoom = .stage
    channel.voice.levelerDriveDb = 6
    channel.voice.levelerLimiterDb = -8
    channel.voice.levelerGate = false
    channel.voice.levelerBypass = true
    channel.dspOrder = [.leveler, .eq, .deess, .wetter, .deVerb]
}

private func paintExcluded(_ channel: inout ChannelStripState) {
    channel.inputChannel = 3
    channel.recordEnabled = true
    channel.faderDb = -4
    channel.pan = 0.25
    channel.mute = true
    channel.solo = true
    channel.muteSpans = [MuteSpan(startFrame: 10, endFrame: 20)]
    channel.includeInAutoMix = false
    channel.deessListen = true
    channel.noiseReductionEnabled = true
    channel.noiseReductionPosition = 0.9
}

private func expectDSPCopied(_ channel: ChannelStripState, from source: ChannelStripState, stereo: Bool) {
    #expect(channel.inputGainDb == source.inputGainDb)
    #expect(channel.dspBypass == source.dspBypass)
    #expect(channel.eq == source.eq)
    #expect(channel.para == source.para)
    if stereo {
        #expect(channel.dspOrder == ChannelDSPPreset.stereoSafeOrder(source.dspOrder))
    } else {
        #expect(channel.deess == source.deess)
        #expect(channel.voice == source.voice)
        #expect(channel.dspOrder == source.dspOrder)
    }
}

private func expectExcludedUntouched(_ after: ChannelStripState, before: ChannelStripState) {
    #expect(after.name == before.name)
    #expect(after.inputChannel == before.inputChannel)
    #expect(after.recordEnabled == before.recordEnabled)
    #expect(after.faderDb == before.faderDb)
    #expect(after.pan == before.pan)
    #expect(after.mute == before.mute)
    #expect(after.solo == before.solo)
    #expect(after.muteSpans == before.muteSpans)
    #expect(after.linkedPeerID == before.linkedPeerID)
    #expect(after.includeInAutoMix == before.includeInAutoMix)
    #expect(after.deessListen == before.deessListen)
    #expect(after.noiseReductionEnabled == before.noiseReductionEnabled)
    #expect(after.noiseReductionPosition == before.noiseReductionPosition)
}

@Test func presetStoreSavesListsAndDeletesInATempDirectory() throws {
    let folder = try presetScratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ChannelDSPPresetStore(directory: folder)
    #expect(store.list().isEmpty)

    var terry = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Terry")
    paintVoice(&terry)
    try store.save(ChannelDSPPreset.capture(from: terry, name: "J.j. SM7B"))
    var guest = terry
    guest.eq.gains[0] = -2
    try store.save(ChannelDSPPreset.capture(from: guest, name: "Guest Room"))

    let listed = store.list()
    #expect(listed.map(\.name) == ["Guest Room", "J.j. SM7B"])
    let loaded = try #require(listed.first { $0.name == "J.j. SM7B" })
    #expect(loaded.inputGainDb == 4.5)
    #expect(loaded.eq.hpfHz == 80)
    #expect(loaded.deess.thresholdDb == -18)
    #expect(loaded.voice.wetterRoom == .stage)
    #expect(loaded.dspOrder == terry.dspOrder)

    try store.delete(named: "Guest Room")
    #expect(store.list().map(\.name) == ["J.j. SM7B"])
    #expect(FileManager.default.fileExists(atPath: folder.path))
}

@Test @MainActor func copyPasteMovesDSPAndLeavesExcludedFieldsAlone() throws {
    let folder = try presetScratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = MixerSession(presetDirectory: folder)
    session.newRecordSession()
    session.addBlankStrip()
    session.addBlankStrip()
    #expect(session.voices.count == 2)

    session.voices[0].name = "Terry"
    paintVoice(&session.voices[0])
    session.voices[1].name = "Guest"
    paintExcluded(&session.voices[1])
    let guestBefore = session.voices[1]
    session.selectedChannelID = session.voices[0].id
    session.copySelectedChannelDSP()
    #expect(session.status == "Copied DSP from Terry")
    #expect(session.copiedChannelDSP != nil)

    session.selectedChannelID = session.voices[1].id
    session.pasteCopiedChannelDSP()
    #expect(session.status == "Pasted DSP to Guest")
    expectDSPCopied(session.voices[1], from: session.voices[0], stereo: false)
    expectExcludedUntouched(session.voices[1], before: guestBefore)
    #expect(session.voices[1].deessListen == true)
}

@Test @MainActor func pasteOntoLinkedMonoPropagatesDSPToThePeer() throws {
    let folder = try presetScratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = MixerSession(presetDirectory: folder)
    session.newRecordSession()
    session.addBlankStrip()
    session.addBlankStrip()
    session.addBlankStrip()
    session.voices[0].name = "Terry"
    paintVoice(&session.voices[0])
    session.voices[1].name = "Left"
    session.voices[2].name = "Right"
    paintExcluded(&session.voices[1])
    session.voices[2].faderDb = 1.5
    session.voices[2].noiseReductionEnabled = true
    session.toggleMonoLink(between: session.voices[1].id, and: session.voices[2].id)
    #expect(session.voices[1].linkedPeerID == session.voices[2].id)

    session.selectedChannelID = session.voices[0].id
    session.copySelectedChannelDSP()
    session.selectedChannelID = session.voices[1].id
    let leftBefore = session.voices[1]
    let rightBefore = session.voices[2]
    session.pasteCopiedChannelDSP()

    expectDSPCopied(session.voices[1], from: session.voices[0], stereo: false)
    expectExcludedUntouched(session.voices[1], before: leftBefore)
    #expect(session.voices[2].eq == session.voices[1].eq)
    #expect(session.voices[2].inputGainDb == session.voices[1].inputGainDb)
    #expect(session.voices[2].deess == session.voices[1].deess)
    #expect(session.voices[2].voice == session.voices[1].voice)
    #expect(session.voices[2].name == rightBefore.name)
    #expect(session.voices[2].noiseReductionEnabled == rightBefore.noiseReductionEnabled)
    #expect(session.voices[2].recordEnabled == rightBefore.recordEnabled)
    #expect(session.voices[2].linkedPeerID == session.voices[1].id)
}

@Test @MainActor func pasteOntoStereoAppliesOnlyStereoSafeDSP() throws {
    let folder = try presetScratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = MixerSession(presetDirectory: folder)
    session.newRecordSession()
    session.addBlankStrip()
    session.voices[0].name = "Terry"
    paintVoice(&session.voices[0])
    var bed = ChannelStripState.stereo(slot: 0, name: "Bed")
    bed.faderDb = -2
    bed.pan = -0.5
    bed.mute = true
    bed.deessListen = true
    bed.noiseReductionEnabled = true
    bed.noiseReductionPosition = 0.2
    let bedDeess = bed.deess
    let bedVoice = bed.voice
    session.stereos = [bed]
    session.selectedChannelID = session.voices[0].id
    session.copySelectedChannelDSP()
    session.selectedChannelID = bed.id
    session.pasteCopiedChannelDSP()

    #expect(session.stereos[0].isStereo)
    #expect(session.stereos[0].inputGainDb == 4.5)
    #expect(session.stereos[0].dspBypass == true)
    #expect(session.stereos[0].eq.gains[0] == 1)
    #expect(session.stereos[0].para.freqHz == 2_400)
    #expect(session.stereos[0].dspOrder == [.eq])
    #expect(session.stereos[0].deess == bedDeess)
    #expect(session.stereos[0].voice == bedVoice)
    #expect(session.stereos[0].name == "Bed")
    #expect(session.stereos[0].faderDb == -2)
    #expect(session.stereos[0].pan == -0.5)
    #expect(session.stereos[0].mute == true)
    #expect(session.stereos[0].deessListen == true)
    #expect(session.stereos[0].noiseReductionEnabled == true)
    #expect(session.stereos[0].noiseReductionPosition == 0.2)
}

@Test @MainActor func saveLoadAndDeletePresetRoundTripThroughTheSession() throws {
    let folder = try presetScratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = MixerSession(presetDirectory: folder)
    session.newRecordSession()
    session.addBlankStrip()
    session.addBlankStrip()
    session.voices[0].name = "Terry"
    paintVoice(&session.voices[0])
    session.selectedChannelID = session.voices[0].id
    session.saveSelectedChannelDSPPreset(named: "J.j. SM7B")
    #expect(session.status == "Saved preset “J.j. SM7B”")
    #expect(session.savedChannelDSPPresets.map(\.name) == ["J.j. SM7B"])

    session.voices[1].name = "Guest"
    paintExcluded(&session.voices[1])
    let guestBefore = session.voices[1]
    session.selectedChannelID = session.voices[1].id
    session.applySavedChannelDSPPreset(named: "J.j. SM7B")
    #expect(session.status == "Loaded preset “J.j. SM7B” onto Guest")
    expectDSPCopied(session.voices[1], from: session.voices[0], stereo: false)
    expectExcludedUntouched(session.voices[1], before: guestBefore)

    session.deleteChannelDSPPreset(named: "J.j. SM7B")
    #expect(session.status == "Deleted preset “J.j. SM7B”")
    #expect(session.savedChannelDSPPresets.isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}
