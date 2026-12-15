import Foundation
import Testing
@testable import PodLoungeCore

private struct FileStamp: Equatable {
    var bytes: Data
    var modified: Date
}

private struct TreeStamp: Equatable {
    var files: [String: FileStamp]
    var directories: [String]
}

private func treeStamp(_ root: URL) throws -> TreeStamp {
    let fm = FileManager.default
    let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
    var files: [String: FileStamp] = [:]
    var directories: [String] = []
    guard let enumerator = fm.enumerator(
        at: root,
        includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey],
        options: [],
        errorHandler: { _, _ in true }
    ) else {
        Issue.record("Could not read \(root.path)")
        return TreeStamp(files: [:], directories: [])
    }
    while let item = enumerator.nextObject() as? URL {
        let values = try item.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey])
        let full = item.standardizedFileURL.resolvingSymlinksInPath().path
        guard full.hasPrefix(rootPath + "/") else { continue }
        let relative = String(full.dropFirst(rootPath.count + 1))
        if values.isDirectory == true {
            directories.append(relative)
            continue
        }
        guard values.isRegularFile == true else { continue }
        files[relative] = FileStamp(
            bytes: try Data(contentsOf: item),
            modified: values.contentModificationDate ?? .distantPast
        )
    }
    directories.sort()
    return TreeStamp(files: files, directories: directories)
}

private func expect<T: Error & Equatable>(_ expected: T, _ body: () throws -> Void) {
    do {
        try body()
        Issue.record("Expected \(expected) to be thrown")
    } catch let error as T {
        #expect(error == expected)
    } catch {
        Issue.record("Unexpected error \(error)")
    }
}

private func rootJSONNames(_ folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter { $0.lowercased().hasSuffix(".json") }
        .sorted()
}

/// Creates a package, then moves its info file to `manifest.json`.
private func makeLegacyPackage(_ scratch: Scratch, folderName: String, name: String) throws -> URL {
    let folder = scratch.root.appendingPathComponent(folderName)
    let package = try ProjectPackage.create(at: folder, name: name)
    let info = package.manifestURL
    let legacy = folder.appendingPathComponent(PackageLayout.manifestFileName)
    if info.lastPathComponent != legacy.lastPathComponent {
        try FileManager.default.moveItem(at: info, to: legacy)
    }
    return folder
}

@Test func newProjectWritesNameJSONOnly() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("PodParlor.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "PodParlor")
    #expect(package.manifestURL.lastPathComponent == "PodParlor.json")
    #expect(try rootJSONNames(folder) == ["PodParlor.json"])
    package.manifest.projectName = "PodParlor Evening"
    try package.save()
    #expect(try rootJSONNames(folder) == ["PodParlor.json"])
    let reopened = try ProjectPackage.open(at: folder)
    #expect(reopened.manifest.projectName == "PodParlor Evening")
    #expect(reopened.manifest.formatVersion == PackageLayout.formatVersion)
}

