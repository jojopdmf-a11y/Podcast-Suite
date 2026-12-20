import Foundation
import Testing
@testable import PodProducerKit

@Test func recordEnableLeavesTheInputAssigned() {
    var channel = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Terry")
    channel.inputChannel = 3
    #expect(channel.recordEnabled)
    #expect(channel.recordsNextTake)

    channel.recordEnabled = ChannelStripState.recordEnabledAfterClick(current: true, isRecording: false)
    #expect(channel.recordEnabled == false)
    #expect(channel.inputChannel == 3)
    #expect(channel.recordsNextTake == false)

    channel.recordEnabled = ChannelStripState.recordEnabledAfterClick(current: false, isRecording: false)
    #expect(channel.recordEnabled)
    #expect(channel.inputChannel == 3)
    #expect(channel.recordsNextTake)

    channel.inputChannel = nil
    #expect(channel.recordsNextTake == false)

    #expect(ChannelStripState.recordEnabledAfterClick(current: true, isRecording: true))
    #expect(ChannelStripState.recordEnabledAfterClick(current: false, isRecording: true) == false)
}

@Test func onlyRecordEnabledInputsAreArmed() {
    var terry = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Terry")
    terry.inputChannel = 0
    terry.recordEnabled = true
    var rick = ChannelStripState.voice(slot: 1, speakerNumber: 2, name: "Rick")
    rick.inputChannel = 1
    rick.recordEnabled = false
    var idle = ChannelStripState.voice(slot: 2, speakerNumber: 3, name: "Idle")
    idle.inputChannel = nil
    idle.recordEnabled = true

    let engine = MixerEngine()
    engine.updateParams(
        voices: [terry, rick, idle],
        stereos: [],
        masterDb: 0,
        autoMixMode: .off,
        autoDuckMaxAttenuationDb: 9,
        masterComp: MasterCompressorState()
    )
    #expect(engine.indicesThatWillRecordForTest() == [0])
    #expect(rick.inputChannel == 1)
}

@Test @MainActor func recordEnableIsSavedAndOlderMixesStayOn() throws {
    let session = MixerSession()
    session.newRecordSession()
    session.addBlankStrip()
    session.addBlankStrip()
    session.voices[0].inputChannel = 4
    session.voices[0].recordEnabled = false
    session.voices[1].inputChannel = 5
    session.voices[1].recordEnabled = true

    let made = MixerMixFile.make(from: session)
    #expect(made.voices[0].recordEnabled == false)
    #expect(made.voices[0].inputChannel == 4)
    #expect(made.voices[1].recordEnabled == true)

    let other = MixerSession()
    other.newRecordSession()
    other.addBlankStrip()
    other.addBlankStrip()
    other.voices[0].recordEnabled = true
    other.voices[0].inputChannel = nil
    MixerMixFile.apply(made, to: other)
    #expect(other.voices[0].recordEnabled == false)
    #expect(other.voices[0].inputChannel == 4)
    #expect(other.voices[1].recordEnabled == true)
    #expect(other.voices[1].inputChannel == 5)

    let data = try JSONEncoder().encode(made)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var voices = try #require(object["voices"] as? [[String: Any]])
    voices[0].removeValue(forKey: "recordEnabled")
    object["voices"] = voices
    let stripped = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(MixerMixFile.Document.self, from: stripped)
    var channel = ChannelStripState.voice(slot: 0, speakerNumber: 1)
    channel.recordEnabled = false
    channel.inputChannel = 2
    MixerMixFile.apply(try #require(decoded.voices.first), to: &channel)
    #expect(channel.recordEnabled)
    #expect(channel.inputChannel == 4)
}

@Test @MainActor func recordDoesNotStartWhenEveryChannelIsOff() {
    let session = MixerSession()
    session.newRecordSession()
    session.addBlankStrip()
    session.addBlankStrip()
    session.voices[0].inputChannel = 0
    session.voices[1].inputChannel = 1
    let assigned = session.voices.map(\.inputChannel)
    session.voices[0].recordEnabled = false
    session.voices[1].recordEnabled = false
    session.toggleRecord()
    #expect(session.isRecording == false)
    #expect(session.status == ChannelStripState.recordEnableOffStatus)
    #expect(session.voices.map(\.inputChannel) == assigned)
}
