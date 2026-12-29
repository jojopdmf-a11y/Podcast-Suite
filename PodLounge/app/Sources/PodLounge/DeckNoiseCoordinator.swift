import Foundation
import PodLoungeCore
import PodProducerKit

/// Cleans mono voice tracks into the open `.podlounge` package.
/// Playback keeps the original until the copy is ready, then the mixer crossfades.
@MainActor
final class DeckNoiseCoordinator {
    private struct Job {
        var token: UUID
        var task: Task<Void, Never>
        var progress: Double
        /// Last known id of the strip that started the job. Nil once that strip is gone.
        var voiceID: Int?
    }

    /// One strip as last seen. Removing a strip renumbers the ids after it.
    private struct StripSlot: Equatable {
        var id: Int
        var key: String?
    }

    private var jobs: [String: Job] = [:]
    private var applied: [Int: DeckNoiseFingerprint] = [:]
    private var layout: [StripSlot] = []
    private var failures: [String: String] = [:]

    func sync(model: ProducerLoungeModel, projectRoot: URL?) {
        guard let projectRoot else {
            projectClosing(projectRoot: nil)
            return
        }
        let voices = model.deckNoiseVoices().filter { $0.isStereo == false }
        followStrips(voices)
        let present = Set(voices.compactMap { DeckNoiseStore.cacheKey(assetID: $0.assetID, fileURL: $0.fileURL) })
        for key in jobs.keys where present.contains(key) == false {
            cancel(key: key, projectRoot: projectRoot)
        }
        var progress: [Int: Double] = [:]
        for voice in voices {
            guard let key = DeckNoiseStore.cacheKey(assetID: voice.assetID, fileURL: voice.fileURL),
                  let fileURL = voice.fileURL,
                  let source = DeckNoiseFingerprint.source(of: fileURL) else {
                if voice.enabled { model.clearDeckNoise(id: voice.id) }
                continue
            }
            let saved = DeckNoiseStore.savedFingerprint(projectRoot: projectRoot, key: key)
            let rate = model.deckNoiseSampleRate()
            let frames = voice.frameCount > 0 ? voice.frameCount : model.deckNoiseFrameCount(id: voice.id)
            let ready = saved?.matches(
                bytes: source.bytes,
                modifiedMilliseconds: source.modifiedMilliseconds,
                sampleRate: rate,
                frames: frames,
                timelineKey: voice.timelineKey
            ) == true
            if voice.enabled, ready {
                // `engine.load` (append, restore, re-import) clears the cleaned
                // playback buffer. The fingerprint cache can still match, so a
                // matching `applied` entry is not enough: reinstall whenever the
                // mixer no longer holds that copy.
                if applied[voice.id] != saved || model.deckNoiseIsInstalled(id: voice.id) == false {
                    let installed = installCached(model: model, voice: voice, projectRoot: projectRoot, key: key, fingerprint: saved)
                    if installed == false {
                        start(
                            model: model,
                            voice: voice,
                            projectRoot: projectRoot,
                            key: key,
                            sourceBytes: source.bytes,
                            sourceModified: source.modifiedMilliseconds
                        )
                    }
                }
                failures[key] = nil
            } else if voice.enabled {
                if applied[voice.id] != nil {
                    model.clearDeckNoise(id: voice.id)
                    applied[voice.id] = nil
                }
                if failures[key] == nil {
                    start(
                        model: model,
                        voice: voice,
                        projectRoot: projectRoot,
                        key: key,
                        sourceBytes: source.bytes,
                        sourceModified: source.modifiedMilliseconds
                    )
                }
                if let job = jobs[key] {
                    progress[voice.id] = job.progress
                }
            } else if ready == false, jobs[key] == nil {
                applied[voice.id] = nil
            }
            if voice.enabled == false {
                failures[key] = nil
                model.setDeckNoiseProgress(id: voice.id, fraction: nil)
            }
        }
        for voice in voices where voice.enabled {
            if let fraction = progress[voice.id] {
                model.setDeckNoiseProgress(id: voice.id, fraction: fraction)
            } else if jobs[DeckNoiseStore.cacheKey(assetID: voice.assetID, fileURL: voice.fileURL) ?? ""] == nil {
                model.setDeckNoiseProgress(id: voice.id, fraction: nil)
            }
        }
    }

