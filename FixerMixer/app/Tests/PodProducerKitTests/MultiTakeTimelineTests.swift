import Foundation
import Testing
@testable import PodProducerKit

private let near: Float = 0.002

private func expectClose(_ actual: [Float], _ expected: [Float]) {
    #expect(actual.count == expected.count)
    guard actual.count == expected.count else { return }
    for index in actual.indices {
        #expect(abs(actual[index] - expected[index]) < near)
    }
}

private func writeMono(_ url: URL, _ samples: [Float]) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: samples)
    )
}

private func scratchFolder(_ name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func speaker(
    assetID: String?,
    name: String,
    number: Int,
    takes: [(assetID: String, startFrame: Int)]?
) -> ProducerDepotTrack {
    ProducerDepotTrack(
        assetID: assetID,
        role: "speaker",
        speakerNumber: number,
        name: name,
        takes: takes?.map { ProducerTakePlacement(assetID: $0.assetID, startFrame: $0.startFrame) }
    )
}

private func document(_ tracks: [ProducerDepotTrack]) -> ProducerSessionDocument {
    ProducerSessionDocument(tracks: tracks, mixJSON: "")
}

@MainActor
private func open(_ document: ProducerSessionDocument, files: [String: URL]) -> ProducerLoungeModel {
    let model = ProducerLoungeModel()
    model.restore(document: document) { files[$0] }
    return model
}

@Test func reconstructSplicesTakesInOrder() {
    let take1 = Array(repeating: Float(0.25), count: 80)
    let atEnd = Array(repeating: Float(0.5), count: 20)
    let appended = WorkingTakeSave.reconstruct(takes: [
        (0, take1),
        (80, atEnd),
    ])
    #expect(Array(appended.prefix(80)) == take1)
    #expect(Array(appended.suffix(20)) == atEnd)
    #expect(appended.count == 100)

    let gapped = WorkingTakeSave.reconstruct(takes: [
        (0, take1),
        (100, atEnd),
    ])
    #expect(Array(gapped.prefix(80)) == take1)
    #expect(Array(gapped[80..<100]) == Array(repeating: Float(0), count: 20))
    #expect(Array(gapped.suffix(20)) == atEnd)

    let punch = Array(repeating: Float(0.5), count: 25)
    let punched = WorkingTakeSave.reconstruct(takes: [
        (0, Array(repeating: Float(0.25), count: 100)),
        (10, punch),
    ])
    #expect(punched.count == 100)
    #expect(Array(punched.prefix(10)) == Array(repeating: Float(0.25), count: 10))
    #expect(Array(punched[10..<35]) == punch)
    #expect(Array(punched.suffix(65)) == Array(repeating: Float(0.25), count: 65))

    let third = Array(repeating: Float(0.5), count: 10)
    let three = WorkingTakeSave.reconstruct(takes: [
        (0, take1),
        (80, atEnd),
        (100, third),
    ])
    #expect(three.count == 110)
    #expect(Array(three.prefix(80)) == take1)
    #expect(Array(three[80..<100]) == atEnd)
    #expect(Array(three.suffix(10)) == third)
}

@Test @MainActor func olderSingleFileProjectOpensAtFrameZeroWithoutATakeList() throws {
    let folder = try scratchFolder("legacy-take")
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("Terry.wav")
    let samples = Array(repeating: Float(0.25), count: 80)
    try writeMono(file, samples)

    let json = """
    {"formatVersion":1,"mixJSON":"","tracks":[{"assetID":"terry","name":"Terry","role":"speaker","speakerNumber":1}]}
    """
    let decoded = try #require(ProducerSessionDocument.decode(Data(json.utf8)))
    #expect(decoded.tracks[0].takes == nil)

    let model = open(decoded, files: ["terry": file])
    #expect(model.session.voices.count == 1)
    #expect(model.session.voices[0].timelineTakes == nil)
    expectClose(model.session.engine.voiceSamplesForTest(0), samples)

    let again = model.captureDocument()
    #expect(again.tracks[0].takes == nil)
    #expect(again.tracks[0].assetID == "terry")
    let saved = String(decoding: try again.encoded(), as: UTF8.self)
    #expect(saved.contains("\"takes\"") == false)

    let reopened = open(again, files: ["terry": file])
    expectClose(reopened.session.engine.voiceSamplesForTest(0), samples)
    #expect(reopened.session.voices[0].timelineTakes == nil)
}

@Test @MainActor func recordingOntoAnOlderSingleFileAppendsTheNewTake() throws {
    let folder = try scratchFolder("legacy-plus-take")
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = Array(repeating: Float(0.25), count: 80)
    let added = Array(repeating: Float(0.5), count: 20)
    let terry = folder.appendingPathComponent("Terry.wav")
    try writeMono(terry, original)
    let originalBytes = try Data(contentsOf: terry)
    let recording = folder.appendingPathComponent("Speaker_1.recording.wav")
    try writeMono(recording, added)

    let model = ProducerLoungeModel()
    model.importDepotFiles([
        ProducerDepotFile(url: terry, assetID: "terry", displayName: "Terry"),
    ], append: false)
    #expect(model.captureDocument().tracks[0].takes == nil)
    model.session.sourceFolder = folder
    model.session.engine.stageWorkingTakesForTest(
        buffers: [WorkingTakeSave.splice(old: original, punch: 80, take: added)],
        speakerNumbers: [1],
        sampleRate: 48_000,
        recordedFiles: [0: recording],
        priorSaves: 0,
        startFrames: [0: 80]
    )
    try model.session.saveWorkingTakesForTest()
    let saved = try #require(model.session.voices[0].timelineTakes?.last?.fileURL)
    #expect(saved.lastPathComponent == "Terry 2.wav")
    #expect(try WAVIO.load(url: saved).frameCount == added.count)
    #expect(try Data(contentsOf: terry) == originalBytes)
    model.retargetTake(from: saved, to: saved, assetID: "terry-2")

    let placed = try #require(model.captureDocument().tracks[0].takes)
    #expect(placed.map(\.assetID) == ["terry", "terry-2"])
    #expect(placed.map(\.startFrame) == [0, 80])

    let reopened = open(model.captureDocument(), files: ["terry": terry, "terry-2": saved])
    expectClose(
        reopened.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, original), (80, added)])
    )
}

