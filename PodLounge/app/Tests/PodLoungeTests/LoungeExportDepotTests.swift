import Foundation
import Testing
@testable import PodLoungeCore
@testable import PodProducerKit

@Test @MainActor func loungeExportImportsTheMixAndLeavesTheSessionFile() async throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let package = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Show.podlounge"),
        name: "Show"
    )
    let source = scratch.root.appendingPathComponent("episode.wav")
    let frames = 4_800
    try WAVIO.write(
        url: source,
        buffer: WAVIO.Buffer(sampleRate: 48_000, channelCount: 1, samples: Array(repeating: 0.15, count: frames))
    )
    let original = try Data(contentsOf: source)

    let model = ProducerLoungeModel()
    #expect(model.session.exportIntoValet)
    #expect(model.session.suppressExportReveal)
    model.setRecordDirectory(package.producerRecoveryURL)
    model.session.importAudioFiles([source], append: false)
    #expect(model.session.frameCount > 0)

    let items = model.session.makeExportItems(mixOnly: model.session.exportIntoValet)
    #expect(items.filter(\.enabled).map(\.kind) == [.mix])

    final class FolderBox: @unchecked Sendable {
        var url: URL?
    }
    let box = FolderBox()
    model.onExportReady = { box.url = $0 }
    let folder = model.session.suggestedExportFolder()
    model.session.bounce(items: items, folder: folder, sampleRate: .native, format: .wav16)

    let deadline = Date().addingTimeInterval(25)
    while model.session.isBouncing, Date() < deadline {
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    #expect(model.session.isBouncing == false)
    let bounceFolder = try #require(box.url)
    let files = try FileManager.default.contentsOfDirectory(at: bounceFolder, includingPropertiesForKeys: nil)
    let audio = files.filter { ["wav", "aiff", "aif"].contains($0.pathExtension.lowercased()) }
    #expect(audio.count == 1)
    let mix = try #require(audio.first)
    let asset = try package.adoptRecoveredResult(
        from: mix,
        displayName: mix.deletingPathExtension().lastPathComponent,
        producedBy: "fixer"
    )
    #expect(asset.kind == .result)
    #expect(asset.producedBy == "fixer")
    #expect(asset.relativePath.contains("theValet/results/"))
    #expect(try Data(contentsOf: source) == original)
    #expect(FileManager.default.fileExists(atPath: source.path))
}
