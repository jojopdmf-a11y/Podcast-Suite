import Foundation
import Testing
@testable import PodProducerKit

@Test func takeFileNamesUseTheChannelUnlessItIsStillTheDefault() {
    #expect(WorkingTakeSave.baseName(channelName: "Terry", speakerNumber: 1) == "Terry")
    #expect(WorkingTakeSave.baseName(channelName: "HSE L", speakerNumber: 7) == "HSE L")
    #expect(WorkingTakeSave.baseName(channelName: "HSE R", speakerNumber: 8) == "HSE R")
    #expect(WorkingTakeSave.baseName(channelName: "  ", speakerNumber: 3) == "Speaker_3")
    #expect(WorkingTakeSave.baseName(channelName: "SPK 4", speakerNumber: 4) == "Speaker_4")
    #expect(WorkingTakeSave.baseName(channelName: "spk 2", speakerNumber: 2) == "Speaker_2")
    #expect(WorkingTakeSave.baseName(channelName: "Speaker_5", speakerNumber: 5) == "Speaker_5")
    #expect(WorkingTakeSave.baseName(channelName: "Speaker 6", speakerNumber: 6) == "Speaker_6")
    #expect(WorkingTakeSave.baseName(channelName: "SPK 2", speakerNumber: 1) == "SPK 2")
    #expect(WorkingTakeSave.baseName(channelName: "Terry/Live", speakerNumber: 1) == "Terry_Live")

    var used = Set<String>()
    #expect(WorkingTakeSave.allocate("Terry", used: &used) == "Terry")
    #expect(WorkingTakeSave.allocate("Terry", used: &used) == "Terry 2")
    #expect(WorkingTakeSave.allocate("terry", used: &used) == "terry 3")
}

@Test func firstSaveWritesWholeStripsAndLaterSavesWriteOnlyTheTake() {
    let first = WorkingTakeSave.files(
        requests: [
            .init(index: 0, speakerNumber: 1, channelName: "Terry", buffer: [0.2, 0.2], recorded: [0.2, 0.2]),
            .init(index: 1, speakerNumber: 2, channelName: "SPK 2", buffer: [0.1], recorded: [0.1]),
            .init(index: 2, speakerNumber: 3, channelName: "Rick", buffer: [], recorded: nil),
        ],
        laterTake: false,
        occupied: []
    )
    #expect(first.map(\.baseName) == ["Terry", "Speaker_2"])
    #expect(first.map(\.samples) == [[0.2, 0.2], [0.1]])

    let second = WorkingTakeSave.files(
        requests: [
            .init(index: 0, speakerNumber: 1, channelName: "Terry", buffer: [0.2, 0.2, 0.4], recorded: [0.4]),
            .init(index: 1, speakerNumber: 2, channelName: "Rick", buffer: [0.1, 0.1], recorded: nil),
        ],
        laterTake: true,
        occupied: ["terry"]
    )
    #expect(second.count == 1)
    #expect(second[0].index == 0)
    #expect(second[0].baseName == "Terry 2")
    #expect(second[0].samples == [0.4])
}

@Test func spliceKeepsAudioOutsideTheTake() {
    let old = Array(repeating: Float(0.2), count: 100)
    let appended = WorkingTakeSave.splice(old: old, punch: 100, take: Array(repeating: 0.5, count: 20))
    #expect(Array(appended.prefix(100)) == old)
    #expect(Array(appended.suffix(20)) == Array(repeating: Float(0.5), count: 20))

    let take = Array(repeating: Float(0.7), count: 25)
    let punched = WorkingTakeSave.splice(old: old, punch: 10, take: take)
    #expect(punched.count == 100)
    #expect(Array(punched.prefix(10)) == Array(old.prefix(10)))
    #expect(Array(punched[10..<35]) == take)
    #expect(Array(punched.suffix(65)) == Array(old.suffix(65)))
}

