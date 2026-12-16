import AVFoundation
import Foundation
import RNNoise

public enum NoiseReductionError: Error, LocalizedError, Equatable {
    case createFailed
    case cancelled
    case resampleFailed(String)

    public var errorDescription: String? {
        switch self {
        case .createFailed:
            return "Noise reduction could not start."
        case .cancelled:
            return "Noise reduction was cancelled."
        case .resampleFailed(let detail):
            return "Noise reduction could not resample the track. \(detail)"
        }
    }
}

/// RNNoise 0.2 cleaner. Samples in and out are linear floats around −1…1.
/// The library itself wants 48 kHz mono floats in 16-bit scale.
public enum NoiseReduction: Sendable {
    public static let modelRate: Double = 48_000
    public static let frameSize = 480
    /// RNNoise synthesizes the previous frame (`delayed_X`) through a 960-point
    /// window and overlap-adds the first half. That is two frames, 960 samples
    /// at 48 kHz. The cleaner drops that many samples after flushing the same
    /// number of zeros, so the cleaned copy lines up with the original.
    public static let delaySamples = 960
    public static let pcmScale: Float = 32_768

    public static func clean(
        samples: [Float],
        sampleRate: Double,
        progress: ((Double) -> Void)? = nil,
        isCancelled: () -> Bool = { false }
    ) throws -> [Float] {
        if samples.isEmpty { return [] }
        if abs(sampleRate - modelRate) < 0.5 {
            return try cleanAtModelRate(samples, progress: progress, isCancelled: isCancelled)
        }
        progress?(0)
        let up = try resample(samples, from: sampleRate, to: modelRate, isCancelled: isCancelled)
        let cleaned = try cleanAtModelRate(up, progress: { fraction in
            progress?(0.08 + 0.84 * fraction)
        }, isCancelled: isCancelled)
        let down = try resample(cleaned, from: modelRate, to: sampleRate, isCancelled: isCancelled)
        progress?(1)
        return fit(down, count: samples.count)
    }

    /// 48 kHz path. Output length equals input length.
    static func cleanAtModelRate(
        _ input: [Float],
        progress: ((Double) -> Void)? = nil,
        isCancelled: () -> Bool = { false }
    ) throws -> [Float] {
        if input.isEmpty { return [] }
        guard let state = rnnoise_create(nil) else { throw NoiseReductionError.createFailed }
        defer { rnnoise_destroy(state) }
        let frame = Int(rnnoise_get_frame_size())
        if frame != frameSize { throw NoiseReductionError.createFailed }

        var padded = input
        let remainder = padded.count % frame
        if remainder != 0 {
            padded.append(contentsOf: repeatElement(0, count: frame - remainder))
        }
        padded.append(contentsOf: repeatElement(0, count: delaySamples))

        var rendered = [Float](repeating: 0, count: padded.count)
        var frameIn = [Float](repeating: 0, count: frame)
        var frameOut = [Float](repeating: 0, count: frame)
        let frames = padded.count / frame
        for index in 0..<frames {
            if isCancelled() { throw NoiseReductionError.cancelled }
            let base = index * frame
            for i in 0..<frame {
                frameIn[i] = padded[base + i] * pcmScale
            }
            let vad = frameIn.withUnsafeMutableBufferPointer { inn -> Float in
                frameOut.withUnsafeMutableBufferPointer { out in
                    rnnoise_process_frame(state, out.baseAddress, inn.baseAddress)
                }
            }
            _ = vad
            for i in 0..<frame {
                rendered[base + i] = frameOut[i] / pcmScale
            }
            if index % 25 == 0 || index + 1 == frames {
                progress?(Double(index + 1) / Double(frames))
            }
        }
        let aligned = rendered.dropFirst(min(delaySamples, rendered.count))
        return fit(Array(aligned), count: input.count)
    }

    static func fit(_ samples: [Float], count: Int) -> [Float] {
        if count <= 0 { return [] }
        if samples.count == count { return samples }
        if samples.count > count { return Array(samples.prefix(count)) }
        var out = samples
        out.reserveCapacity(count)
        out.append(contentsOf: repeatElement(0, count: count - samples.count))
        return out
    }

