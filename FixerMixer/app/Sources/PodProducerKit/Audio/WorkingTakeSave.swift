import Foundation

/// File names and which samples to keep when a take stops.
/// A channel that recorded writes only the audio captured on that take.
/// A first save with no separate take still writes each non-empty strip.
/// Earlier files in the folder are left alone.
enum WorkingTakeSave {
    struct Request {
        var index: Int
        var speakerNumber: Int
        var channelName: String
        /// Strip audio after this take has been spliced in.
        var buffer: [Float]
        /// Samples captured during this take. Nil when the channel did not record.
        var recorded: [Float]?
    }

    struct File {
        var index: Int
        var baseName: String
        var samples: [Float]
    }

    /// Blank, `SPK n`, `Speaker n`, and `Speaker_n` stay `Speaker_n`. Any other name is made safe.
    static func baseName(channelName: String, speakerNumber: Int) -> String {
        let trimmed = channelName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || isDefaultSpeakerName(trimmed, speakerNumber: speakerNumber) {
            return "Speaker_\(speakerNumber)"
        }
        let safe = ChannelStripState.sanitizeFilenameComponent(trimmed)
        if safe.isEmpty || isDefaultSpeakerName(safe, speakerNumber: speakerNumber) {
            return "Speaker_\(speakerNumber)"
        }
        return safe
    }

    static func isDefaultSpeakerName(_ name: String, speakerNumber: Int) -> Bool {
        let folded = name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let compact = folded.unicodeScalars.filter { scalar in
            scalar != "_" && CharacterSet.whitespacesAndNewlines.contains(scalar) == false
        }
        let text = String(String.UnicodeScalarView(compact))
        let n = String(speakerNumber)
        return text == "spk\(n)" || text == "speaker\(n)"
    }

    /// `Terry`, then `Terry 2`, `Terry 3`, … using names already stored in `used` (case-insensitive).
    static func allocate(_ base: String, used: inout Set<String>) -> String {
        var suffix: Int?
        for _ in 0..<9_000 {
            let candidate = suffix.map { "\(base) \($0)" } ?? base
            let key = fold(candidate)
            if used.contains(key) == false {
                used.insert(key)
                return candidate
            }
            suffix = (suffix ?? 1) + 1
        }
        let fallback = "\(base) \(used.count + 2)"
        used.insert(fold(fallback))
        return fallback
    }

    static func fold(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .precomposedStringWithCanonicalMapping
    }

    /// WAV stems already in `folder`. `Speaker_N.recording.wav` is the crash-recovery file, not a take name.
    static func occupiedBases(in folder: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var used = Set<String>()
        for name in names {
            let lower = name.lowercased()
            guard lower.hasSuffix(".wav"), lower.hasSuffix(".recording.wav") == false else { continue }
            let stem = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
            if stem.isEmpty == false {
                used.insert(fold(stem))
            }
        }
        return used
    }

    /// When `recorded` is present, that take is the file — including the first save after a project
    /// is opened again. A first save with no recorded samples writes the non-empty buffer.
    /// A later save skips channels that did not record.
    static func files(requests: [Request], laterTake: Bool, occupied: Set<String>) -> [File] {
        var used = occupied
        var out: [File] = []
        let anyRecorded = requests.contains { $0.recorded?.isEmpty == false }
        for request in requests {
            let samples: [Float]
            if let recorded = request.recorded {
                guard recorded.isEmpty == false else { continue }
                samples = recorded
            } else if laterTake || anyRecorded {
                continue
            } else {
                guard request.buffer.isEmpty == false else { continue }
                samples = request.buffer
            }
            let base = baseName(channelName: request.channelName, speakerNumber: request.speakerNumber)
            let unique = allocate(base, used: &used)
            out.append(File(index: request.index, baseName: unique, samples: samples))
        }
        return out
    }

    /// Splices takes in saved order. A later punch overwrites from its `startFrame`.
    /// A start past the audio already placed leaves silence in the gap.
    static func reconstruct(takes: [(startFrame: Int, samples: [Float])]) -> [Float] {
        var merged: [Float] = []
        for take in takes {
            merged = splice(old: merged, punch: take.startFrame, take: take.samples)
        }
        return merged
    }

    /// Same splice the track uses: audio before the punch stays, then the take, then whatever followed it.
    static func splice(old: [Float], punch: Int, take: [Float]) -> [Float] {
        let punch = max(0, punch)
        var merged: [Float] = []
        merged.reserveCapacity(max(old.count, punch + take.count))
        let prefix = min(punch, old.count)
        if prefix > 0 {
            merged.append(contentsOf: old[..<prefix])
        }
        if punch > prefix {
            merged.append(contentsOf: repeatElement(Float(0), count: punch - prefix))
        }
        merged.append(contentsOf: take)
        let resume = punch + take.count
        if old.count > resume {
            merged.append(contentsOf: old[resume...])
        }
        return merged
    }
}
