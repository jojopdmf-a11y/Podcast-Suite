import Foundation
import Testing
@testable import PodLounge
@testable import PodLoungeCore
@testable import PodProducerKit

@Test func noiseReductionLicenseIsVendored() throws {
    let url = try #require(RNNoiseNotice.licenseFileURL())
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("Jean-Marc Valin"))
    #expect(text.contains("Redistribution"))
    #expect(RNNoiseNotice.summary.contains("RNNoise 0.2"))
    #expect(RNNoiseNotice.summary.contains("BSD"))
}

@Test func noiseReductionFingerprintChangesWhenTheFileChanges() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-fp-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let url = scratch.appendingPathComponent("take.wav")
    try Data("one".utf8).write(to: url)
    try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)],
        ofItemAtPath: url.path
    )
    let first = try #require(DeckNoiseFingerprint.source(of: url))
    try Data("one-plus".utf8).write(to: url)
    try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_700_000_100)],
        ofItemAtPath: url.path
    )
    let second = try #require(DeckNoiseFingerprint.source(of: url))
    #expect(first.bytes != second.bytes || first.modifiedMilliseconds != second.modifiedMilliseconds)
}

@Test @MainActor func cancellingACleanDeletesThePartialFile() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-partial-\(UUID().uuidString)", isDirectory: true)
    let package = scratch.appendingPathComponent("Show.podlounge", isDirectory: true)
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let key = try #require(DeckNoiseStore.cacheKey(assetID: "voice-1", fileURL: nil))
    let partial = DeckNoiseStore.partialURL(projectRoot: package, key: key)
    try FileManager.default.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("partial".utf8).write(to: partial)
    let coordinator = DeckNoiseCoordinator()
    coordinator.projectClosing(projectRoot: package)
    #expect(FileManager.default.fileExists(atPath: partial.path) == false)
}

@Test func cleanedCopyMatchesLengthAndLinesUp() throws {
    let rates: [Double] = [48_000, 44_100, 96_000]
    for rate in rates {
        let input = voiced(sampleRate: rate, seconds: 1.0)
        let output = try NoiseReduction.clean(samples: input, sampleRate: rate)
        #expect(output.count == input.count)
        let lag = correlationPeakLag(input, output, search: 80)
        print("SHORT_VOICE rate=\(Int(rate)) lag=\(lag)")
        #expect(abs(lag) <= 2)
        let peak = correlation(input, output, lag: lag)
        let neighbor = max(correlation(input, output, lag: lag - 1), correlation(input, output, lag: lag + 1))
        #expect(peak >= neighbor)
        #expect(peak > 0)
    }
}

@Test func cleaningSixtySecondsReportsRealtimeFactor() throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-speed-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let seconds = 60.0
    let rate = 48_000.0
    let input = voiced(sampleRate: rate, seconds: seconds)
    let url = scratch.appendingPathComponent("minute.wav")
    try DeckNoiseFile.writeMono(input, sampleRate: rate, to: url)
    let read = try DeckNoiseFile.readMono(url)
    #expect(read.samples.count == input.count)
    let started = Date()
    let output = try NoiseReduction.clean(samples: read.samples, sampleRate: rate)
    let elapsed = Date().timeIntervalSince(started)
    #expect(output.count == input.count)
    let factor = seconds / elapsed
    let fortyFiveMinutes = 45 * 60 / factor
    print(String(format: "NR_SPEED audio=%.1fs elapsed=%.3fs factor=%.1fx projected45min=%.2fs", seconds, elapsed, factor, fortyFiveMinutes))
    #expect(factor > 1)
}