@Test func infoFileNameSanitizesUnsafeStems() throws {
    #expect(PackageLayout.infoFileName(forPackage: URL(fileURLWithPath: "/tmp/PodParlor.podlounge")) == "PodParlor.json")
    #expect(PackageLayout.infoFileName(forStem: "a/b:c") == "abc.json")
    #expect(PackageLayout.infoFileName(forStem: "a/b") == "ab.json")
    #expect(PackageLayout.infoFileName(forStem: "/") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: "///") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: ":") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: ".") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: "..") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: "") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: "   ") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: ".hidden") == "hidden.json")
    #expect(PackageLayout.infoFileName(forStem: "...notes") == "notes.json")
    #expect(PackageLayout.infoFileName(forStem: "\u{0001}") == "Project.json")
    #expect(PackageLayout.infoFileName(forStem: "\nShow") == "Show.json")
    #expect(PackageLayout.infoFileName(forStem: "番組") == "番組.json")
    let long = String(repeating: "a", count: 150)
    #expect(PackageLayout.infoFileName(forStem: long) == String(repeating: "a", count: 100) + ".json")

    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let colon = scratch.root.appendingPathComponent("A:B.podlounge")
    let colonPackage = try ProjectPackage.create(at: colon, name: "Colon")
    #expect(colonPackage.manifestURL.lastPathComponent == "AB.json")
    #expect(try rootJSONNames(colon) == ["AB.json"])

    let hidden = scratch.root.appendingPathComponent(".Hidden.podlounge")
    let hiddenPackage = try ProjectPackage.create(at: hidden, name: "Hidden")
    #expect(hiddenPackage.manifestURL.lastPathComponent == "Hidden.json")

    let empty = scratch.root.appendingPathComponent(".podlounge")
    let emptyPackage = try ProjectPackage.create(at: empty, name: "Fallback")
    #expect(emptyPackage.manifestURL.lastPathComponent == "Project.json")

    let show = scratch.root.appendingPathComponent("番組.podlounge")
    let showPackage = try ProjectPackage.create(at: show, name: "番組")
    #expect(showPackage.manifestURL.lastPathComponent == "番組.json")
    #expect(FileManager.default.fileExists(atPath: showPackage.manifestURL.path))
}

@Test func saveAsWritesNewNameAndLeavesSourceUnchanged() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let sourceFile = try scratch.file("intro.wav", "intro-bytes")
    let source = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: source, name: "Original")
    _ = try package.importMedia(from: sourceFile, kind: .original, producedBy: nil)
    let before = try treeStamp(source)

    let copyURL = scratch.root.appendingPathComponent("Evening Show.podlounge")
    let copy = try package.saveAs(to: copyURL)

    #expect(try treeStamp(source) == before)
    #expect(try rootJSONNames(source) == ["Show.json"])
    #expect(try rootJSONNames(copyURL) == ["Evening Show.json"])
    #expect(copy.manifest.projectName == "Original")
    #expect(try Data(contentsOf: copy.resolvedURL(for: copy.manifest.assets[0])) == Data("intro-bytes".utf8))
    let sourceAgain = try ProjectPackage.open(at: source)
    #expect(sourceAgain.manifest.projectName == "Original")
    #expect(try Data(contentsOf: sourceFile) == Data("intro-bytes".utf8))
}

@Test func openingLegacyManifestChangesNothing() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = try makeLegacyPackage(scratch, folderName: "Show.podlounge", name: "Legacy Show")
    let decoy = Data("{\"hello\":true}\n".utf8)
    try decoy.write(to: folder.appendingPathComponent("notes.json"))
    try decoy.write(to: folder.appendingPathComponent("theValet/originals/decoy.json"))
    try decoy.write(to: folder.appendingPathComponent("recovery/decoy.json"))
    try decoy.write(to: folder.appendingPathComponent("workspaces/decoy.json"))
    let before = try treeStamp(folder)

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectName == "Legacy Show")
    #expect(opened.manifest.formatVersion == 1)
    #expect(try treeStamp(folder) == before)
    #expect(try rootJSONNames(folder).contains("manifest.json"))
    #expect(try rootJSONNames(folder).contains("Show.json") == false)
}

@Test func saveOnLegacyManifestWritesNameThenRemovesOldFile() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = try makeLegacyPackage(scratch, folderName: "Show.podlounge", name: "Legacy Show")
    let notes = folder.appendingPathComponent("notes.json")
    let depotDecoy = folder.appendingPathComponent("theValet/originals/decoy.json")
    let recoveryDecoy = folder.appendingPathComponent("recovery/decoy.json")
    let workspaceDecoy = folder.appendingPathComponent("workspaces/decoy.json")
    let decoy = Data("{\"hello\":true}\n".utf8)
    try decoy.write(to: notes)
    try decoy.write(to: depotDecoy)
    try decoy.write(to: recoveryDecoy)
    try decoy.write(to: workspaceDecoy)

    let opened = try ProjectPackage.open(at: folder)
    opened.manifest.projectName = "Saved Show"
    try opened.save()

    #expect(try rootJSONNames(folder).contains("Show.json"))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) == false)
    #expect(try Data(contentsOf: notes) == decoy)
    #expect(try Data(contentsOf: depotDecoy) == decoy)
    #expect(try Data(contentsOf: recoveryDecoy) == decoy)
    #expect(try Data(contentsOf: workspaceDecoy) == decoy)
    let again = try ProjectPackage.open(at: folder)
    #expect(again.manifest.projectName == "Saved Show")
    #expect(again.manifest.formatVersion == PackageLayout.formatVersion)
}

