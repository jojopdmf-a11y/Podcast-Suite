import Foundation
import Testing
@testable import PodProducerKit

private let near: Float = 0.002

private func scratchFolder(_ name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func writeMono(_ url: URL, sample: Float, frames: Int = 240) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(
            sampleRate: 48_000,
            channelCount: 1,
            samples: Array(repeating: sample, count: frames)
        )
    )
}

private func writeStereo(_ url: URL, sample: Float, frames: Int = 240) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(
            sampleRate: 48_000,
            channelCount: 2,
            samples: Array(repeating: sample, count: frames * 2)
        )
    )
}

private struct SpeakerPaint {
    var name: String
    var faderDb: Float
    var pan: Float
    var eqGain: Float
    var nrEnabled: Bool
    var nrPosition: Float
    var sample: Float
}

@MainActor
private func paint(_ session: MixerSession, index: Int, _ paint: SpeakerPaint) {
    session.voices[index].name = paint.name
    session.voices[index].faderDb = paint.faderDb
    session.voices[index].pan = paint.pan
    session.voices[index].eq.gains[0] = paint.eqGain
    session.voices[index].noiseReductionEnabled = paint.nrEnabled
    session.voices[index].noiseReductionPosition = paint.nrPosition
}

@MainActor
private func expectPaired(
    _ session: MixerSession,
    index: Int,
    speakerNumber: Int,
    paint: SpeakerPaint,
    file: URL
) {
    #expect(session.voices.indices.contains(index))
    guard session.voices.indices.contains(index) else { return }
    let voice = session.voices[index]
    #expect(voice.speakerNumber == speakerNumber)
    #expect(session.engine.speakerNumberForTest(index) == speakerNumber)
    #expect(voice.name == paint.name)
    #expect(abs(voice.faderDb - paint.faderDb) < 0.001)
    #expect(abs(voice.pan - paint.pan) < 0.001)
    #expect(abs(voice.eq.gains[0] - paint.eqGain) < 0.001)
    #expect(voice.noiseReductionEnabled == paint.nrEnabled)
    #expect(abs(voice.noiseReductionPosition - paint.nrPosition) < 0.001)
    #expect(voice.fileURL?.standardizedFileURL.path == file.standardizedFileURL.path)
    #expect(voice.timelineTakes == nil)
    let samples = session.engine.voiceSamplesForTest(index)
    #expect(samples.isEmpty == false)
    if let first = samples.first {
        #expect(abs(first - paint.sample) < near)
    }
}

@MainActor
private func makeLoadedSession(
    folder: URL,
    speakers: [(assetID: String, file: String, paint: SpeakerPaint)]
) throws -> (MixerSession, [String: URL]) {
    var files: [String: URL] = [:]
    var items: [(url: URL, assetID: String)] = []
    for speaker in speakers {
        let url = folder.appendingPathComponent(speaker.file)
        try writeMono(url, sample: speaker.paint.sample)
        files[speaker.assetID] = url
        items.append((url, speaker.assetID))
    }
    let session = MixerSession()
    session.allowRemovingTracksWithAudio = true
    session.importDepotAudio(items, append: false)
    #expect(session.voices.count == speakers.count)
    for (index, speaker) in speakers.enumerated() {
        paint(session, index: index, speaker.paint)
    }
    session.syncParamsToEngine()
    return (session, files)
}

@MainActor
private func saveAndRestore(
    _ session: MixerSession,
    files: [String: URL]
) throws -> MixerSession {
    let encoded = try session.producerDocument().encoded()
    let document = try #require(ProducerSessionDocument.decode(encoded))
    #expect(document.tracks.allSatisfy { $0.takes == nil || $0.role != "speaker" || $0.assetID == nil })
    let restored = MixerSession()
    restored.restoreProducerDocument(document) { files[$0] }
    return restored
}

private let terry = SpeakerPaint(
    name: "Terry", faderDb: -1.5, pan: -0.4, eqGain: 2, nrEnabled: true, nrPosition: 0.2, sample: 0.11
)
private let rick = SpeakerPaint(
    name: "Rick", faderDb: -3.0, pan: 0.1, eqGain: 4, nrEnabled: false, nrPosition: 0.5, sample: 0.22
)
private let sam = SpeakerPaint(
    name: "Sam", faderDb: -4.5, pan: 0.35, eqGain: 6, nrEnabled: true, nrPosition: 0.8, sample: 0.33
)
private let lee = SpeakerPaint(
    name: "Lee", faderDb: -6.0, pan: -0.2, eqGain: 8, nrEnabled: false, nrPosition: 0.1, sample: 0.44
)

