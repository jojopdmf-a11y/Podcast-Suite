import Foundation
import Testing
@testable import PodLoungeCore

@Test func newProjectExtensionIsPodparlorAndLayoutIsUnchanged() throws {
    #expect(PackageLayout.pathExtension == "podparlor")
    #expect(PackageLayout.legacyPathExtension == "podlounge")
    #expect(PackageLayout.isProjectExtension("podparlor"))
    #expect(PackageLayout.isProjectExtension("PODLOUNGE"))
    #expect(PackageLayout.isProjectExtension("wav") == false)

    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let picked = scratch.root.appendingPathComponent("Evening")
    let folder = ProjectPackage.directoryURL(forPickedURL: picked)
    #expect(folder.lastPathComponent == "Evening.podparlor")
    let package = try ProjectPackage.create(at: folder, name: "Evening")
    #expect(package.manifestURL.lastPathComponent == "Evening.json")
    #expect(package.rootURL.lastPathComponent == "Evening.podparlor")
    for relative in PackageLayout.reservedDirectories {
        let url = relative.split(separator: "/").reduce(package.rootURL) { partial, part in
            partial.appendingPathComponent(String(part))
        }
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }
    #expect(PackageLayout.infoFileName(forPackage: URL(fileURLWithPath: "/tmp/Evening.podparlor")) == "Evening.json")
    #expect(PackageLayout.infoFileName(forPackage: URL(fileURLWithPath: "/tmp/Evening.podlounge")) == "Evening.json")
    #expect(PackageLayout.infoFileName(forPackage: URL(fileURLWithPath: "/tmp/Show.v2.podparlor")) == "Show.v2.json")
}

@Test func legacyPodloungeProjectOpensAndSaveDoesNotRenameIt() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Morning.podlounge")
    let created = try ProjectPackage.create(at: folder, name: "Morning")
    let createdPath = created.rootURL.standardizedFileURL.path
    try created.save()
    let parentBefore = try FileManager.default.contentsOfDirectory(atPath: scratch.root.path).sorted()
    let infoBefore = created.manifestURL.lastPathComponent

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.rootURL.standardizedFileURL.path == createdPath)
    #expect(opened.rootURL.pathExtension.lowercased() == "podlounge")
    opened.manifest.projectName = "Morning Edit"
    try opened.save()

    #expect(opened.rootURL.standardizedFileURL.path == createdPath)
    #expect(FileManager.default.fileExists(atPath: folder.path))
    let parentAfter = try FileManager.default.contentsOfDirectory(atPath: scratch.root.path).sorted()
    #expect(parentAfter == parentBefore)
    #expect(parentAfter == ["Morning.podlounge"])
    #expect(parentAfter.contains { $0.lowercased().hasSuffix(".podparlor") } == false)
    let again = try ProjectPackage.open(at: folder)
    #expect(again.manifest.projectName == "Morning Edit")
    #expect(again.manifestURL.lastPathComponent == infoBefore)
    #expect(again.manifestURL.lastPathComponent == "Morning.json")
    #expect(again.rootURL.pathExtension.lowercased() == "podlounge")
}

@Test func saveAsOfLegacyProjectWritesPodparlorAndLeavesTheOriginal() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let source = scratch.root.appendingPathComponent("Morning.podlounge")
    let package = try ProjectPackage.create(at: source, name: "Morning")
    try package.save()
    let destination = ProjectPackage.directoryURL(
        forPickedURL: scratch.root.appendingPathComponent("Evening")
    )
    #expect(destination.lastPathComponent == "Evening.podparlor")
    let copy = try package.saveAs(to: destination)
    #expect(copy.rootURL.lastPathComponent == "Evening.podparlor")
    #expect(copy.manifestURL.lastPathComponent == "Evening.json")
    #expect(FileManager.default.fileExists(atPath: source.path))
    #expect(source.pathExtension == "podlounge")
    let reopened = try ProjectPackage.open(at: source)
    #expect(reopened.rootURL.pathExtension == "podlounge")
    #expect(reopened.manifest.projectName == "Morning")
}

@Test func projectMenuTitlesDropOnlyTheProjectExtension() {
    #expect(PackageLayout.projectMenuTitle(for: URL(fileURLWithPath: "/shows/Morning.podparlor")) == "Morning")
    #expect(PackageLayout.projectMenuTitle(for: URL(fileURLWithPath: "/shows/Morning.podlounge")) == "Morning")
    #expect(PackageLayout.projectMenuTitle(for: URL(fileURLWithPath: "/shows/Show.v2.podparlor")) == "Show.v2")
    #expect(PackageLayout.projectMenuTitle(for: URL(fileURLWithPath: "/shows/Morning")) == "Morning")
    #expect(PackageLayout.projectMenuTitle(for: URL(fileURLWithPath: "/shows/.podparlor")) == ".podparlor")
}

