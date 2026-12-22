import Foundation
import Testing
@testable import PodProducerKit

@Test func noiseReductionStrengthDisplayMatchesTheCapCurve() {
    #expect(abs(NoiseReductionMix.displayDB(position: 0) - NoiseReductionMix.lightCapDB) < 0.0001)
    #expect(abs(NoiseReductionMix.displayDB(position: 0.5) - NoiseReductionMix.middleCapDB) < 0.0001)
    #expect(abs(NoiseReductionMix.displayDB(position: 1) - NoiseReductionMix.strongCapDB) < 0.0001)
    #expect(NoiseReductionMix.formattedStrengthDB(position: 0) == "6 dB")
    #expect(NoiseReductionMix.formattedStrengthDB(position: 0.5) == "20 dB")
    #expect(NoiseReductionMix.formattedStrengthDB(position: 1) == "30 dB")
    #expect(NoiseReductionMix.formattedStrengthDB(position: -1) == "6 dB")
    #expect(NoiseReductionMix.formattedStrengthDB(position: 2) == "30 dB")
}

@Test func noiseReductionWetMappingIsMonotonicAndNeverFull() {
    let light = NoiseReductionMix.wet(position: 0)
    let middle = NoiseReductionMix.wet(position: 0.5)
    let strong = NoiseReductionMix.wet(position: 1)
    #expect(abs(light - 0.50) < 0.002)
    #expect(abs(middle - 0.90) < 0.0001)
    #expect(abs(strong - 0.97) < 0.002)
    #expect(light < middle)
    #expect(middle < strong)
    var previous = light
    for step in 1...20 {
        let wet = NoiseReductionMix.wet(position: Float(step) / 20)
        #expect(wet + 0.000001 >= previous)
        #expect(wet < 1)
        previous = wet
    }
    #expect(NoiseReductionMix.wet(position: -2) == light)
    #expect(NoiseReductionMix.wet(position: 4) == strong)
    let blended = NoiseReductionMix.sample(original: 0.4, cleaned: 0, wet: light, fade: 1)
    #expect(abs(blended - (1 - light) * 0.4) < 0.00001)
    let midFade = NoiseReductionMix.sample(original: 0.4, cleaned: 0, wet: 1, fade: 0)
    #expect(abs(midFade - 0.4) < 0.00001)
}

@Test @MainActor func oldMixFilesLoadWithNoiseReductionOff() throws {
    let session = MixerSession()
    session.newRecordSession()
    session.addBlankStrip()
    session.voices[0].noiseReductionEnabled = true
    session.voices[0].noiseReductionPosition = 0.2
    let made = MixerMixFile.make(from: session)
    let data = try JSONEncoder().encode(made)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var voices = try #require(object["voices"] as? [[String: Any]])
    voices[0].removeValue(forKey: "noiseReductionEnabled")
    voices[0].removeValue(forKey: "noiseReductionPosition")
    object["voices"] = voices
    let stripped = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(MixerMixFile.Document.self, from: stripped)
    var channel = ChannelStripState.voice(slot: 0, speakerNumber: 1)
    channel.noiseReductionEnabled = true
    channel.noiseReductionPosition = 0.1
    MixerMixFile.apply(try #require(decoded.voices.first), to: &channel)
    #expect(channel.noiseReductionEnabled == false)
    #expect(abs(channel.noiseReductionPosition - 0.5) < 0.0001)

    let other = MixerSession()
    other.newRecordSession()
    other.addBlankStrip()
    MixerMixFile.apply(made, to: other)
    #expect(other.voices[0].noiseReductionEnabled)
    #expect(abs(other.voices[0].noiseReductionPosition - 0.2) < 0.0001)
}

@Test @MainActor func exportBlendUsesTheWetMix() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-export-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let count = 4_800
    let original = [Float](repeating: 0.4, count: count)
    let source = scratch.appendingPathComponent("voice.wav")
    try WAVIO.write(
        url: source,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: original)
    )
    let engine = MixerEngine()
    try engine.load(voiceURLs: [source], speakerNumbers: [1], stereoURLs: [], sampleRateHint: 48_000)
    engine.installCleanedVoice(at: 0, samples: [Float](repeating: 0, count: count))
    var voice = ChannelStripState.voice(slot: 0, speakerNumber: 1, name: "Host")
    voice.noiseReductionEnabled = true
    voice.noiseReductionPosition = 0
    voice.dspBypass = true
    voice.faderDb = 0
    voice.pan = 0
    var comp = MasterCompressorState()
    comp.bypass = true
    engine.updateParams(
        voices: [voice],
        stereos: [],
        masterDb: 0,
        autoMixMode: .off,
        autoDuckMaxAttenuationDb: 9,
        masterComp: comp
    )
    let folder = scratch.appendingPathComponent("bounce", isDirectory: true)
    let plan = MixerEngine.BounceWritePlan(
        voiceFiles: [0: "Host_fixed"],
        stereoFiles: [:],
        mixFile: "mix",
        sampleRate: nil,
        format: .wav24
    )
    let result = try engine.bounce(to: folder, plan: plan)
    #expect(result.fileCount == 2)
    let stem = try WAVIO.load(url: folder.appendingPathComponent("Host_fixed.wav"))
    let mix = try WAVIO.load(url: folder.appendingPathComponent("mix.wav"))
    let wet = NoiseReductionMix.wet(position: 0)
    let pan = cos(Float.pi / 4)
    let expected = (1 - wet) * 0.4 * pan
    let stemLeft = stem.samples[200 * 2]
    let mixLeft = mix.samples[200 * 2]
    #expect(abs(stemLeft - expected) < 0.002)
    #expect(abs(mixLeft - expected) < 0.002)
}