    func waitForExport(
        model: ProducerLoungeModel,
        projectRoot: URL?,
        report: @escaping @MainActor (Double, String) -> Void
    ) async throws {
        guard let projectRoot else { return }
        sync(model: model, projectRoot: projectRoot)
        while jobs.isEmpty == false {
            let values = jobs.values.map(\.progress)
            let fraction = values.isEmpty ? 1 : values.reduce(0, +) / Double(values.count)
            let count = jobs.count
            report(fraction, count == 1 ? "Cleaning noise…" : "Cleaning noise on \(count) tracks…")
            try await Task.sleep(nanoseconds: 80_000_000)
            try Task.checkCancellation()
        }
        let voices = model.deckNoiseVoices().filter { $0.enabled && $0.isStereo == false }
        for voice in voices {
            guard let fileURL = voice.fileURL,
                  let key = DeckNoiseStore.cacheKey(assetID: voice.assetID, fileURL: fileURL),
                  let source = DeckNoiseFingerprint.source(of: fileURL) else { continue }
            if let message = failures[key] {
                throw NoiseReductionError.resampleFailed(message)
            }
            let frames = voice.frameCount > 0 ? voice.frameCount : model.deckNoiseFrameCount(id: voice.id)
            guard let saved = DeckNoiseStore.savedFingerprint(projectRoot: projectRoot, key: key),
                  saved.matches(
                    bytes: source.bytes,
                    modifiedMilliseconds: source.modifiedMilliseconds,
                    sampleRate: model.deckNoiseSampleRate(),
                    frames: frames,
                    timelineKey: voice.timelineKey
                  ) else {
                throw NoiseReductionError.resampleFailed("A voice track is still waiting for noise reduction.")
            }
        }
        report(1, "Cleaning noise…")
    }

    /// Test seam. Lets a test wait for running jobs to finish without syncing again.
    func runningJobsForTest() -> [Task<Void, Never>] {
        jobs.values.map(\.task)
    }

    func projectClosing(projectRoot: URL?) {
        for key in Array(jobs.keys) {
            jobs[key]?.task.cancel()
        }
        jobs.removeAll()
        applied.removeAll()
        layout.removeAll()
        DeckNoiseStore.deleteAllPartials(projectRoot: projectRoot)
    }

    /// Moves `applied` and each job's remembered id along with its strip, matched by cache key.
    private func followStrips(_ voices: [DeckNoiseVoice]) {
        let next = voices.map {
            StripSlot(id: $0.id, key: DeckNoiseStore.cacheKey(assetID: $0.assetID, fileURL: $0.fileURL))
        }
        guard next != layout else { return }
        var open: [String: [Int]] = [:]
        for slot in next {
            if let key = slot.key { open[key, default: []].append(slot.id) }
        }
        var moved: [Int: Int] = [:]
        for slot in layout {
            if let key = slot.key, let id = open[key]?.first {
                open[key]?.removeFirst()
                moved[slot.id] = id
            }
        }
        // A strip whose own source changed in place (a new or retargeted take) keeps its record.
        var taken = Set(moved.values)
        let free = Set(next.map(\.id))
        for slot in layout where moved[slot.id] == nil && free.contains(slot.id) && taken.contains(slot.id) == false {
            moved[slot.id] = slot.id
            taken.insert(slot.id)
        }
        var remapped: [Int: DeckNoiseFingerprint] = [:]
        for (id, fingerprint) in applied {
            if let target = moved[id] { remapped[target] = fingerprint }
        }
        applied = remapped
        for key in Array(jobs.keys) {
            let target = jobs[key]?.voiceID.flatMap { moved[$0] }
            jobs[key]?.voiceID = target
        }
        layout = next
    }

    /// Current id of the strip a job belongs to, or nil when no strip has its cache key.
    private func currentVoiceID(key: String, timelineKey: String, model: ProducerLoungeModel) -> Int? {
        let voices = model.deckNoiseVoices().filter { $0.isStereo == false }
        followStrips(voices)
        let candidates = voices.filter { DeckNoiseStore.cacheKey(assetID: $0.assetID, fileURL: $0.fileURL) == key }
        if let id = jobs[key]?.voiceID, candidates.contains(where: { $0.id == id }) {
            return id
        }
        return (candidates.first { $0.timelineKey == timelineKey } ?? candidates.first)?.id
    }