@Test func nameMatchedFileWinsOverLegacyManifest() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Name Match")
    let raw = try String(contentsOf: package.manifestURL, encoding: .utf8)
    let legacy = raw.replacingOccurrences(of: "Name Match", with: "Legacy Match")
    try Data(legacy.utf8).write(to: folder.appendingPathComponent(PackageLayout.manifestFileName))
    let before = try treeStamp(folder)

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectName == "Name Match")
    #expect(try treeStamp(folder) == before)
}

@Test func finderRenameOpensOldFileAndSaveSwapsTheName() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let oldFolder = scratch.root.appendingPathComponent("OldName.podlounge")
    _ = try ProjectPackage.create(at: oldFolder, name: "Old Name")
    let newFolder = scratch.root.appendingPathComponent("NewName.podlounge")
    try FileManager.default.moveItem(at: oldFolder, to: newFolder)
    let notes = Data("{\"hello\":true}\n".utf8)
    try notes.write(to: newFolder.appendingPathComponent("notes.json"))
    let depotDecoy = newFolder.appendingPathComponent("theValet/originals/decoy.json")
    try Data(try Data(contentsOf: newFolder.appendingPathComponent("OldName.json"))).write(to: depotDecoy)

    let opened = try ProjectPackage.open(at: newFolder)
    #expect(opened.manifest.projectName == "Old Name")
    #expect(ProjectPackage.locateRoot(from: depotDecoy)?.lastPathComponent == "NewName.podlounge")
    try opened.save()

    #expect(try rootJSONNames(newFolder) == ["NewName.json", "notes.json"])
    #expect(FileManager.default.fileExists(atPath: newFolder.appendingPathComponent("OldName.json").path) == false)
    #expect(try Data(contentsOf: depotDecoy).count > 0)
    let again = try ProjectPackage.open(at: newFolder)
    #expect(again.manifest.projectName == "Old Name")
}

@Test func decoysAndTwoUnknownRootFilesDoNotGuess() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    let raw = try Data(contentsOf: package.manifestURL)
    try FileManager.default.removeItem(at: package.manifestURL)
    try raw.write(to: folder.appendingPathComponent("Alpha.json"))
    let other = String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "Show", with: "Other")
    try Data(other.utf8).write(to: folder.appendingPathComponent("Beta.json"))
    try Data("not a project\n".utf8).write(to: folder.appendingPathComponent("notes.json"))
    try raw.write(to: folder.appendingPathComponent("theValet/results/decoy.json"))
    try raw.write(to: folder.appendingPathComponent("recovery/decoy.json"))
    try raw.write(to: folder.appendingPathComponent("workspaces/decoy.json"))
    let before = try treeStamp(folder)

    expect(PackageError.notAPackage(folder.path)) {
        _ = try ProjectPackage.open(at: folder)
    }
    #expect(ProjectPackage.locateRoot(from: folder) == nil)
    #expect(try treeStamp(folder) == before)

    try FileManager.default.removeItem(at: folder.appendingPathComponent("Beta.json"))
    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectName == "Show")
    #expect(ProjectPackage.locateRoot(from: folder.appendingPathComponent("theValet/results/decoy.json"))?.lastPathComponent == "Show.podlounge")
}

