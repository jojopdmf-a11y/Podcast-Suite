import Foundation
import Testing
@testable import PodLoungeCore

@Test func recentProjectsStayNewestFirstAndDropDuplicates() {
    var list = RecentProjectList()
    list.note("/shows/one.podlounge")
    list.note("/shows/two.podlounge")
    list.note("/shows/three.podlounge")
    list.note("/shows/one.podlounge")
    #expect(list.paths.map { URL(fileURLWithPath: $0).lastPathComponent } == [
        "one.podlounge", "three.podlounge", "two.podlounge",
    ])
    #expect(list.paths.count == 3)
}

@Test func recentProjectsKeepTenAndForgetTheOldest() {
    var list = RecentProjectList()
    for index in 1...12 {
        list.note("/shows/show-\(index).podlounge")
    }
    #expect(list.paths.count == RecentProjectList.limit)
    #expect(URL(fileURLWithPath: list.paths[0]).lastPathComponent == "show-12.podlounge")
    #expect(URL(fileURLWithPath: list.paths[9]).lastPathComponent == "show-3.podlounge")
    #expect(list.paths.contains { $0.contains("show-1.podlounge") } == false)
    #expect(list.paths.contains { $0.contains("show-2.podlounge") } == false)
}

@Test func recentProjectsHideAMissingFolderAndClearEmptiesTheList() {
    var list = RecentProjectList()
    list.note("/shows/kept.podlounge")
    list.note("/shows/gone.podlounge")
    list.note("/shows/also.podlounge")
    let visible = list.hidingMissing { path in
        path.contains("gone") == false
    }
    #expect(visible.paths.map { URL(fileURLWithPath: $0).lastPathComponent } == [
        "also.podlounge", "kept.podlounge",
    ])
    #expect(list.paths.count == 3)

    let message = list.rejectIfMissing(path: "/shows/gone.podlounge") { path in
        path.contains("gone") == false
    }
    #expect(message == RecentProjectList.missingMessage)
    #expect(list.paths.contains { $0.contains("gone") } == false)
    #expect(list.rejectIfMissing(path: "/shows/kept.podlounge") { _ in true } == nil)

    list.clear()
    #expect(list.paths.isEmpty)
    #expect(list.urls.isEmpty)
}

@Test func recentProjectsRoundTripInAPrivateStore() {
    let name = "podlounge.recent-test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer {
        defaults.removePersistentDomain(forName: name)
        let plist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/\(name).plist")
        try? FileManager.default.removeItem(at: plist)
    }
    var list = RecentProjectList()
    list.note("/shows/night.podlounge")
    list.note("/shows/day.podlounge")
    list.save(to: defaults)
    let loaded = RecentProjectList(defaults: defaults)
    #expect(loaded.paths == list.paths)
    #expect(loaded.paths.first?.contains("day.podlounge") == true)
}
