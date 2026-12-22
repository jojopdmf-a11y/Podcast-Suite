import Foundation
import Testing
@testable import PodLounge
@testable import PodLoungeCore
@testable import PodProducerKit

private func noisyVoice(sampleRate: Double, seconds: Double) -> [Float] {
    let count = Int(sampleRate * seconds)
    var output = [Float](repeating: 0, count: count)
    var seed: UInt64 = 0xC0FFEE
    for index in 0..<count {
        seed = seed &* 6364136223846793005 &+ 1
        let noise = Float(Int32(truncatingIfNeeded: seed >> 33)) / Float(Int32.max) * 0.12
        let t = Double(index) / sampleRate
        let voiced = Float(sin(2 * Double.pi * 180 * t) * 0.25 + sin(2 * Double.pi * 360 * t) * 0.08)
        output[index] = voiced + noise
    }
    return output
}

private func maxAbsDiff(_ a: [Float], _ b: [Float], from start: Int = 0) -> Float {
    let n = min(a.count, b.count)
    var best: Float = 0
    if start >= n { return 0 }
    for i in start..<n { best = max(best, abs(a[i] - b[i])) }
    return best
}

private func writeNoisyWAV(_ url: URL) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: noisyVoice(sampleRate: 48_000, seconds: 0.35))
    )
}

@MainActor
private func makeSession() throws -> (ProjectSession, URL, UserDefaults, String) {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-lounge-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let suite = "nr-lounge-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let session = ProjectSession(recentDefaults: defaults)
    let package = try ProjectPackage.create(
        at: scratch.appendingPathComponent("Show.podparlor"),
        name: "Show"
    )
    session.package = package
    return (session, scratch, defaults, suite)
}

/// GitHub Actions runs the full Pod Lounge suite in parallel on slower Mac runners.
/// The wait returns as soon as cleaned audio is installed, so a generous ceiling
/// does not slow the fast path.
let cleanedAudioWaitTimeoutSeconds: Double = 28

@MainActor
private func waitUntilCleaned(_ session: ProjectSession, timeoutSeconds: Double = cleanedAudioWaitTimeoutSeconds) async throws {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
        if session.fixer.session.voices.indices.contains(0),
           session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id) {
            return
        }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    Issue.record("Timed out waiting for cleaned audio to install.")
}

@Test func cleanedAudioInstallWaitIsLongEnoughForCI() {
    #expect(cleanedAudioWaitTimeoutSeconds >= 25)
    #expect(cleanedAudioWaitTimeoutSeconds <= 30)
}

@Test @MainActor func decksNoiseReductionToggleAndSliderChangePlayback() async throws {
    let (session, scratch, defaults, suite) = try makeSession()
    defer {
        try? FileManager.default.removeItem(at: scratch)
        defaults.removePersistentDomain(forName: suite)
    }

    let source = scratch.appendingPathComponent("host.wav")
    try writeNoisyWAV(source)
    let imported = session.importAudio(urls: [source])
    session.selectedAssetID = try #require(imported.first?.id)
    session.addSelectedDepotToFixer()

    session.fixer.session.voices[0].dspBypass = true
    session.fixer.session.masterComp.bypass = true
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let dry = session.fixer.session.engine.renderForTest(frames: 8_000)

    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.voices[0].noiseReductionPosition = 0
    session.fixer.session.syncParamsToEngine()
    try await waitUntilCleaned(session)

    session.fixer.session.engine.seek(toFrame: 0)
    let light = session.fixer.session.engine.renderForTest(frames: 8_000)
    session.fixer.session.voices[0].noiseReductionPosition = 1
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let strong = session.fixer.session.engine.renderForTest(frames: 8_000)

    session.fixer.session.voices[0].noiseReductionEnabled = false
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let restored = session.fixer.session.engine.renderForTest(frames: 8_000)

    #expect(session.fixer.deckNoiseIsInstalled(id: session.fixer.session.voices[0].id))
    #expect(maxAbsDiff(light.left, dry.left, from: 1_200) > 0.01)
    #expect(maxAbsDiff(strong.left, light.left, from: 1_200) > 0.005)
    #expect(maxAbsDiff(restored.left, dry.left) < 0.00001)
}