@Test @MainActor func removingSpeakerOneKeepsRemainingStripsPairedAfterReopen() throws {
    let folder = try scratchFolder("restore-remove-first")
    defer { try? FileManager.default.removeItem(at: folder) }
    let (session, files) = try makeLoadedSession(folder: folder, speakers: [
        ("s1", "Speaker_1.wav", terry),
        ("s2", "Speaker_2.wav", rick),
        ("s3", "Speaker_3.wav", sam),
        ("s4", "Speaker_4.wav", lee),
    ])
    session.removeEmptyStrip(session.voices[0].id)
    #expect(session.voices.map(\.speakerNumber) == [2, 3, 4])
    #expect(session.producerDocument().tracks.map(\.speakerNumber) == [2, 3, 4])
    #expect(session.producerDocument().tracks.allSatisfy { $0.takes == nil })

    let restored = try saveAndRestore(session, files: files)
    #expect(restored.voices.count == 3)
    expectPaired(restored, index: 0, speakerNumber: 2, paint: rick, file: files["s2"]!)
    expectPaired(restored, index: 1, speakerNumber: 3, paint: sam, file: files["s3"]!)
    expectPaired(restored, index: 2, speakerNumber: 4, paint: lee, file: files["s4"]!)
    #expect(restored.sampleRate == 48_000)
    #expect(restored.waveformPeaks.isEmpty == false)
}

@Test @MainActor func removingAMiddleSpeakerKeepsRemainingStripsPairedAfterReopen() throws {
    let folder = try scratchFolder("restore-remove-middle")
    defer { try? FileManager.default.removeItem(at: folder) }
    let (session, files) = try makeLoadedSession(folder: folder, speakers: [
        ("s1", "Speaker_1.wav", terry),
        ("s2", "Speaker_2.wav", rick),
        ("s3", "Speaker_3.wav", sam),
        ("s4", "Speaker_4.wav", lee),
    ])
    session.removeEmptyStrip(session.voices[1].id)
    #expect(session.voices.map(\.speakerNumber) == [1, 3, 4])

    let restored = try saveAndRestore(session, files: files)
    #expect(restored.voices.count == 3)
    expectPaired(restored, index: 0, speakerNumber: 1, paint: terry, file: files["s1"]!)
    expectPaired(restored, index: 1, speakerNumber: 3, paint: sam, file: files["s3"]!)
    expectPaired(restored, index: 2, speakerNumber: 4, paint: lee, file: files["s4"]!)
}

@Test @MainActor func secondReopenAfterRemovingSpeakerOneStillKeepsPairing() throws {
    let folder = try scratchFolder("restore-remove-twice")
    defer { try? FileManager.default.removeItem(at: folder) }
    let (session, files) = try makeLoadedSession(folder: folder, speakers: [
        ("s1", "Speaker_1.wav", terry),
        ("s2", "Speaker_2.wav", rick),
        ("s3", "Speaker_3.wav", sam),
    ])
    session.removeEmptyStrip(session.voices[0].id)

    let first = try saveAndRestore(session, files: files)
    expectPaired(first, index: 0, speakerNumber: 2, paint: rick, file: files["s2"]!)
    expectPaired(first, index: 1, speakerNumber: 3, paint: sam, file: files["s3"]!)

    let second = try saveAndRestore(first, files: files)
    #expect(second.voices.map(\.speakerNumber) == [2, 3])
    expectPaired(second, index: 0, speakerNumber: 2, paint: rick, file: files["s2"]!)
    expectPaired(second, index: 1, speakerNumber: 3, paint: sam, file: files["s3"]!)
}