private func writeMonoWAV(_ url: URL, samples: [Float], sampleRate: Double = 48_000) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(sampleRate: sampleRate, channelCount: 1, samples: samples)
    )
}

private func maxAbsDiff(_ a: [Float], _ b: [Float], from start: Int = 0) -> Float {
    let n = min(a.count, b.count)
    var best: Float = 0
    if start >= n { return 0 }
    for i in start..<n { best = max(best, abs(a[i] - b[i])) }
    return best
}

@MainActor
private func preparedNRSession(source: URL) throws -> MixerSession {
    let session = MixerSession()
    session.importAudioFiles([source], append: false)
    session.voices[0].dspBypass = true
    session.voices[0].faderDb = 0
    session.voices[0].pan = 0
    session.masterComp.bypass = true
    session.syncParamsToEngine()
    return session
}

@Test @MainActor func appendingAFileKeepsNoiseReductionOnExistingStrips() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-append-flags-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let first = scratch.appendingPathComponent("host.wav")
    let second = scratch.appendingPathComponent("guest.wav")
    try writeMonoWAV(first, samples: Array(repeating: 0.2, count: 2_400))
    try writeMonoWAV(second, samples: Array(repeating: 0.15, count: 2_400))

    let session = MixerSession()
    session.importAudioFiles([first], append: false)
    session.voices[0].noiseReductionEnabled = true
    session.voices[0].noiseReductionPosition = 0.82
    session.voices[0].dspBypass = true
    session.voices[0].faderDb = -3
    session.syncParamsToEngine()

    session.importAudioFiles([second], append: true)
    #expect(session.voices.count == 2)
    #expect(session.voices[0].noiseReductionEnabled)
    #expect(abs(session.voices[0].noiseReductionPosition - 0.82) < 0.0001)
    #expect(session.voices[0].dspBypass)
    #expect(abs(session.voices[0].faderDb - (-3)) < 0.0001)
    #expect(session.voices[1].noiseReductionEnabled == false)
}

@Test @MainActor func appendingAFileKeepsEarlierTimelineTakes() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-append-takes-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let take1 = scratch.appendingPathComponent("take1.wav")
    let take2 = scratch.appendingPathComponent("take2.wav")
    let extra = scratch.appendingPathComponent("guest.wav")
    try writeMonoWAV(take1, samples: Array(repeating: 0.2, count: 2_400))
    try writeMonoWAV(take2, samples: Array(repeating: 0.4, count: 2_400))
    try writeMonoWAV(extra, samples: Array(repeating: 0.1, count: 2_400))

    let session = MixerSession()
    session.importAudioFiles([take1], append: false)
    session.voices[0].fileURL = take2
    session.voices[0].timelineTakes = [
        ChannelTimelineTake(assetID: "t1", fileURL: take1, startFrame: 0),
        ChannelTimelineTake(assetID: "t2", fileURL: take2, startFrame: 2_400),
    ]
    session.importAudioFiles([extra], append: true)

    let samples = session.engine.voiceSamplesForTest(0)
    #expect(samples.count >= 4_800)
    #expect(abs(samples[100] - 0.2) < 0.002)
    #expect(abs(samples[2_500] - 0.4) < 0.002)
}