@Test @MainActor func takeAtTheEndSurvivesReopen() throws {
    let folder = try scratchFolder("takes-end")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = Array(repeating: Float(0.25), count: 80)
    let second = Array(repeating: Float(0.5), count: 20)
    let terry = folder.appendingPathComponent("Terry.wav")
    let terry2 = folder.appendingPathComponent("Terry 2.wav")
    try writeMono(terry, first)
    try writeMono(terry2, second)
    let doc = document([
        speaker(assetID: "t1", name: "Terry", number: 1, takes: [("t1", 0), ("t2", 80)]),
    ])
    let model = open(doc, files: ["t1": terry, "t2": terry2])
    expectClose(
        model.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, first), (80, second)])
    )
    let saved = try #require(model.captureDocument().tracks[0].takes)
    #expect(saved.map(\.assetID) == ["t1", "t2"])
    #expect(saved.map(\.startFrame) == [0, 80])
}

@Test @MainActor func takeWithAGapLeavesSilenceAndSurvivesReopen() throws {
    let folder = try scratchFolder("takes-gap")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = Array(repeating: Float(0.25), count: 80)
    let second = Array(repeating: Float(0.5), count: 20)
    let terry = folder.appendingPathComponent("Terry.wav")
    let terry2 = folder.appendingPathComponent("Terry 2.wav")
    try writeMono(terry, first)
    try writeMono(terry2, second)
    let doc = document([
        speaker(assetID: "t1", name: "Terry", number: 1, takes: [("t1", 0), ("t2", 100)]),
    ])
    let model = open(doc, files: ["t1": terry, "t2": terry2])
    let expected = WorkingTakeSave.reconstruct(takes: [(0, first), (100, second)])
    expectClose(model.session.engine.voiceSamplesForTest(0), expected)
    #expect(Array(expected[80..<100]) == Array(repeating: Float(0), count: 20))
    let saved = try #require(model.captureDocument().tracks[0].takes)
    #expect(saved.map(\.startFrame) == [0, 100])
}