@Test @MainActor func exportWaitsUntilTheCleanedCopyIsInTheProject() async throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("nr-wait-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let package = try ProjectPackage.create(
        at: scratch.appendingPathComponent("Show.podlounge"),
        name: "Show"
    )
    let source = scratch.appendingPathComponent("host.wav")
    let samples = voiced(sampleRate: 48_000, seconds: 0.4)
    try DeckNoiseFile.writeMono(samples, sampleRate: 48_000, to: source)
    let model = ProducerLoungeModel(suiteName: "PodParlor")
    model.importDepotFiles([
        ProducerDepotFile(url: source, assetID: "host-1", displayName: "Host"),
    ], append: false)
    #expect(model.deckNoiseVoices().isEmpty == false)
    model.session.voices[0].noiseReductionEnabled = true
    model.session.syncParamsToEngine()
    let coordinator = DeckNoiseCoordinator()
    try await coordinator.waitForExport(model: model, projectRoot: package.rootURL) { _, _ in }
    let key = try #require(DeckNoiseStore.cacheKey(assetID: "host-1", fileURL: source))
    #expect(FileManager.default.fileExists(atPath: DeckNoiseStore.finalURL(projectRoot: package.rootURL, key: key).path))
    let saved = try #require(DeckNoiseStore.savedFingerprint(projectRoot: package.rootURL, key: key))
    let sourceID = try #require(DeckNoiseFingerprint.source(of: source))
    #expect(saved.matchesSource(bytes: sourceID.bytes, modifiedMilliseconds: sourceID.modifiedMilliseconds))
    #expect(saved.algorithmVersion == DeckNoiseFingerprint.currentAlgorithmVersion)
    #expect(abs(saved.sampleRate - 48_000) < 0.5)
    #expect(saved.frames > 0)
    #expect(FileManager.default.fileExists(atPath: DeckNoiseStore.partialURL(projectRoot: package.rootURL, key: key).path) == false)
}

private func voiced(sampleRate: Double, seconds: Double) -> [Float] {
    let count = Int(sampleRate * seconds)
    var output = [Float](repeating: 0, count: count)
    let period = sampleRate / 140
    var next = 0.0
    var low = (0.0, 0.0)
    var mid = (0.0, 0.0)
    var high = (0.0, 0.0)
    for index in 0..<count {
        var excite: Float = 0
        if Double(index) >= next {
            excite = 1
            next += period
        }
        let a = resonator(excite, frequency: 700, bandwidth: 90, sampleRate: sampleRate, memory: &low)
        let b = resonator(excite, frequency: 1200, bandwidth: 120, sampleRate: sampleRate, memory: &mid)
        let c = resonator(excite, frequency: 2600, bandwidth: 180, sampleRate: sampleRate, memory: &high)
        output[index] = a + 0.55 * b + 0.25 * c
    }
    let peak = output.map { abs($0) }.max() ?? 1
    let gain: Float = 0.35 / max(peak, 1e-6)
    let edge = Int(sampleRate * 0.02)
    for index in output.indices {
        var envelope: Float = 1
        if index < edge { envelope = Float(index) / Float(edge) }
        if index > count - edge { envelope = Float(count - index) / Float(edge) }
        output[index] *= gain * envelope
    }
    return output
}

private func resonator(
    _ input: Float,
    frequency: Double,
    bandwidth: Double,
    sampleRate: Double,
    memory: inout (Double, Double)
) -> Float {
    let radius = exp(-.pi * bandwidth / sampleRate)
    let a1 = 2 * radius * cos(2 * .pi * frequency / sampleRate)
    let a2 = -(radius * radius)
    let y = Double(input) + a1 * memory.0 + a2 * memory.1
    memory.1 = memory.0
    memory.0 = y
    return Float(y)
}

private func correlation(_ a: [Float], _ b: [Float], lag: Int) -> Float {
    let count = min(a.count, b.count)
    var sum: Float = 0
    var n = 0
    let start = max(0, -lag)
    let end = min(count, count - lag)
    if start >= end { return 0 }
    for index in start..<end {
        sum += a[index] * b[index + lag]
        n += 1
    }
    if n == 0 { return 0 }
    return sum / Float(n)
}

private func correlationPeakLag(_ a: [Float], _ b: [Float], search: Int) -> Int {
    var bestLag = 0
    var best = -Float.greatestFiniteMagnitude
    for lag in -search...search {
        let value = correlation(a, b, lag: lag)
        if value > best {
            best = value
            bestLag = lag
        }
    }
    return bestLag
}