@Test @MainActor func noiseReductionToggleAndSliderChangePlaybackAndOffRestoresDry() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-playback-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let count = 8_000
    let original = (0..<count).map { i -> Float in
        0.35 * sin(Float(i) * 0.07)
    }
    let source = scratch.appendingPathComponent("voice.wav")
    try writeMonoWAV(source, samples: original)

    let session = try preparedNRSession(source: source)
    session.engine.seek(toFrame: 0)
    let dry = session.engine.renderForTest(frames: count)

    session.engine.installCleanedVoice(at: 0, samples: [Float](repeating: 0, count: count))
    session.voices[0].noiseReductionEnabled = true
    session.voices[0].noiseReductionPosition = 0
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let light = session.engine.renderForTest(frames: count)

    session.voices[0].noiseReductionPosition = 1
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let strong = session.engine.renderForTest(frames: count)

    session.voices[0].noiseReductionEnabled = false
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let restored = session.engine.renderForTest(frames: count)

    #expect(maxAbsDiff(light.left, dry.left, from: 1_200) > 0.02)
    #expect(maxAbsDiff(strong.left, light.left, from: 1_200) > 0.02)
    #expect(maxAbsDiff(strong.left, dry.left, from: 1_200) > maxAbsDiff(light.left, dry.left, from: 1_200))
    #expect(maxAbsDiff(restored.left, dry.left) < 0.00001)
    #expect(maxAbsDiff(restored.right, dry.right) < 0.00001)
}

@Test @MainActor func engineReloadClearsCleanedAudioSoNoiseReductionGoesSilentUntilReinstalled() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-reload-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let first = scratch.appendingPathComponent("host.wav")
    let second = scratch.appendingPathComponent("guest.wav")
    let original = Array(repeating: Float(0.3), count: 4_800)
    try writeMonoWAV(first, samples: original)
    try writeMonoWAV(second, samples: Array(repeating: 0.1, count: 4_800))

    let session = try preparedNRSession(source: first)
    session.engine.installCleanedVoice(at: 0, samples: [Float](repeating: 0, count: 4_800))
    session.voices[0].noiseReductionEnabled = true
    session.voices[0].noiseReductionPosition = 1
    session.syncParamsToEngine()
    #expect(session.engine.hasCleanedVoice(at: 0))

    session.engine.seek(toFrame: 0)
    let cleaned = session.engine.renderForTest(frames: 4_800)
    session.voices[0].noiseReductionEnabled = false
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let dry = session.engine.renderForTest(frames: 4_800)
    #expect(maxAbsDiff(cleaned.left, dry.left, from: 1_200) > 0.02)

    session.voices[0].noiseReductionEnabled = true
    session.importAudioFiles([second], append: true)
    #expect(session.voices[0].noiseReductionEnabled)
    #expect(session.engine.hasCleanedVoice(at: 0) == false)

    session.voices[0].mute = false
    session.voices[1].mute = true
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let afterReloadOn = session.engine.renderForTest(frames: 4_800)
    session.voices[0].noiseReductionEnabled = false
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let afterReloadOff = session.engine.renderForTest(frames: 4_800)
    #expect(maxAbsDiff(afterReloadOn.left, afterReloadOff.left) < 0.00001)

    session.voices[0].noiseReductionEnabled = true
    session.engine.installCleanedVoice(at: 0, samples: [Float](repeating: 0, count: session.engine.voiceSamplesForTest(0).count))
    session.syncParamsToEngine()
    session.engine.seek(toFrame: 0)
    let reinstalled = session.engine.renderForTest(frames: 4_800)
    #expect(session.engine.hasCleanedVoice(at: 0))
    #expect(maxAbsDiff(reinstalled.left, afterReloadOff.left, from: 1_200) > 0.02)
}