@Test func laterTakeFileIsOnlyTheNewAudioAndTheTrackKeepsTheEarlierAudio() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("working-takes-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let earlier = Array(repeating: Float(0.25), count: 80)
    let added = Array(repeating: Float(0.5), count: 20)
    let track = WorkingTakeSave.splice(old: earlier, punch: 80, take: added)
    let recording = scratch.appendingPathComponent("Speaker_1.recording.wav")
    try WAVIO.write(
        url: recording,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: added)
    )
    let recordingBytes = try Data(contentsOf: recording)

    let firstFile = scratch.appendingPathComponent("Terry.wav")
    try Data("earlier-take".utf8).write(to: firstFile)
    let firstBytes = try Data(contentsOf: firstFile)

    let idle = scratch.appendingPathComponent("Rick.wav")
    try Data("rick-stays".utf8).write(to: idle)

    let engine = MixerEngine()
    engine.stageWorkingTakesForTest(
        buffers: [track, Array(repeating: 0.1, count: 80)],
        speakerNumbers: [1, 2],
        sampleRate: 48_000,
        recordedFiles: [0: recording],
        priorSaves: 1
    )
    let written = try engine.writeWorkingTakes(to: scratch, channelNames: ["Terry", "Rick"])
    #expect(written.count == 1)
    let saved = try #require(written[0])
    #expect(saved.lastPathComponent == "Terry 2.wav")
    #expect(try Data(contentsOf: saved) == recordingBytes)
    #expect(try WAVIO.load(url: saved).samples.count == added.count)
    #expect(engine.voiceSamplesForTest(0) == track)
    #expect(Array(engine.voiceSamplesForTest(0).prefix(80)) == earlier)
    #expect(try Data(contentsOf: firstFile) == firstBytes)
    #expect(try Data(contentsOf: idle) == Data("rick-stays".utf8))
    #expect(FileManager.default.fileExists(atPath: scratch.appendingPathComponent("Rick 2.wav").path) == false)
}

@Test func aTakeThatStartsEarlierSavesOnlyItsSpan() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("punch-take-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let old = Array(repeating: Float(0.2), count: 100)
    let take = Array(repeating: Float(0.8), count: 25)
    let track = WorkingTakeSave.splice(old: old, punch: 10, take: take)
    let recording = scratch.appendingPathComponent("Speaker_1.recording.wav")
    try WAVIO.write(
        url: recording,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: take)
    )
    let kept = scratch.appendingPathComponent("Terry.wav")
    let keptBytes = Data("first-terry".utf8)
    try keptBytes.write(to: kept)

    let engine = MixerEngine()
    engine.stageWorkingTakesForTest(
        buffers: [track],
        speakerNumbers: [1],
        sampleRate: 48_000,
        recordedFiles: [0: recording],
        priorSaves: 1
    )
    let written = try engine.writeWorkingTakes(to: scratch, channelNames: ["Terry"])
    let saved = try #require(written[0])
    #expect(saved.lastPathComponent == "Terry 2.wav")
    #expect(try WAVIO.load(url: saved).frameCount == take.count)
    #expect(try Data(contentsOf: saved) == Data(contentsOf: recording))
    #expect(engine.voiceSamplesForTest(0) == track)
    #expect(Array(engine.voiceSamplesForTest(0).prefix(10)) == Array(old.prefix(10)))
    #expect(Array(engine.voiceSamplesForTest(0).suffix(65)) == Array(old.suffix(65)))
    #expect(try Data(contentsOf: kept) == keptBytes)
}

@Test func theFirstSaveUsesChannelNamesForTheWholeBuffer() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("first-take-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let terry = Array(repeating: Float(0.3), count: 16)
    let host = Array(repeating: Float(0.15), count: 8)
    let engine = MixerEngine()
    engine.stageWorkingTakesForTest(
        buffers: [terry, host],
        speakerNumbers: [1, 2],
        sampleRate: 48_000,
        recordedFiles: [:],
        priorSaves: 0
    )
    let written = try engine.writeWorkingTakes(to: scratch, channelNames: ["Terry", "SPK 2"])
    #expect(written[0]?.lastPathComponent == "Terry.wav")
    #expect(written[1]?.lastPathComponent == "Speaker_2.wav")
    #expect(try WAVIO.load(url: try #require(written[0])).frameCount == terry.count)
    #expect(try WAVIO.load(url: try #require(written[1])).frameCount == host.count)
    #expect(engine.voiceSamplesForTest(0) == terry)
    #expect(engine.voiceSamplesForTest(1) == host)
}
