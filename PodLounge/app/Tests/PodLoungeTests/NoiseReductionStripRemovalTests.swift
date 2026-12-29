import Foundation
import Testing
@testable import PodLounge
@testable import PodLoungeCore
@testable import PodProducerKit

/// Three mono strips in a temporary project, wired to a coordinator the way ProjectSession wires it.
@MainActor
private struct RemovalDesk {
    let scratch: URL
    let root: URL
    let model: ProducerLoungeModel
    let coordinator: DeckNoiseCoordinator

    init(syncOnChange: Bool = true) throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("nr-remove-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        root = try ProjectPackage.create(at: scratch.appendingPathComponent("Show.podparlor"), name: "Show").rootURL
        var files: [ProducerDepotFile] = []
        for (index, name) in ["first", "second", "third"].enumerated() {
            let url = scratch.appendingPathComponent("\(name).wav")
            let pitch = 160.0 + 70.0 * Double(index)
            var seed = UInt64(index + 1)
            let samples = (0..<16_800).map { frame -> Float in
                seed = seed &* 6364136223846793005 &+ 1
                let noise = Float(Int32(truncatingIfNeeded: seed >> 33)) / Float(Int32.max) * 0.1
                return Float(sin(2 * Double.pi * pitch * Double(frame) / 48_000) * 0.25) + noise
            }
            try DeckNoiseFile.writeMono(samples, sampleRate: 48_000, to: url)
            files.append(ProducerDepotFile(url: url, assetID: name, displayName: name))
        }
        let model = ProducerLoungeModel(suiteName: "PodParlor")
        let coordinator = DeckNoiseCoordinator()
        let root = self.root
        model.importDepotFiles(files, append: false)
        try #require(model.deckNoiseVoices().map(\.assetID) == ["first", "second", "third"])
        if syncOnChange {
            model.onParametersSynced = { [weak model] in
                if let model { coordinator.sync(model: model, projectRoot: root) }
            }
            model.onStructureChanged = { [weak model] in
                if let model { coordinator.sync(model: model, projectRoot: root) }
            }
        }
        self.model = model
        self.coordinator = coordinator
    }

    func sync() {
        coordinator.sync(model: model, projectRoot: root)
    }

    /// Starts cleaning. The result cannot land until the test awaits, because landing needs the main actor.
    func startCleaning(_ id: Int) {
        model.session.voices[id].noiseReductionEnabled = true
        model.session.syncParamsToEngine()
        sync()
    }

    func remove(_ id: Int) {
        model.session.removeEmptyStrip(id)
    }

    func waitForCleaning() async {
        for task in coordinator.runningJobsForTest() { await task.value }
    }

    func installedAssets() -> [String] {
        model.deckNoiseVoices().filter { model.deckNoiseIsInstalled(id: $0.id) }.compactMap(\.assetID)
    }

    func key(_ asset: String) throws -> String {
        try #require(DeckNoiseStore.cacheKey(assetID: asset, fileURL: nil))
    }

    func cleanUp() {
        model.onParametersSynced = nil
        model.onStructureChanged = nil
        coordinator.projectClosing(projectRoot: root)
        try? FileManager.default.removeItem(at: scratch)
    }
}

@Test @MainActor func cleanedAudioFollowsItsStripAfterAnEarlierStripIsRemoved() async throws {
    let desk = try RemovalDesk()
    defer { desk.cleanUp() }
    desk.startCleaning(1)
    #expect(desk.model.session.noiseReductionProgress[1] != nil)
    desk.remove(0)
    #expect(desk.model.deckNoiseVoices().map(\.assetID) == ["second", "third"])
    #expect(desk.installedAssets().isEmpty)

    await desk.waitForCleaning()
    #expect(desk.installedAssets() == ["second"])
    #expect(desk.model.session.noiseReductionProgress[0] == nil)
}

@Test @MainActor func cleanedAudioFollowsItsStripEvenWithoutASyncAfterRemoval() async throws {
    let desk = try RemovalDesk(syncOnChange: false)
    defer { desk.cleanUp() }
    desk.startCleaning(1)
    desk.remove(0)

    await desk.waitForCleaning()
    #expect(desk.installedAssets() == ["second"])
}

@Test @MainActor func removingTheCleaningStripDropsItsResult() async throws {
    for wired in [true, false] {
        let desk = try RemovalDesk(syncOnChange: wired)
        defer { desk.cleanUp() }
        desk.startCleaning(1)
        let running = desk.coordinator.runningJobsForTest()
        #expect(running.count == 1)
        desk.remove(1)

        for task in running { await task.value }
        #expect(desk.model.deckNoiseVoices().map(\.assetID) == ["first", "third"])
        #expect(desk.installedAssets().isEmpty)
        if wired == false {
            // The job finished, so its copy stays on disk as a cache for that asset.
            #expect(DeckNoiseStore.savedFingerprint(projectRoot: desk.root, key: try desk.key("second")) != nil)
        }
    }
}

@Test @MainActor func failedCleanClearsProgressOnItsMovedStrip() async throws {
    let desk = try RemovalDesk()
    defer { desk.cleanUp() }
    // A file where the cache folder belongs makes saving the cleaned copy fail.
    let folder = DeckNoiseStore.directory(projectRoot: desk.root)
    try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: folder)
    try Data("blocked".utf8).write(to: folder)
    desk.startCleaning(1)
    desk.remove(0)
    #expect(desk.model.session.noiseReductionProgress[0] != nil)

    await desk.waitForCleaning()
    #expect(desk.installedAssets().isEmpty)
    #expect(desk.model.session.noiseReductionProgress[0] == nil)
}

@Test @MainActor func appliedCleanRecordFollowsItsStripAfterRemoval() async throws {
    let desk = try RemovalDesk()
    defer { desk.cleanUp() }
    desk.startCleaning(1)
    await desk.waitForCleaning()
    #expect(desk.installedAssets() == ["second"])
    // Turning NR off keeps the installed copy and its record, and skips the reinstall that would repair the record.
    desk.model.session.voices[1].noiseReductionEnabled = false
    desk.model.session.syncParamsToEngine()
    desk.remove(0)
    #expect(desk.installedAssets() == ["second"])

    // A stale cache only clears installed audio when the coordinator remembers applying it to this strip.
    try FileManager.default.removeItem(at: DeckNoiseStore.sidecarURL(projectRoot: desk.root, key: try desk.key("second")))
    desk.startCleaning(0)
    #expect(desk.installedAssets().isEmpty)
    await desk.waitForCleaning()
    #expect(desk.installedAssets() == ["second"])
}