@Test func eitherPackageExtensionCountsAsANestedProject() {
    #expect(ProjectPackage.isInsideAnotherProject(URL(fileURLWithPath: "/tmp/Tape.podparlor/Inner.podparlor")))
    #expect(ProjectPackage.isInsideAnotherProject(URL(fileURLWithPath: "/tmp/Tape.podlounge/Inner.podparlor")))
    #expect(ProjectPackage.isInsideAnotherProject(URL(fileURLWithPath: "/tmp/Tape.PODPARLOR/Child")))
    #expect(!ProjectPackage.isInsideAnotherProject(URL(fileURLWithPath: "/tmp/Tape.podparlor")))
}

@Test func packageErrorsNameTheAppPodParlor() {
    let version = PackageError.unsupportedFormatVersion(found: 2, supported: 1)
    #expect(version.errorDescription?.contains("PodParlor opens version 1") == true)
    let missing = PackageError.notAPackage("/tmp/nope")
    #expect(missing.errorDescription?.contains("not a PodParlor project") == true)
    let damaged = PackageError.malformedManifest("bad")
    #expect(damaged.errorDescription?.contains("PodParlor left the folder unchanged") == true)
}

@Test func infoPlistDeclaresPodParlorPackageAndKeepsTheBundleID() throws {
    let plistURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Info.plist")
    let data = try Data(contentsOf: plistURL)
    let raw = try PropertyListSerialization.propertyList(from: data, format: nil)
    let plist = try #require(raw as? [String: Any])

    #expect(plist["CFBundleName"] as? String == "PodParlor")
    #expect(plist["CFBundleDisplayName"] as? String == "PodParlor")
    #expect(plist["CFBundleIdentifier"] as? String == "com.cougarcalc.podlounge")
    #expect(plist["CFBundleExecutable"] as? String == "PodLounge")
    #expect(plist["CFBundleIconFile"] as? String == "PodParlor")
    let mic = try #require(plist["NSMicrophoneUsageDescription"] as? String)
    #expect(mic.contains("PodParlor records in TheDecks"))

    let exported = try #require(plist["UTExportedTypeDeclarations"] as? [[String: Any]])
    let project = try #require(exported.first { $0["UTTypeIdentifier"] as? String == PackageLayout.projectTypeIdentifier })
    let conforms = try #require(project["UTTypeConformsTo"] as? [String])
    #expect(conforms.contains("com.apple.package"))
    #expect(conforms.contains("public.composite-content"))
    let tags = try #require(project["UTTypeTagSpecification"] as? [String: Any])
    let extensions = try #require(tags["public.filename-extension"] as? [String])
    #expect(extensions == [PackageLayout.pathExtension])
    #expect(exported.contains { $0["UTTypeIdentifier"] as? String == "com.cougarcalc.podlounge.depot-asset" })

    let imported = try #require(plist["UTImportedTypeDeclarations"] as? [[String: Any]])
    let legacy = try #require(imported.first { $0["UTTypeIdentifier"] as? String == PackageLayout.legacyProjectTypeIdentifier })
    let legacyConforms = try #require(legacy["UTTypeConformsTo"] as? [String])
    #expect(legacyConforms.contains("com.apple.package"))
    let legacyTags = try #require(legacy["UTTypeTagSpecification"] as? [String: Any])
    let legacyExtensions = try #require(legacyTags["public.filename-extension"] as? [String])
    #expect(legacyExtensions == [PackageLayout.legacyPathExtension])

    let documents = try #require(plist["CFBundleDocumentTypes"] as? [[String: Any]])
    for identifier in [PackageLayout.projectTypeIdentifier, PackageLayout.legacyProjectTypeIdentifier] {
        let entry = try #require(documents.first { doc in
            (doc["LSItemContentTypes"] as? [String])?.contains(identifier) == true
        })
        #expect(entry["CFBundleTypeRole"] as? String == "Editor")
        #expect(entry["LSTypeIsPackage"] as? Bool == true)
        #expect(entry["CFBundleTypeIconFile"] as? String == "PodParlorDocument")
    }
}
