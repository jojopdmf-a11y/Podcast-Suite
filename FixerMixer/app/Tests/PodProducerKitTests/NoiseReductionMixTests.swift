import Foundation
import Testing
@testable import PodProducerKit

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