@Test @MainActor func punchInTheMiddleOverwritesAndSurvivesReopen() throws {
    let folder = try scratchFolder("takes-punch")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = Array(repeating: Float(0.25), count: 100)
    let second = Array(repeating: Float(0.5), count: 25)
    let terry = folder.appendingPathComponent("Terry.wav")
    let terry2 = folder.appendingPathComponent("Terry 2.wav")
    try writeMono(terry, first)
    try writeMono(terry2, second)
    let firstBytes = try Data(contentsOf: terry)
    let doc = document([
        speaker(assetID: "t1", name: "Terry", number: 1, takes: [("t1", 0), ("t2", 10)]),
    ])
    let model = open(doc, files: ["t1": terry, "t2": terry2])
    expectClose(
        model.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, first), (10, second)])
    )
    #expect(try Data(contentsOf: terry) == firstBytes)
    #expect(try WAVIO.load(url: terry2).frameCount == second.count)
    let saved = try #require(model.captureDocument().tracks[0].takes)
    #expect(saved.map(\.assetID) == ["t1", "t2"])
    #expect(saved.map(\.startFrame) == [0, 10])
}

@Test @MainActor func reopeningAndRecordingTakeThreeKeepsAllThree() throws {
    let folder = try scratchFolder("takes-three")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = Array(repeating: Float(0.25), count: 80)
    let second = Array(repeating: Float(0.5), count: 20)
    let third = Array(repeating: Float(0.25), count: 10)
    let terry = folder.appendingPathComponent("Terry.wav")
    let terry2 = folder.appendingPathComponent("Terry 2.wav")
    try writeMono(terry, first)
    try writeMono(terry2, second)
    let recording = folder.appendingPathComponent("Speaker_1.recording.wav")
    try writeMono(recording, third)
    let doc = document([
        speaker(assetID: "t1", name: "Terry", number: 1, takes: [("t1", 0), ("t2", 80)]),
    ])
    let model = open(doc, files: ["t1": terry, "t2": terry2])
    let before = WorkingTakeSave.reconstruct(takes: [(0, first), (80, second)])
    expectClose(model.session.engine.voiceSamplesForTest(0), before)
    model.session.sourceFolder = folder
    let withThird = WorkingTakeSave.splice(old: before, punch: 100, take: third)
    model.session.engine.stageWorkingTakesForTest(
        buffers: [withThird],
        speakerNumbers: [1],
        sampleRate: 48_000,
        recordedFiles: [0: recording],
        priorSaves: 0,
        startFrames: [0: 100]
    )
    try model.session.saveWorkingTakesForTest()
    let saved = try #require(model.session.voices[0].timelineTakes?.last?.fileURL)
    #expect(saved.lastPathComponent == "Terry 3.wav")
    #expect(try WAVIO.load(url: saved).frameCount == third.count)
    model.retargetTake(from: saved, to: saved, assetID: "t3")
    let placed = try #require(model.captureDocument().tracks[0].takes)
    #expect(placed.map(\.assetID) == ["t1", "t2", "t3"])
    #expect(placed.map(\.startFrame) == [0, 80, 100])

    let reopened = open(
        model.captureDocument(),
        files: ["t1": terry, "t2": terry2, "t3": saved]
    )
    expectClose(
        reopened.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, first), (80, second), (100, third)])
    )
}

@Test @MainActor func recordOffKeepsTheSavedListAndWritesNoFile() throws {
    let folder = try scratchFolder("takes-record-off")
    defer { try? FileManager.default.removeItem(at: folder) }
    let terrySamples = Array(repeating: Float(0.25), count: 40)
    let rickSamples = Array(repeating: Float(0.5), count: 40)
    let terry = folder.appendingPathComponent("Terry.wav")
    let rick = folder.appendingPathComponent("Rick.wav")
    try writeMono(terry, terrySamples)
    try writeMono(rick, rickSamples)
    let rickBytes = try Data(contentsOf: rick)
    let added = Array(repeating: Float(0.25), count: 12)
    let terryRec = folder.appendingPathComponent("Speaker_1.recording.wav")
    let rickRec = folder.appendingPathComponent("Speaker_2.recording.wav")
    try writeMono(terryRec, added)
    try writeMono(rickRec, Array(repeating: Float(0.5), count: 12))

    let doc = document([
        speaker(assetID: "terry", name: "Terry", number: 1, takes: [("terry", 0)]),
        speaker(assetID: "rick", name: "Rick", number: 2, takes: [("rick", 0)]),
    ])
    let model = open(doc, files: ["terry": terry, "rick": rick])
    let rickList = model.session.voices[1].timelineTakes
    model.session.voices[1].recordEnabled = false
    model.session.sourceFolder = folder
    let terryTrack = WorkingTakeSave.splice(old: terrySamples, punch: 40, take: added)
    model.session.engine.stageWorkingTakesForTest(
        buffers: [terryTrack, rickSamples],
        speakerNumbers: [1, 2],
        sampleRate: 48_000,
        recordedFiles: [0: terryRec, 1: rickRec],
        priorSaves: 0,
        recordDisabled: [1],
        startFrames: [0: 40]
    )
    try model.session.saveWorkingTakesForTest()
    #expect(model.session.voices[0].timelineTakes?.map(\.startFrame) == [0, 40])
    #expect(model.session.voices[1].timelineTakes == rickList)
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Rick 2.wav").path) == false)
    #expect(try Data(contentsOf: rick) == rickBytes)
    #expect(model.session.voices[0].timelineTakes?.count == 2)
}

