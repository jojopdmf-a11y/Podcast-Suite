import Foundation
import Testing
@testable import PodLounge
@testable import PodLoungeCore
@testable import PodProducerKit

private func burstTrack(sampleRate: Double, seconds: Double, burstEvery: Double = 30) -> [Float] {
    let count = Int((sampleRate * seconds).rounded())
    var samples = [Float](repeating: 0, count: count)
    let burstLen = max(8, Int(sampleRate * 0.012))
    var t = 0.0
    while t < seconds {
        let start = Int((t * sampleRate).rounded())
        for i in 0..<burstLen {
            let index = start + i
            if index >= 0 && index < count {
                samples[index] = 0.7 * sin(Float(i) * 0.37) * (1 - Float(i) / Float(burstLen))
            }
        }
        t += burstEvery
    }
    return samples
}

private func peakIndex(_ samples: [Float], around center: Int, window: Int) -> Int {
    let start = max(0, center - window)
    let end = min(samples.count, center + window)
    var best = start
    var mag: Float = 0
    guard start < end else { return center }
    for i in start..<end {
        let value = abs(samples[i])
        if value > mag {
            mag = value
            best = i
        }
    }
    return best
}

/// Lag of `other` versus `original` near `center`. Positive means `other` is late.
private func alignmentLag(_ original: [Float], _ other: [Float], center: Int, search: Int) -> Int {
    let span = min(1_200, max(64, search / 8))
    var bestLag = 0
    var best = -Float.greatestFiniteMagnitude
    let start = max(0, center - span)
    let end = min(original.count, center + span)
    for lag in -search...search {
        var sum: Float = 0
        for i in start..<end {
            let j = i + lag
            if j >= 0 && j < other.count {
                sum += original[i] * other[j]
            }
        }
        if sum > best {
            best = sum
            bestLag = lag
        }
    }
    return bestLag
}

private func assertAligned(
    original: [Float],
    cleaned: [Float],
    sampleRate: Double,
    marks: [Double]
) {
    #expect(cleaned.count == original.count)
    let window = Int(2 * sampleRate)
    for mark in marks {
        let burst = Int((mark * sampleRate).rounded())
        let inPeak = peakIndex(original, around: burst, window: Int(0.05 * sampleRate))
        let outPeak = peakIndex(cleaned, around: burst, window: window)
        #expect(abs(outPeak - inPeak) <= window)
        let lag = alignmentLag(original, cleaned, center: inPeak, search: 64)
        #expect(abs(lag) <= 2)
    }
}

@Test func longFilesStayAlignedAtFortyFourOneFortyEightAndNinetySix() throws {
    let seconds = 330.0
    let rates: [Double] = [44_100, 48_000, 96_000]
    for rate in rates {
        let input = burstTrack(sampleRate: rate, seconds: seconds)
        let output = try NoiseReduction.clean(samples: input, sampleRate: rate)
        #expect(output.count == input.count)
        assertAligned(
            original: input,
            cleaned: output,
            sampleRate: rate,
            marks: [0, 30, 120, 270, 300]
        )
        let lateCenter = peakIndex(input, around: Int(270 * rate), window: Int(0.05 * rate))
        let late = alignmentLag(input, output, center: lateCenter, search: 64)
        print(String(format: "NR_ALIGN rate=%.0f seconds=%.0f lagAt270=%d samples (%.6fs)", rate, seconds, late, Double(late) / rate))
        #expect(abs(late) <= 2)
    }
}

@Test func legacySidecarWithoutAlgorithmVersionIsStale() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-legacy-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let package = scratch.appendingPathComponent("Show.podlounge", isDirectory: true)
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    let key = try #require(DeckNoiseStore.cacheKey(assetID: "voice-legacy", fileURL: nil))
    let samples = [Float](repeating: 0.1, count: 480)
    try DeckNoiseStore.commit(
        samples: samples,
        sampleRate: 48_000,
        fingerprint: DeckNoiseFingerprint(
            sourceBytes: 12,
            sourceModifiedMilliseconds: 34,
            frames: samples.count,
            sampleRate: 48_000
        ),
        projectRoot: package,
        key: key
    )
    let sidecar = DeckNoiseStore.sidecarURL(projectRoot: package, key: key)
    let legacy = """
    {"sourceBytes":12,"sourceModifiedMilliseconds":34,"frames":480,"sampleRate":48000}
    """
    try Data(legacy.utf8).write(to: sidecar)
    let decoded = try #require(DeckNoiseStore.savedFingerprint(projectRoot: package, key: key))
    #expect(decoded.algorithmVersion == 0)
    #expect(decoded.matchesSource(bytes: 12, modifiedMilliseconds: 34) == false)
    #expect(
        decoded.matches(
            bytes: 12,
            modifiedMilliseconds: 34,
            sampleRate: 48_000,
            frames: 480,
            timelineKey: "0:voice-legacy:take.wav"
        ) == false
    )

    let mismatchedRate = DeckNoiseFingerprint(
        sourceBytes: 12,
        sourceModifiedMilliseconds: 34,
        frames: 480,
        sampleRate: 44_100
    )
    #expect(
        mismatchedRate.matches(
            bytes: 12,
            modifiedMilliseconds: 34,
            sampleRate: 48_000,
            frames: 480,
            timelineKey: ""
        ) == false
    )
    let mismatchedFrames = DeckNoiseFingerprint(
        sourceBytes: 12,
        sourceModifiedMilliseconds: 34,
        frames: 240,
        sampleRate: 48_000
    )
    #expect(
        mismatchedFrames.matches(
            bytes: 12,
            modifiedMilliseconds: 34,
            sampleRate: 48_000,
            frames: 480,
            timelineKey: ""
        ) == false
    )
}