@Test @MainActor func blankSpeakerAndStereoBedStayPairedAfterRemovingSpeakerOne() throws {
    let folder = try scratchFolder("restore-remove-mixed")
    defer { try? FileManager.default.removeItem(at: folder) }
    let (session, filesIn) = try makeLoadedSession(folder: folder, speakers: [
        ("s1", "Speaker_1.wav", terry),
        ("s2", "Speaker_2.wav", rick),
        ("s3", "Speaker_3.wav", sam),
    ])
    var files = filesIn
    session.addBlankStrip()
    let blankNumber = try #require(session.voices.last?.speakerNumber)
    session.voices[session.voices.count - 1].name = "Booth"
    session.voices[session.voices.count - 1].faderDb = -8
    session.voices[session.voices.count - 1].pan = 0.5
    session.voices[session.voices.count - 1].eq.gains[0] = 1
    session.voices[session.voices.count - 1].noiseReductionEnabled = true
    session.voices[session.voices.count - 1].noiseReductionPosition = 0.3

    let bedURL = folder.appendingPathComponent("bed.wav")
    try writeStereo(bedURL, sample: 0.55)
    files["bed"] = bedURL
    session.importDepotAudio([(bedURL, "bed")], append: true)
    #expect(session.stereos.count == 1)
    session.stereos[0].name = "Music Bed"
    session.stereos[0].faderDb = -2
    session.syncParamsToEngine()

    session.removeEmptyStrip(session.voices[0].id)
    #expect(session.voices.map(\.speakerNumber) == [2, 3, blankNumber])
    #expect(session.voices.last?.fileURL == nil)
    #expect(session.stereos.count == 1)

    let restored = try saveAndRestore(session, files: files)
    #expect(restored.voices.count == 3)
    expectPaired(restored, index: 0, speakerNumber: 2, paint: rick, file: files["s2"]!)
    expectPaired(restored, index: 1, speakerNumber: 3, paint: sam, file: files["s3"]!)
    #expect(restored.voices[2].speakerNumber == blankNumber)
    #expect(restored.engine.speakerNumberForTest(2) == blankNumber)
    #expect(restored.voices[2].name == "Booth")
    #expect(abs(restored.voices[2].faderDb - (-8)) < 0.001)
    #expect(abs(restored.voices[2].pan - 0.5) < 0.001)
    #expect(restored.voices[2].noiseReductionEnabled)
    #expect(abs(restored.voices[2].noiseReductionPosition - 0.3) < 0.001)
    #expect(restored.voices[2].fileURL == nil)
    #expect(restored.stereos.count == 1)
    #expect(restored.stereos[0].name == "Music Bed")
    #expect(abs(restored.stereos[0].faderDb - (-2)) < 0.001)
    #expect(restored.stereos[0].fileURL?.standardizedFileURL.path == bedURL.standardizedFileURL.path)
}

@Test @MainActor func olderProjectWithoutSpeakerNumbersStillOpensInTrackOrder() throws {
    let folder = try scratchFolder("restore-legacy-numbers")
    defer { try? FileManager.default.removeItem(at: folder) }
    let terryURL = folder.appendingPathComponent("Terry.wav")
    let rickURL = folder.appendingPathComponent("Rick.wav")
    try writeMono(terryURL, sample: 0.11)
    try writeMono(rickURL, sample: 0.22)

    let json = """
    {"formatVersion":1,"mixJSON":"","tracks":[
      {"assetID":"terry","name":"Terry","role":"speaker"},
      {"assetID":"rick","name":"Rick","role":"speaker"}
    ]}
    """
    let decoded = try #require(ProducerSessionDocument.decode(Data(json.utf8)))
    #expect(decoded.tracks[0].speakerNumber == nil)
    #expect(decoded.tracks[1].speakerNumber == nil)

    let session = MixerSession()
    session.restoreProducerDocument(decoded) { id in
        ["terry": terryURL, "rick": rickURL][id]
    }
    #expect(session.voices.map(\.speakerNumber) == [1, 2])
    #expect(session.engine.speakerNumberForTest(0) == 1)
    #expect(session.engine.speakerNumberForTest(1) == 2)
    #expect(session.voices[0].name == "Terry")
    #expect(session.voices[1].name == "Rick")
    #expect(abs((session.engine.voiceSamplesForTest(0).first ?? 0) - 0.11) < near)
    #expect(abs((session.engine.voiceSamplesForTest(1).first ?? 0) - 0.22) < near)
}
