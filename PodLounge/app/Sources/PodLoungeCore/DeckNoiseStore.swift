import CryptoKit
import Foundation

/// Source identity for a cleaned copy. Size and modification time, as stored
/// when the copy was written. A new recording changes one of them.
/// `algorithmVersion` is missing on copies written before timeline alignment
/// was checked; those decode as 0 and are rebuilt.
public struct DeckNoiseFingerprint: Codable, Equatable, Sendable {
    public static let currentAlgorithmVersion = 2

    public var sourceBytes: Int64
    public var sourceModifiedMilliseconds: Int64
    public var frames: Int
    public var sampleRate: Double
    public var algorithmVersion: Int
    /// Stable description of take start frames. Empty on older sidecars.
    public var timelineKey: String

    public init(
        sourceBytes: Int64,
        sourceModifiedMilliseconds: Int64,
        frames: Int,
        sampleRate: Double,
        algorithmVersion: Int = DeckNoiseFingerprint.currentAlgorithmVersion,
        timelineKey: String = ""
    ) {
        self.sourceBytes = sourceBytes
        self.sourceModifiedMilliseconds = sourceModifiedMilliseconds
        self.frames = frames
        self.sampleRate = sampleRate
        self.algorithmVersion = algorithmVersion
        self.timelineKey = timelineKey
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceBytes = try container.decode(Int64.self, forKey: .sourceBytes)
        sourceModifiedMilliseconds = try container.decode(Int64.self, forKey: .sourceModifiedMilliseconds)
        frames = try container.decode(Int.self, forKey: .frames)
        sampleRate = try container.decode(Double.self, forKey: .sampleRate)
        algorithmVersion = try container.decodeIfPresent(Int.self, forKey: .algorithmVersion) ?? 0
        timelineKey = try container.decodeIfPresent(String.self, forKey: .timelineKey) ?? ""
    }

    public static func source(of url: URL) -> (bytes: Int64, modifiedMilliseconds: Int64)? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = attrs[.size] as? NSNumber,
              let date = attrs[.modificationDate] as? Date else { return nil }
        let ms = Int64((date.timeIntervalSince1970 * 1000).rounded())
        return (bytes.int64Value, ms)
    }

    public func matchesSource(bytes: Int64, modifiedMilliseconds: Int64) -> Bool {
        algorithmVersion == Self.currentAlgorithmVersion
            && sourceBytes == bytes
            && sourceModifiedMilliseconds == modifiedMilliseconds
            && frames > 0
            && sampleRate > 0
    }

    /// A cached copy is usable only when it was made by the current cleaner,
    /// at this session rate, for this timeline length and take placement.
    public func matches(
        bytes: Int64,
        modifiedMilliseconds: Int64,
        sampleRate: Double,
        frames: Int,
        timelineKey: String
    ) -> Bool {
        algorithmVersion == Self.currentAlgorithmVersion
            && sourceBytes == bytes
            && sourceModifiedMilliseconds == modifiedMilliseconds
            && self.frames == frames
            && frames > 0
            && abs(self.sampleRate - sampleRate) < 0.5
            && sampleRate > 0
            && self.timelineKey == timelineKey
    }
}

/// Cleaned mono copies live in the project package, next to the other
/// workspace files. The original recording is never written.
public enum DeckNoiseStore {
    public static func directory(projectRoot: URL) -> URL {
        projectRoot.appendingPathComponent("workspaces/decks-nr", isDirectory: true)
    }