    @discardableResult
    private func installCached(
        model: ProducerLoungeModel,
        voice: DeckNoiseVoice,
        projectRoot: URL,
        key: String,
        fingerprint: DeckNoiseFingerprint?
    ) -> Bool {
        guard let fingerprint else { return false }
        do {
            let file = try DeckNoiseStore.readCleanedFile(projectRoot: projectRoot, key: key)
            guard file.samples.isEmpty == false else { return false }
            let rate = model.deckNoiseSampleRate()
            guard abs(file.sampleRate - rate) < 0.5, file.samples.count == fingerprint.frames else { return false }
            model.installDeckNoise(id: voice.id, samples: file.samples)
            applied[voice.id] = fingerprint
            model.setDeckNoiseProgress(id: voice.id, fraction: nil)
            return true
        } catch {
            failures[key] = error.localizedDescription
            return false
        }
    }

    private func start(
        model: ProducerLoungeModel,
        voice: DeckNoiseVoice,
        projectRoot: URL,
        key: String,
        sourceBytes: Int64,
        sourceModified: Int64
    ) {
        if jobs[key] != nil { return }
        guard let samples = model.copyDeckNoiseSamples(id: voice.id), samples.isEmpty == false else { return }
        let rate = model.deckNoiseSampleRate()
        let timelineKey = voice.timelineKey
        let token = UUID()
        DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
        let task = Task.detached(priority: .userInitiated) { [samples, rate, projectRoot, key, sourceBytes, sourceModified, timelineKey] in
            let partial = DeckNoiseStore.partialURL(projectRoot: projectRoot, key: key)
            do {
                let cleaned = try NoiseReduction.clean(samples: samples, sampleRate: rate, progress: { fraction in
                    Task { @MainActor in
                        guard var job = self.jobs[key], job.token == token else { return }
                        job.progress = fraction
                        self.jobs[key] = job
                        guard let voiceID = self.currentVoiceID(key: key, timelineKey: timelineKey, model: model) else { return }
                        model.setDeckNoiseProgress(id: voiceID, fraction: fraction)
                    }
                }, isCancelled: { Task.isCancelled })
                if Task.isCancelled {
                    DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
                    await MainActor.run {
                        if self.jobs[key]?.token == token { self.jobs[key] = nil }
                    }
                    return
                }
                let fingerprint = DeckNoiseFingerprint(
                    sourceBytes: sourceBytes,
                    sourceModifiedMilliseconds: sourceModified,
                    frames: cleaned.count,
                    sampleRate: rate,
                    algorithmVersion: DeckNoiseFingerprint.currentAlgorithmVersion,
                    timelineKey: timelineKey
                )
                try DeckNoiseStore.commit(
                    samples: cleaned,
                    sampleRate: rate,
                    fingerprint: fingerprint,
                    projectRoot: projectRoot,
                    key: key
                )
                await MainActor.run {
                    guard self.jobs[key]?.token == token else {
                        DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
                        return
                    }
                    let current = self.currentVoiceID(key: key, timelineKey: timelineKey, model: model)
                    self.jobs[key] = nil
                    self.failures[key] = nil
                    // The strip is gone. Its cleaned copy stays on disk as that asset's cache.
                    guard let voiceID = current else { return }
                    model.installDeckNoise(id: voiceID, samples: cleaned)
                    self.applied[voiceID] = fingerprint
                    model.setDeckNoiseProgress(id: voiceID, fraction: nil)
                }
            } catch NoiseReductionError.cancelled {
                DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
                await MainActor.run {
                    if self.jobs[key]?.token == token { self.jobs[key] = nil }
                }
            } catch is CancellationError {
                DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
                await MainActor.run {
                    if self.jobs[key]?.token == token { self.jobs[key] = nil }
                }
            } catch {
                DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
                await MainActor.run {
                    guard self.jobs[key]?.token == token else { return }
                    let current = self.currentVoiceID(key: key, timelineKey: timelineKey, model: model)
                    self.jobs[key] = nil
                    guard let voiceID = current else { return }
                    self.failures[key] = error.localizedDescription
                    model.setDeckNoiseProgress(id: voiceID, fraction: nil)
                    model.noteDeckNoiseFailure(error.localizedDescription)
                }
            }
            if FileManager.default.fileExists(atPath: partial.path) {
                DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
            }
        }
        jobs[key] = Job(token: token, task: task, progress: 0, voiceID: voice.id)
        model.setDeckNoiseProgress(id: voice.id, fraction: 0)
    }

    private func cancel(key: String, projectRoot: URL) {
        jobs[key]?.task.cancel()
        jobs[key] = nil
        DeckNoiseStore.deletePartial(projectRoot: projectRoot, key: key)
    }
}