@Test func recoveryAndExportKeepTheNameFile() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let source = try scratch.file("episode.wav", "episode-bytes")
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    let asset = try package.importMedia(from: source, kind: .original, producedBy: nil, select: true)
    let raw = try Data(contentsOf: package.manifestURL)
    let decoyText = String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "Show", with: "Decoy")
    let recoveryDecoy = folder.appendingPathComponent("recovery/decoy.json")
    try Data(decoyText.utf8).write(to: recoveryDecoy)
    try Data(decoyText.utf8).write(to: folder.appendingPathComponent("workspaces/decoy.json"))

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectName == "Show")
    let take = folder.appendingPathComponent("recovery/Speaker_1.wav")
    try Data("take-one".utf8).write(to: take)
    _ = try opened.adoptRecoveredResult(from: take, displayName: "Speaker 1", producedBy: "fixer")
    #expect(try rootJSONNames(folder).contains("Show.json"))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) == false)
    #expect(try Data(contentsOf: recoveryDecoy) == Data(decoyText.utf8))

    let infoBefore = try Data(contentsOf: opened.manifestURL)
    let destination = scratch.root.appendingPathComponent("exported/episode.wav")
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try opened.exportCopy(of: asset, to: destination)
    #expect(try Data(contentsOf: destination) == Data("episode-bytes".utf8))
    #expect(try Data(contentsOf: opened.manifestURL) == infoBefore)
    #expect(try rootJSONNames(folder) == ["Show.json"])
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        + (try FileManager.default.contentsOfDirectory(atPath: destination.deletingLastPathComponent().path))
    #expect(leftovers.contains { $0.hasPrefix(".podlounge-export-") } == false)
}

@Test func failedSaveLeavesLegacyManifestInPlace() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let fm = FileManager.default

    let injected = try makeLegacyPackage(scratch, folderName: "Injected.podlounge", name: "Injected")
    let injectedBytes = try Data(contentsOf: injected.appendingPathComponent("manifest.json"))
    let injectedOpen = try ProjectPackage.open(at: injected)
    injectedOpen.failNextSaveForTesting = true
    injectedOpen.manifest.projectName = "Should Not Stick"
    expect(PackageError.atomicWriteFailed("Simulated save failure.")) {
        try injectedOpen.save()
    }
    #expect(try Data(contentsOf: injected.appendingPathComponent("manifest.json")) == injectedBytes)
    #expect(fm.fileExists(atPath: injected.appendingPathComponent("Injected.json").path) == false)
    #expect(try ProjectPackage.open(at: injected).manifest.projectName == "Injected")

    let verify = try makeLegacyPackage(scratch, folderName: "Verify.podlounge", name: "Verify")
    let verifyBytes = try Data(contentsOf: verify.appendingPathComponent("manifest.json"))
    let verifyOpen = try ProjectPackage.open(at: verify)
    verifyOpen.failNextInfoVerificationForTesting = true
    verifyOpen.manifest.projectName = "Should Not Stick"
    expect(PackageError.atomicWriteFailed("Simulated save failure.")) {
        try verifyOpen.save()
    }
    #expect(try Data(contentsOf: verify.appendingPathComponent("manifest.json")) == verifyBytes)
    #expect(fm.fileExists(atPath: verify.appendingPathComponent("Verify.json").path) == false)
    let names = try fm.contentsOfDirectory(atPath: verify.path)
    #expect(names.contains { $0.contains(".tmp") || $0.hasPrefix(".podlounge-export-") } == false)
    #expect(try ProjectPackage.open(at: verify).manifest.projectName == "Verify")

    let locked = try makeLegacyPackage(scratch, folderName: "Locked.podlounge", name: "Locked")
    let lockedBytes = try Data(contentsOf: locked.appendingPathComponent("manifest.json"))
    let lockedOpen = try ProjectPackage.open(at: locked)
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    do {
        try lockedOpen.save()
        Issue.record("Save should have failed on a read-only folder")
    } catch is PackageError {
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        #expect(try Data(contentsOf: locked.appendingPathComponent("manifest.json")) == lockedBytes)
        #expect(fm.fileExists(atPath: locked.appendingPathComponent("Locked.json").path) == false)
        #expect(try ProjectPackage.open(at: locked).manifest.projectName == "Locked")
    }
}