    public static func cacheKey(assetID: String?, fileURL: URL?) -> String? {
        if let assetID {
            let trimmed = assetID.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty == false {
                return "asset-" + sanitize(trimmed)
            }
        }
        guard let fileURL else { return nil }
        let path = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        let digest = SHA256.hash(data: Data(path.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "file-" + sanitize(fileURL.lastPathComponent) + "-" + hex
    }

    public static func finalURL(projectRoot: URL, key: String) -> URL {
        directory(projectRoot: projectRoot).appendingPathComponent(key + ".wav")
    }

    public static func partialURL(projectRoot: URL, key: String) -> URL {
        directory(projectRoot: projectRoot).appendingPathComponent(key + ".partial.wav")
    }

    public static func sidecarURL(projectRoot: URL, key: String) -> URL {
        directory(projectRoot: projectRoot).appendingPathComponent(key + ".json")
    }

    public static func savedFingerprint(projectRoot: URL, key: String) -> DeckNoiseFingerprint? {
        let url = sidecarURL(projectRoot: projectRoot, key: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DeckNoiseFingerprint.self, from: data)
    }

    public static func readCleaned(projectRoot: URL, key: String) throws -> [Float] {
        try readCleanedFile(projectRoot: projectRoot, key: key).samples
    }

    public static func readCleanedFile(projectRoot: URL, key: String) throws -> (samples: [Float], sampleRate: Double) {
        try DeckNoiseFile.readMono(finalURL(projectRoot: projectRoot, key: key))
    }

    /// Writes the cleaned samples to a partial file, then moves them into place
    /// only after the sidecar is written. A cancelled clean leaves no partial.
    public static func commit(
        samples: [Float],
        sampleRate: Double,
        fingerprint: DeckNoiseFingerprint,
        projectRoot: URL,
        key: String
    ) throws {
        let folder = directory(projectRoot: projectRoot)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = partialURL(projectRoot: projectRoot, key: key)
        let final = finalURL(projectRoot: projectRoot, key: key)
        let sidecar = sidecarURL(projectRoot: projectRoot, key: key)
        if FileManager.default.fileExists(atPath: partial.path) {
            try? FileManager.default.removeItem(at: partial)
        }
        try DeckNoiseFile.writeMono(samples, sampleRate: sampleRate, to: partial)
        let encoded = try JSONEncoder().encode(fingerprint)
        let sidecarPartial = sidecar.appendingPathExtension("partial")
        try encoded.write(to: sidecarPartial, options: .atomic)
        if FileManager.default.fileExists(atPath: final.path) {
            try FileManager.default.removeItem(at: final)
        }
        try FileManager.default.moveItem(at: partial, to: final)
        if FileManager.default.fileExists(atPath: sidecar.path) {
            try FileManager.default.removeItem(at: sidecar)
        }
        try FileManager.default.moveItem(at: sidecarPartial, to: sidecar)
    }

    public static func deletePartial(projectRoot: URL, key: String) {
        let partial = partialURL(projectRoot: projectRoot, key: key)
        if FileManager.default.fileExists(atPath: partial.path) {
            try? FileManager.default.removeItem(at: partial)
        }
        let sidecarPartial = sidecarURL(projectRoot: projectRoot, key: key).appendingPathExtension("partial")
        if FileManager.default.fileExists(atPath: sidecarPartial.path) {
            try? FileManager.default.removeItem(at: sidecarPartial)
        }
    }

    public static func deleteAllPartials(projectRoot: URL?) {
        guard let projectRoot else { return }
        let folder = directory(projectRoot: projectRoot)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasSuffix(".partial.wav") || name.hasSuffix(".json.partial") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func sanitize(_ raw: String) -> String {
        let mapped = raw.map { character -> Character in
            if character.isLetter || character.isNumber || character == "-" || character == "_" {
                return character
            }
            return "_"
        }
        let text = String(mapped)
        if text.isEmpty { return "track" }
        if text.count > 80 { return String(text.prefix(80)) }
        return text
    }
}

public enum DeckNoiseFile {
    /// IEEE-float mono WAV. The frame count matches the buffer exactly.
    public static func writeMono(_ samples: [Float], sampleRate: Double, to url: URL) throws {
        let dataBytes = samples.count * MemoryLayout<Float>.size
        guard dataBytes <= Int(UInt32.max) - 36 else {
            throw NoiseReductionError.resampleFailed("The cleaned track is too long to store as a WAV file.")
        }
        var header = Data()
        func append(_ text: String) { header.append(contentsOf: text.utf8) }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            header.append(Data(bytes: &little, count: 2))
        }
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            header.append(Data(bytes: &little, count: 4))
        }
        let rate = UInt32(sampleRate.rounded())
        append("RIFF")
        append32(UInt32(36 + dataBytes))
        append("WAVE")
        append("fmt ")
        append32(16)
        append16(3)
        append16(1)
        append32(rate)
        append32(rate * 4)
        append16(4)
        append16(32)
        append("data")
        append32(UInt32(dataBytes))
        FileManager.default.createFile(atPath: url.path, contents: header)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let chunk = 48_000
        var offset = 0
        while offset < samples.count {
            let count = min(chunk, samples.count - offset)
            try samples.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                let start = base.advanced(by: offset * MemoryLayout<Float>.size)
                try handle.write(contentsOf: Data(bytes: start, count: count * MemoryLayout<Float>.size))
            }
            offset += count
        }
    }

    public static func readMono(_ url: URL) throws -> (samples: [Float], sampleRate: Double) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count >= 44 else {
            throw NoiseReductionError.resampleFailed("The cleaned track is not a WAV file.")
        }
        return try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                throw NoiseReductionError.resampleFailed("The cleaned track is empty.")
            }
            func u16(_ offset: Int) -> UInt16 {
                UInt16(base[offset]) | (UInt16(base[offset + 1]) << 8)
            }
            func u32(_ offset: Int) -> UInt32 {
                UInt32(base[offset])
                    | (UInt32(base[offset + 1]) << 8)
                    | (UInt32(base[offset + 2]) << 16)
                    | (UInt32(base[offset + 3]) << 24)
            }
            guard String(bytes: raw[0..<4], encoding: .ascii) == "RIFF",
                  String(bytes: raw[8..<12], encoding: .ascii) == "WAVE" else {
                throw NoiseReductionError.resampleFailed("The cleaned track is not a WAV file.")
            }
            var offset = 12
            var format = 0
            var channels = 0
            var rate = 0
            var bits = 0
            var pcm: Data?
            while offset + 8 <= data.count {
                let chunkID = String(bytes: raw[offset..<(offset + 4)], encoding: .ascii) ?? ""
                let chunkSize = Int(u32(offset + 4))
                let next = offset + 8 + chunkSize + (chunkSize & 1)
                if chunkID == "fmt ", chunkSize >= 16 {
                    format = Int(u16(offset + 8))
                    channels = Int(u16(offset + 10))
                    rate = Int(u32(offset + 12))
                    bits = Int(u16(offset + 22))
                } else if chunkID == "data" {
                    let start = offset + 8
                    let end = min(data.count, start + chunkSize)
                    pcm = data.subdata(in: start..<end)
                }
                offset = next
            }
            guard format == 3, bits == 32, channels >= 1, let pcm else {
                throw NoiseReductionError.resampleFailed("The cleaned track is not a float WAV file.")
            }
            let floats = pcm.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            if channels == 1 {
                return (floats, Double(rate))
            }
            let frames = floats.count / channels
            var mono = [Float](repeating: 0, count: frames)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels {
                    sum += floats[frame * channels + channel]
                }
                mono[frame] = sum / Float(channels)
            }
            return (mono, Double(rate))
        }
    }
}