@Test @MainActor func staleLegacyCacheRebuildsOnSync() async throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-rebuild-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let suite = "nr-rebuild-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = ProjectSession(recentDefaults: defaults)
    let package = try ProjectPackage.create(
        at: scratch.appendingPathComponent("Show.podparlor"),
        name: "Show"
    )
    session.package = package

    let source = scratch.appendingPathComponent("host.wav")
    let samples = burstTrack(sampleRate: 48_000, seconds: 1.2, burstEvery: 0.4)
    try WAVIO.write(url: source, buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: samples))
    let imported = session.importAudio(urls: [source])
    session.selectedAssetID = try #require(imported.first?.id)
    session.addSelectedDepotToFixer()
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.syncParamsToEngine()

    let deadline = Date().addingTimeInterval(28)
    while Date() < deadline {
        if session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id) { break }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    #expect(session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id))

    let key = try #require(DeckNoiseStore.cacheKey(assetID: imported.first?.id, fileURL: source))
    let sidecar = DeckNoiseStore.sidecarURL(projectRoot: package.rootURL, key: key)
    let sourceID = try #require(DeckNoiseFingerprint.source(of: source))
    let frames = session.fixer.session.engine.voiceFrameCount(at: 0)
    let legacy = """
    {"sourceBytes":\(sourceID.bytes),"sourceModifiedMilliseconds":\(sourceID.modifiedMilliseconds),"frames":\(frames),"sampleRate":48000}
    """
    try Data(legacy.utf8).write(to: sidecar)
    session.fixer.clearDeckNoise(id: session.fixer.session.voices[0].id)
    session.fixer.session.syncParamsToEngine()

    let rebuildDeadline = Date().addingTimeInterval(28)
    var rebuilt: DeckNoiseFingerprint?
    while Date() < rebuildDeadline {
        if let saved = DeckNoiseStore.savedFingerprint(projectRoot: package.rootURL, key: key),
           saved.algorithmVersion == DeckNoiseFingerprint.currentAlgorithmVersion,
           session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id) {
            rebuilt = saved
            break
        }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    let saved = try #require(rebuilt)
    #expect(saved.algorithmVersion == DeckNoiseFingerprint.currentAlgorithmVersion)
    #expect(saved.frames == frames)
    #expect(abs(saved.sampleRate - 48_000) < 0.5)
}

@Test @MainActor func cleanedTakeKeepsItsTimelineStartFrame() async throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-offset-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let suite = "nr-offset-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let rate = 48_000.0
    let startFrame = Int((1.8 * rate).rounded())
    let source = scratch.appendingPathComponent("late.wav")
    var take = [Float](repeating: 0, count: Int(rate * 1.0))
    for i in 0..<Int(rate * 0.012) {
        take[i] = 0.7 * (1 - Float(i) / Float(Int(rate * 0.012)))
    }
    try WAVIO.write(url: source, buffer: WAVIO.Buffer(sampleRate: rate, channelCount: 1, samples: take))

    let session = ProjectSession(recentDefaults: defaults)
    let package = try ProjectPackage.create(
        at: scratch.appendingPathComponent("Show.podparlor"),
        name: "Show"
    )
    session.package = package
    let imported = session.importAudio(urls: [source])
    session.selectedAssetID = try #require(imported.first?.id)
    session.addSelectedDepotToFixer()

    try session.fixer.session.engine.load(
        voiceTakes: [[MixerEngine.VoiceTakeSource(url: source, startFrame: startFrame)]],
        speakerNumbers: [1],
        stereoURLs: [],
        sampleRateHint: rate
    )
    session.fixer.session.voices[0].timelineTakes = [
        ChannelTimelineTake(assetID: imported.first?.id, fileURL: source, startFrame: startFrame)
    ]
    session.fixer.session.sampleRate = session.fixer.session.engine.sampleRate
    session.fixer.session.frameCount = session.fixer.session.engine.frameCount
    session.fixer.session.voices[0].dspBypass = true
    session.fixer.session.masterComp.bypass = true
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.voices[0].noiseReductionPosition = 1
    session.fixer.session.syncParamsToEngine()

    let original = session.fixer.session.engine.voiceSamplesForTest(0)
    #expect(original.count >= startFrame + take.count)
    #expect(peakIndex(original, around: startFrame, window: 64) >= startFrame - 2)

    let deadline = Date().addingTimeInterval(28)
    while Date() < deadline {
        if session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id) { break }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    #expect(session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id))

    let key = try #require(DeckNoiseStore.cacheKey(assetID: imported.first?.id, fileURL: source))
    let cleaned = try DeckNoiseStore.readCleaned(projectRoot: package.rootURL, key: key)
    #expect(cleaned.count == original.count)
    let inPeak = peakIndex(original, around: startFrame, window: 400)
    let outPeak = peakIndex(cleaned, around: startFrame, window: Int(2 * rate))
    #expect(abs(outPeak - inPeak) <= 2)
    let saved = try #require(DeckNoiseStore.savedFingerprint(projectRoot: package.rootURL, key: key))
    #expect(saved.timelineKey.contains("\(startFrame):"))
    #expect(saved.frames == original.count)
}
