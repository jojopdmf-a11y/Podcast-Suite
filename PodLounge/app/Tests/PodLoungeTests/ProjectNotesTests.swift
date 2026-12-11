import Foundation
import Testing
@testable import PodLoungeCore

@Test func sharedProjectNotesRoundTrip() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    let created = try String(contentsOf: package.manifestURL, encoding: .utf8)
    #expect(created.contains("\"projectNotes\"") == false)
    #expect(package.manifest.projectNotes == nil)
    #expect(package.manifest.formatVersion == 1)

    package.manifest.projectNotes = "Call sheet\nCold open, then the interview."
    try package.save()

    let reopened = try ProjectPackage.open(at: folder)
    #expect(reopened.manifest.formatVersion == PackageLayout.formatVersion)
    #expect(reopened.manifest.projectNotes == "Call sheet\nCold open, then the interview.")
    #expect(reopened.manifest.sharedNotes == "Call sheet\nCold open, then the interview.")
    let saved = try String(contentsOf: reopened.manifestURL, encoding: .utf8)
    #expect(saved.contains("\"projectNotes\""))
}

@Test func olderManifestWithoutProjectNotesDecodes() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Old Show.podlounge")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let json = """
    {
      "assets" : [],
      "createdAt" : "2026-01-01T00:00:00Z",
      "formatVersion" : 1,
      "modifiedAt" : "2026-01-01T00:00:00Z",
      "projectName" : "Old Show",
      "workspaceSettings" : {
        "fixer" : {
          "notes" : ""
        }
      }
    }
    """
    let info = folder.appendingPathComponent(PackageLayout.infoFileName(forPackage: folder))
    try Data(json.utf8).write(to: info)
    let before = try Data(contentsOf: info)

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.formatVersion == 1)
    #expect(opened.manifest.projectName == "Old Show")
    #expect(opened.manifest.projectNotes == nil)
    #expect(opened.manifest.sharedNotes == "")
    #expect(try Data(contentsOf: info) == before)
}

@Test func legacyNotesFromOneRoomBecomeSharedNotes() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    package.manifest.workspaceSettings["stripper"] = WorkspaceSettings(notes: "keep the cold open")
    #expect(package.manifest.projectNotes == nil)
    try package.save()
    let before = try Data(contentsOf: package.manifestURL)

    let opened = try ProjectPackage.open(at: folder)
    #expect(try Data(contentsOf: package.manifestURL) == before)
    #expect(opened.manifest.projectNotes == nil)
    #expect(opened.manifest.sharedNotes == "keep the cold open")
    #expect(opened.manifest.workspaceSettings["stripper"]?.notes == "keep the cold open")

    opened.manifest.projectNotes = opened.manifest.sharedNotes
    try opened.save()
    let again = try ProjectPackage.open(at: folder)
    #expect(again.manifest.formatVersion == 1)
    #expect(again.manifest.projectNotes == "keep the cold open")
    #expect(again.manifest.sharedNotes == "keep the cold open")
    #expect(again.manifest.workspaceSettings["stripper"]?.notes == "keep the cold open")
}

@Test func legacyNotesFromSeveralRoomsAreLabeled() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    package.manifest.workspaceSettings["stripper"] = WorkspaceSettings(notes: "cold open\nsting")
    package.manifest.workspaceSettings["fixer"] = WorkspaceSettings(notes: "watch the cough")
    package.manifest.workspaceSettings["trimmer"] = WorkspaceSettings(notes: "")
    package.manifest.workspaceSettings["limiter"] = WorkspaceSettings(notes: "minus sixteen")
    #expect(package.manifest.projectNotes == nil)
    try package.save()

    let expected = """
    TheStrip
    cold open
    sting

    TheDecks
    watch the cough

    TheRoof
    minus sixteen
    """
    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectNotes == nil)
    #expect(opened.manifest.sharedNotes == expected)
    #expect(opened.manifest.workspaceSettings["trimmer"]?.notes == "")

    opened.manifest.projectNotes = opened.manifest.sharedNotes
    try opened.save()
    let again = try ProjectPackage.open(at: folder)
    #expect(again.manifest.projectNotes == expected)
    #expect(again.manifest.sharedNotes == expected)
    #expect(again.manifest.workspaceSettings["stripper"]?.notes == "cold open\nsting")
    #expect(again.manifest.workspaceSettings["fixer"]?.notes == "watch the cough")
    #expect(again.manifest.workspaceSettings["limiter"]?.notes == "minus sixteen")
    #expect(again.manifest.formatVersion == 1)
}

@Test func identicalLegacyNotesAreKeptOnce() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    package.manifest.workspaceSettings["stripper"] = WorkspaceSettings(notes: "hold for the guest")
    package.manifest.workspaceSettings["trimmer"] = WorkspaceSettings(notes: "hold for the guest")
    package.manifest.workspaceSettings["limiter"] = WorkspaceSettings(notes: "hold for the guest")
    try package.save()

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.projectNotes == nil)
    #expect(opened.manifest.sharedNotes == "hold for the guest")
}

@Test func clearedProjectNotesDoNotResurrectLegacyNotes() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    package.manifest.projectNotes = ""
    package.manifest.workspaceSettings["stripper"] = WorkspaceSettings(notes: "come back?")
    package.manifest.workspaceSettings["fixer"] = WorkspaceSettings(notes: "decks note")
    package.manifest.workspaceSettings["limiter"] = WorkspaceSettings(notes: "roof note")
    try package.save()

    let raw = try String(contentsOf: package.manifestURL, encoding: .utf8)
    #expect(raw.contains("\"projectNotes\""))
    let reopened = try ProjectPackage.open(at: folder)
    #expect(reopened.manifest.projectNotes == "")
    #expect(reopened.manifest.sharedNotes == "")
    #expect(reopened.manifest.workspaceSettings["stripper"]?.notes == "come back?")
    #expect(reopened.manifest.workspaceSettings["fixer"]?.notes == "decks note")
    #expect(reopened.manifest.workspaceSettings["limiter"]?.notes == "roof note")

    let again = try ProjectPackage.open(at: folder)
    #expect(again.manifest.projectNotes == "")
    #expect(again.manifest.sharedNotes == "")
}

@Test func savedProjectNotesWinOverLegacyNotes() throws {
    let scratch = try Scratch()
    defer { scratch.cleanup() }
    let folder = scratch.root.appendingPathComponent("Show.podlounge")
    let package = try ProjectPackage.create(at: folder, name: "Show")
    package.manifest.projectNotes = "the shared page"
    package.manifest.workspaceSettings["stripper"] = WorkspaceSettings(notes: "old strip note")
    package.manifest.workspaceSettings["limiter"] = WorkspaceSettings(notes: "old roof note")
    try package.save()

    let opened = try ProjectPackage.open(at: folder)
    #expect(opened.manifest.sharedNotes == "the shared page")
    #expect(opened.manifest.projectNotes == "the shared page")
    #expect(opened.manifest.workspaceSettings["stripper"]?.notes == "old strip note")
    #expect(opened.manifest.workspaceSettings["limiter"]?.notes == "old roof note")
    #expect(opened.manifest.formatVersion == 1)
}