@Test @MainActor func addingAValetFileKeepsNoiseReductionAndReinstallsCleanedAudio() async throws {
    let (session, scratch, defaults, suite) = try makeSession()
    defer {
        try? FileManager.default.removeItem(at: scratch)
        defaults.removePersistentDomain(forName: suite)
    }

    let host = scratch.appendingPathComponent("host.wav")
    let guest = scratch.appendingPathComponent("guest.wav")
    try writeNoisyWAV(host)
    try writeNoisyWAV(guest)

    let importedHost = session.importAudio(urls: [host])
    session.selectedAssetID = try #require(importedHost.first?.id)
    session.addSelectedDepotToFixer()

    session.fixer.session.voices[0].dspBypass = true
    session.fixer.session.masterComp.bypass = true
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.voices[0].noiseReductionPosition = 0.9
    session.fixer.session.syncParamsToEngine()
    try await waitUntilCleaned(session)
    #expect(session.fixer.deckNoiseIsInstalled(id: 0))

    session.fixer.session.engine.seek(toFrame: 0)
    let beforeOn = session.fixer.session.engine.renderForTest(frames: 8_000)
    session.fixer.session.voices[0].noiseReductionEnabled = false
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let beforeOff = session.fixer.session.engine.renderForTest(frames: 8_000)
    #expect(maxAbsDiff(beforeOn.left, beforeOff.left, from: 1_200) > 0.01)

    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.syncParamsToEngine()

    let importedGuest = session.importAudio(urls: [guest])
    session.selectedAssetID = try #require(importedGuest.first?.id)
    session.addSelectedDepotToFixer()

    #expect(session.fixer.session.voices.count == 2)
    #expect(session.fixer.session.voices[0].noiseReductionEnabled)
    #expect(abs(session.fixer.session.voices[0].noiseReductionPosition - 0.9) < 0.0001)
    #expect(session.fixer.deckNoiseIsInstalled(id: 0))

    session.fixer.session.voices[0].dspBypass = true
    session.fixer.session.voices[1].mute = true
    session.fixer.session.masterComp.bypass = true
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let afterOn = session.fixer.session.engine.renderForTest(frames: 8_000)
    session.fixer.session.voices[0].noiseReductionEnabled = false
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let afterOff = session.fixer.session.engine.renderForTest(frames: 8_000)
    #expect(maxAbsDiff(afterOn.left, afterOff.left, from: 1_200) > 0.01)
}

@Test @MainActor func staleCleanedCacheAfterReloadMakesNoiseReductionInaudibleUntilReinstalled() async throws {
    let (session, scratch, defaults, suite) = try makeSession()
    defer {
        try? FileManager.default.removeItem(at: scratch)
        defaults.removePersistentDomain(forName: suite)
    }

    let host = scratch.appendingPathComponent("host.wav")
    let guest = scratch.appendingPathComponent("guest.wav")
    try writeNoisyWAV(host)
    try writeNoisyWAV(guest)

    let importedHost = session.importAudio(urls: [host])
    session.selectedAssetID = try #require(importedHost.first?.id)
    session.addSelectedDepotToFixer()
    session.fixer.session.voices[0].dspBypass = true
    session.fixer.session.masterComp.bypass = true
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.voices[0].noiseReductionPosition = 1
    session.fixer.session.syncParamsToEngine()
    try await waitUntilCleaned(session)

    let importedGuest = session.importAudio(urls: [guest])
    session.selectedAssetID = try #require(importedGuest.first?.id)
    session.addSelectedDepotToFixer()
    #expect(session.fixer.session.voices[0].noiseReductionEnabled)

    // Root cause: engine.load clears the cleaned playback copy. If that copy is
    // not installed again, NR can be on and still match the dry original.
    // Hold the coordinator still so this measures the missing buffer itself.
    let sync = session.fixer.onParametersSynced
    session.fixer.onParametersSynced = nil
    session.fixer.clearDeckNoise(id: 0)
    #expect(session.fixer.deckNoiseIsInstalled(id: 0) == false)
    session.fixer.session.voices[1].mute = true
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let missingOn = session.fixer.session.engine.renderForTest(frames: 8_000)
    session.fixer.session.voices[0].noiseReductionEnabled = false
    session.fixer.session.syncParamsToEngine()
    session.fixer.session.engine.seek(toFrame: 0)
    let missingOff = session.fixer.session.engine.renderForTest(frames: 8_000)
    #expect(maxAbsDiff(missingOn.left, missingOff.left) < 0.00001)

    session.fixer.onParametersSynced = sync
    session.fixer.session.voices[0].noiseReductionEnabled = true
    session.fixer.session.syncParamsToEngine()
    #expect(session.fixer.deckNoiseIsInstalled(id: 0))
    session.fixer.session.engine.seek(toFrame: 0)
    let restoredOn = session.fixer.session.engine.renderForTest(frames: 8_000)
    #expect(maxAbsDiff(restoredOn.left, missingOff.left, from: 1_200) > 0.01)
}