@Test @MainActor func inputOffKeepsTheSavedListAndWritesNoFile() throws {
    let folder = try scratchFolder("takes-input-off")
    defer { try? FileManager.default.removeItem(at: folder) }
    let terrySamples = Array(repeating: Float(0.25), count: 40)
    let rickSamples = Array(repeating: Float(0.5), count: 40)
    let terry = folder.appendingPathComponent("Terry.wav")
    let rick = folder.appendingPathComponent("Rick.wav")
    try writeMono(terry, terrySamples)
    try writeMono(rick, rickSamples)
    let added = Array(repeating: Float(0.25), count: 8)
    let terryRec = folder.appendingPathComponent("Speaker_1.recording.wav")
    try writeMono(terryRec, added)

    let doc = document([
        speaker(assetID: "terry", name: "Terry", number: 1, takes: [("terry", 0)]),
        speaker(assetID: "rick", name: "Rick", number: 2, takes: [("rick", 0)]),
    ])
    let model = open(doc, files: ["terry": terry, "rick": rick])
    let rickList = model.session.voices[1].timelineTakes
    model.session.voices[1].inputChannel = nil
    model.session.voices[1].recordEnabled = true
    model.session.sourceFolder = folder
    model.session.engine.stageWorkingTakesForTest(
        buffers: [
            WorkingTakeSave.splice(old: terrySamples, punch: 40, take: added),
            rickSamples,
        ],
        speakerNumbers: [1, 2],
        sampleRate: 48_000,
        recordedFiles: [0: terryRec],
        priorSaves: 0,
        startFrames: [0: 40]
    )
    try model.session.saveWorkingTakesForTest()
    #expect(model.session.voices[1].inputChannel == nil)
    #expect(model.session.voices[1].timelineTakes == rickList)
    #expect(model.session.voices[0].timelineTakes?.map(\.startFrame) == [0, 40])
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Rick 2.wav").path) == false)
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Terry 2.wav").path))
}

@Test @MainActor func aMissingTakeIsSkippedAndTheRestStillOpen() throws {
    let folder = try scratchFolder("takes-missing")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = Array(repeating: Float(0.25), count: 60)
    let third = Array(repeating: Float(0.5), count: 15)
    let terry = folder.appendingPathComponent("Terry.wav")
    let terry3 = folder.appendingPathComponent("Terry 3.wav")
    try writeMono(terry, first)
    try writeMono(terry3, third)
    let gone = folder.appendingPathComponent("Terry 2.wav")
    try Data("not-audio".utf8).write(to: gone)
    let doc = document([
        speaker(
            assetID: "t1",
            name: "Terry",
            number: 1,
            takes: [("t1", 0), ("t2", 20), ("t3", 40)]
        ),
    ])
    let model = open(doc, files: ["t1": terry, "t2": gone, "t3": terry3])
    #expect(model.hasSession)
    #expect(model.session.voices.count == 1)
    expectClose(
        model.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, first), (40, third)])
    )
    let kept = try #require(model.captureDocument().tracks[0].takes)
    #expect(kept.map(\.assetID) == ["t1", "t2", "t3"])
    #expect(kept.map(\.startFrame) == [0, 20, 40])

    let removed = open(doc, files: ["t1": terry, "t3": terry3])
    #expect(removed.hasSession)
    #expect(removed.session.voices.count == 1)
    expectClose(
        removed.session.engine.voiceSamplesForTest(0),
        WorkingTakeSave.reconstruct(takes: [(0, first), (40, third)])
    )
    let stillListed = try #require(removed.captureDocument().tracks[0].takes)
    #expect(stillListed.map(\.assetID) == ["t1", "t2", "t3"])
}
