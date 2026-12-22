import Foundation
import Testing
@testable import PodProducerKit
@testable import RecordCore

private func scratchFolder(_ label: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func wavHeader(_ url: URL) throws -> (channels: UInt16, rate: UInt32, byteRate: UInt32, blockAlign: UInt16, bits: UInt16, dataBytes: UInt32) {
    let data = try Data(contentsOf: url)
    #expect(data.count >= 44)
    func u16(_ o: Int) -> UInt16 { UInt16(data[o]) | (UInt16(data[o + 1]) << 8) }
    func u32(_ o: Int) -> UInt32 {
        UInt32(data[o]) | (UInt32(data[o + 1]) << 8) | (UInt32(data[o + 2]) << 16) | (UInt32(data[o + 3]) << 24)
    }
    return (u16(22), u32(24), u32(28), u16(32), u16(34), u32(40))
}

private func writeLegacy16BitWAV(url: URL, sampleRate: Double, samples: [Float]) throws {
    try WAVIO.write(
        url: url,
        buffer: WAVIO.Buffer(sampleRate: sampleRate, channelCount: 1, samples: samples),
        bitsPerSample: 16
    )
}

@Test func recordWriterScratchCapacityIsAMultipleOfThree() {
    #expect(RecordWAVWriter.scratchCapacity % 3 == 0)
    #expect(RecordWAVWriter.scratchCapacity == 131_070)
    #expect(RecordWAVWriter.bytesPerSample == 3)
}

@Test func recordWriterQuantizeHitsTwentyFourBitRails() {
    #expect(RecordWAVWriter.quantize(1) == 8_388_607)
    #expect(RecordWAVWriter.quantize(2) == 8_388_607)
    #expect(RecordWAVWriter.quantize(-1) == -8_388_608)
    #expect(RecordWAVWriter.quantize(-2) == -8_388_608)
    #expect(RecordWAVWriter.quantize(0) == 0)
}

@Test func recordWriterWritesTwentyFourBitHeaderAndRoundTrips() throws {
    let folder = try scratchFolder("wav24-header")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("take.wav")
    let writer = try RecordWAVWriter(url: url, sampleRate: 48_000)
    let samples: [Float] = [0, 0.5, -0.5, 1, -1, 0.25]
    samples.withUnsafeBufferPointer { buf in
        writer.append(samples: buf.baseAddress!, frames: buf.count)
    }
    writer.appendZeros(4)
    writer.finalize()

    let header = try wavHeader(url)
    #expect(header.channels == 1)
    #expect(header.rate == 48_000)
    #expect(header.bits == 24)
    #expect(header.blockAlign == 3)
    #expect(header.byteRate == 48_000 * 3)
    #expect(header.dataBytes == UInt32((samples.count + 4) * 3))
    #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int == 44 + Int(header.dataBytes))

    let loaded = try WAVIO.load(url: url)
    #expect(loaded.sampleRate == 48_000)
    #expect(loaded.channelCount == 1)
    #expect(loaded.frameCount == samples.count + 4)
    let tolerance: Float = 1.5 / 8_388_608
    for i in samples.indices {
        #expect(abs(loaded.samples[i] - max(-1, min(1, samples[i]))) < tolerance)
    }
    for i in samples.count..<(samples.count + 4) {
        #expect(loaded.samples[i] == 0)
    }
}

@Test func recordWriterWrapsScratchWithoutStrayBytes() throws {
    let folder = try scratchFolder("wav24-scratch")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("long.wav")
    let writer = try RecordWAVWriter(url: url, sampleRate: 44_100)
    let frames = (RecordWAVWriter.scratchCapacity / 3) + 50
    let samples = [Float](repeating: 0.1, count: frames)
    samples.withUnsafeBufferPointer { buf in
        writer.append(samples: buf.baseAddress!, frames: buf.count)
    }
    writer.finalize()
    let header = try wavHeader(url)
    #expect(header.bits == 24)
    #expect(header.dataBytes == UInt32(frames * 3))
    #expect(try WAVIO.load(url: url).frameCount == frames)
}

@Test func wavioStillLoadsLegacySixteenBitFiles() throws {
    let folder = try scratchFolder("wav16-compat")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("legacy.wav")
    let samples: [Float] = [0, 0.25, -0.25, 0.5]
    try writeLegacy16BitWAV(url: url, sampleRate: 44_100, samples: samples)
    let header = try wavHeader(url)
    #expect(header.bits == 16)
    #expect(header.blockAlign == 2)
    let loaded = try WAVIO.load(url: url)
    #expect(loaded.sampleRate == 44_100)
    #expect(loaded.frameCount == samples.count)
    for i in samples.indices {
        #expect(abs(loaded.samples[i] - samples[i]) < 0.001)
    }
}

@Test func workingTakeFallbackWritesTwentyFourBit() throws {
    let folder = try scratchFolder("wav24-fallback")
    defer { try? FileManager.default.removeItem(at: folder) }
    let engine = MixerEngine()
    let take = Array(repeating: Float(0.2), count: 32)
    engine.stageWorkingTakesForTest(
        buffers: [take],
        speakerNumbers: [1],
        sampleRate: 48_000,
        recordedFiles: [:],
        priorSaves: 0
    )
    let written = try engine.writeWorkingTakes(to: folder, channelNames: ["Terry"])
    let url = try #require(written[0])
    let header = try wavHeader(url)
    #expect(header.bits == 24)
    #expect(header.blockAlign == 3)
    #expect(header.byteRate == 48_000 * 3)
    #expect(try WAVIO.load(url: url).frameCount == take.count)
}

@Test @MainActor func freshSessionFollowsInterfaceRateOrFortyEightKilohertz() {
    let session = MixerSession()
    session.newRecordSession()
    let expected = MixerInputDevices.nominalSampleRate(uid: session.selectedInputUID, in: session.inputDevices) ?? 48_000
    #expect(abs(session.sampleRate - expected) < 0.5)
}

@Test @MainActor func existingFileSessionKeepsThatFilesSampleRate() throws {
    let folder = try scratchFolder("wav-rate-file")
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("host.wav")
    try writeLegacy16BitWAV(
        url: url,
        sampleRate: 44_100,
        samples: Array(repeating: 0.1, count: 4_410)
    )
    let session = MixerSession()
    session.importAudioFiles([url], append: false)
    #expect(abs(session.sampleRate - 44_100) < 0.5)
    session.adoptInterfaceSampleRateIfEmpty()
    #expect(abs(session.sampleRate - 44_100) < 0.5)
}