    /// Converts sample rate and removes the converter's leading delay so a
    /// band-limited signal stays on the same samples as the input timeline.
    static func resample(
        _ input: [Float],
        from inRate: Double,
        to outRate: Double,
        isCancelled: () -> Bool = { false }
    ) throws -> [Float] {
        if input.isEmpty { return [] }
        if abs(inRate - outRate) < 0.01 { return input }
        let expected = Int((Double(input.count) * outRate / inRate).rounded())
        let raw = try convert(input, from: inRate, to: outRate, endOfStream: true, isCancelled: isCancelled)
        let delay = try converterDelay(from: inRate, to: outRate)
        return fit(shift(raw, by: delay), count: max(0, expected))
    }

    private static let delayLock = NSLock()
    nonisolated(unsafe) private static var delayCache: [String: Int] = [:]

    private static func converterDelay(from inRate: Double, to outRate: Double) throws -> Int {
        let key = "\(Int(inRate.rounded()))-\(Int(outRate.rounded()))"
        delayLock.lock()
        if let cached = delayCache[key] {
            delayLock.unlock()
            return cached
        }
        delayLock.unlock()

        let marker = 512
        let length = 4096
        var impulse = [Float](repeating: 0, count: length)
        impulse[marker] = 1
        let converted = try convert(impulse, from: inRate, to: outRate, endOfStream: true, isCancelled: { false })
        let expected = Int((Double(marker) * outRate / inRate).rounded())
        var peak = 0
        var best: Float = 0
        for index in converted.indices {
            let magnitude = abs(converted[index])
            if magnitude > best {
                best = magnitude
                peak = index
            }
        }
        let delay = best > 1e-4 ? peak - expected : 0
        let clamped = max(-8192, min(8192, delay))
        delayLock.lock()
        delayCache[key] = clamped
        delayLock.unlock()
        return clamped
    }

    private static func shift(_ samples: [Float], by delay: Int) -> [Float] {
        if delay == 0 { return samples }
        if delay > 0 {
            if delay >= samples.count { return [] }
            return Array(samples.dropFirst(delay))
        }
        var out = [Float](repeating: 0, count: -delay)
        out.append(contentsOf: samples)
        return out
    }

    private static func convert(
        _ input: [Float],
        from inRate: Double,
        to outRate: Double,
        endOfStream: Bool,
        isCancelled: () -> Bool
    ) throws -> [Float] {
        guard let inFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: inRate,
            channels: 1,
            interleaved: false
        ), let outFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: outRate,
            channels: 1,
            interleaved: false
        ), let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw NoiseReductionError.resampleFailed("Could not open a converter.")
        }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        // `.normal` treats the start as silence and does not add output latency.
        // `.none` would leave the converter's filter delay in the cleaned copy.
        converter.primeMethod = .normal

        let chunk = 16_384
        var output: [Float] = []
        output.reserveCapacity(Int((Double(input.count) * outRate / inRate).rounded()) + 64)
        var offset = 0
        while offset < input.count {
            if isCancelled() { throw NoiseReductionError.cancelled }
            let count = min(chunk, input.count - offset)
            let last = endOfStream && offset + count >= input.count
            let piece = try convertChunk(
                Array(input[offset..<(offset + count)]),
                converter: converter,
                inFormat: inFormat,
                outFormat: outFormat,
                inRate: inRate,
                outRate: outRate,
                endOfStream: last
            )
            output.append(contentsOf: piece)
            offset += count
        }
        return output
    }

    private static func convertChunk(
        _ input: [Float],
        converter: AVAudioConverter,
        inFormat: AVAudioFormat,
        outFormat: AVAudioFormat,
        inRate: Double,
        outRate: Double,
        endOfStream: Bool
    ) throws -> [Float] {
        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(input.count)) else {
            throw NoiseReductionError.resampleFailed("Could not allocate an input buffer.")
        }
        inBuffer.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress, let dest = inBuffer.floatChannelData?[0] else { return }
            dest.update(from: base, count: input.count)
        }
        let capacity = AVAudioFrameCount(Int((Double(input.count) * outRate / inRate).rounded()) + 8192)
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: max(capacity, 64)) else {
            throw NoiseReductionError.resampleFailed("Could not allocate an output buffer.")
        }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if fed {
                outStatus.pointee = endOfStream ? .endOfStream : .noDataNow
                return nil
            }
            fed = true
            outStatus.pointee = .haveData
            return inBuffer
        }
        if let error {
            throw NoiseReductionError.resampleFailed(error.localizedDescription)
        }
        if status == .error {
            throw NoiseReductionError.resampleFailed("The converter failed.")
        }
        let frames = Int(outBuffer.frameLength)
        guard frames > 0, let data = outBuffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: frames))
    }
}
