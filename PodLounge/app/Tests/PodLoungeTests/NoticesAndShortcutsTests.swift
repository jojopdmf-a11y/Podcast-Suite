import AppKit
import Foundation
import LilLevelerKit
import SwiftUI
import Testing
@testable import PodLounge

private func privateNoticesDefaults() -> (suite: String, defaults: UserDefaults) {
    let suite = "podparlor.notices-test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (suite, defaults)
}

private func deleteNoticesDefaults(_ suite: String, _ defaults: UserDefaults) {
    defaults.removePersistentDomain(forName: suite)
    defaults.synchronize()
    let plist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/\(suite).plist")
    try? FileManager.default.removeItem(at: plist)
}

@Test func saveShortcutsAreCommandSAndShiftCommandS() {
    #expect(LoungeMenuShortcuts.saveProject.key.character == "s")
    #expect(LoungeMenuShortcuts.saveProject.modifiers == .command)
    #expect(LoungeMenuShortcuts.saveProject.modifiers.contains(.shift) == false)
    #expect(LoungeMenuShortcuts.saveProjectAs.key.character == "s")
    #expect(LoungeMenuShortcuts.saveProjectAs.modifiers == [.command, .shift])
    #expect(LoungeMenuShortcuts.saveProject != LoungeMenuShortcuts.saveProjectAs)
}

@Test func shiftCommandSDoesNotCollideWithAnotherMenuShortcut() {
    let saveAs = LoungeMenuShortcuts.saveProjectAs
    let matches = LoungeMenuShortcuts.all.filter { $0 == saveAs }
    #expect(matches.count == 1)
    #expect(LoungeMenuShortcuts.newProject != saveAs)
    #expect(LoungeMenuShortcuts.openProject != saveAs)
    #expect(LoungeMenuShortcuts.saveProject != saveAs)
    #expect(LoungeMenuShortcuts.backToLounge != saveAs)
    #expect(LoungeMenuShortcuts.fitMinimumWindow != saveAs)
    #expect(LoungeMenuShortcuts.hideApp != saveAs)
}

@Test func hideAppShortcutIsCommandH() {
    #expect(LoungeMenuShortcuts.hideApp.key.character == "h")
    #expect(LoungeMenuShortcuts.hideApp.modifiers == .command)
    #expect(LoungeMenuShortcuts.hideOthers.key.character == "h")
    #expect(LoungeMenuShortcuts.hideOthers.modifiers == [.command, .option])
    #expect(LoungeAppVisibility.hideTitle == "Hide PodParlor")
}

@Test @MainActor func hideMenuEnsureInstallsCommandHHidePodParlor() {
    let menu = NSMenu(title: "PodParlor")
    menu.addItem(withTitle: "About PodParlor", action: nil, keyEquivalent: "")
    menu.addItem(withTitle: "Quit PodParlor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let hide = LoungeAppVisibility.ensure(on: menu)
    #expect(hide?.title == "Hide PodParlor")
    #expect(hide?.keyEquivalent == "h")
    #expect(hide?.keyEquivalentModifierMask == [.command])
    #expect(hide?.action == #selector(NSApplication.hide(_:)))
    #expect(menu.items.contains { $0.title == "Hide Others" && $0.keyEquivalent == "h" })
    #expect(menu.items.contains { $0.title == "Show All" })
    let again = LoungeAppVisibility.ensure(on: menu)
    #expect(again?.title == "Hide PodParlor")
    #expect(menu.items.filter { $0.title == "Hide PodParlor" }.count == 1)
}

@Test func thirdPartyNoticesTextKeepsLameAndRNNoise() {
    #expect(ThirdPartyNoticesText.title == "Third-Party Notices")
    #expect(ThirdPartyNoticesText.body == LAMENotice.summary + "\n\n" + RNNoiseNotice.summary)
    #expect(ThirdPartyNoticesText.body.contains("LAME 3.100"))
    #expect(ThirdPartyNoticesText.body.contains("RNNoise 0.2"))
}

@Test @MainActor func noticesDoneClearsShowThirdPartyNotices() {
    let (suite, defaults) = privateNoticesDefaults()
    defer { deleteNoticesDefaults(suite, defaults) }
    let session = ProjectSession(recentDefaults: defaults)
    session.showThirdPartyNotices = true
    session.dismissThirdPartyNotices()
    #expect(session.showThirdPartyNotices == false)
    #expect(session.showAbout == false)
}

@Test @MainActor func noticesFromTheMenuOpenImmediately() {
    let (suite, defaults) = privateNoticesDefaults()
    defer { deleteNoticesDefaults(suite, defaults) }
    let session = ProjectSession(recentDefaults: defaults)
    session.presentThirdPartyNotices()
    #expect(session.showThirdPartyNotices == true)
    #expect(session.showAbout == false)
}

@Test @MainActor func noticesOpenedFromAboutCloseWithoutRestoringTheAlert() async {
    let (suite, defaults) = privateNoticesDefaults()
    defer { deleteNoticesDefaults(suite, defaults) }
    let session = ProjectSession(recentDefaults: defaults)
    session.showAbout = true
    session.presentThirdPartyNotices(afterAboutAlert: true)
    #expect(session.showAbout == false)
    #expect(session.showThirdPartyNotices == false)
    await waitForNextMainTurn()
    #expect(session.showThirdPartyNotices == true)
    #expect(session.showAbout == false)
    session.dismissThirdPartyNotices()
    #expect(session.showThirdPartyNotices == false)
    #expect(session.showAbout == false)
}

@Test @MainActor func noticesButtonsStayInsideAShortSheet() {
    let (suite, defaults) = privateNoticesDefaults()
    defer { deleteNoticesDefaults(suite, defaults) }
    let session = ProjectSession(recentDefaults: defaults)
    let host = NSHostingView(rootView: ThirdPartyNoticesSheet().environmentObject(session))
    host.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()

    let scroll = noticesScroll(host)
    let rings = noticesFocusRings(host).filter { $0.bounds.width > 8 && $0.bounds.height > 8 }
    #expect(scroll != nil)
    #expect(rings.count == 4)
    guard let scroll else { return }
    let documentHeight = scroll.documentView?.bounds.height ?? 0
    let viewportHeight = scroll.contentView.bounds.height
    #expect(documentHeight > viewportHeight + 20)
    let scrollFrame = scroll.convert(scroll.bounds, to: host)
    for ring in rings {
        let frame = ring.convert(ring.bounds, to: host)
        #expect(host.bounds.insetBy(dx: -1, dy: -1).contains(frame))
        #expect(ring.isDescendant(of: scroll) == false)
        #expect(frame.width > 8)
        #expect(frame.height > 8)
        if host.isFlipped {
            #expect(frame.minY + 1 >= scrollFrame.maxY)
        } else {
            #expect(frame.maxY <= scrollFrame.minY + 1)
        }
    }
}

@Test @MainActor func noticesReturnAndEscapeClearTheFlag() {
    let (suite, defaults) = privateNoticesDefaults()
    defer { deleteNoticesDefaults(suite, defaults) }
    let session = ProjectSession(recentDefaults: defaults)
    session.showThirdPartyNotices = true
    let host = NSHostingView(rootView: ThirdPartyNoticesSheet().environmentObject(session))
    host.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
    let window = NSWindow(contentRect: host.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    window.makeKeyAndOrderFront(nil)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))

    noticesPostKey(window, keyCode: 36, characters: "\r")
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    let returnCleared = session.showThirdPartyNotices == false

    session.showThirdPartyNotices = true
    noticesPostKey(window, keyCode: 53, characters: "\u{1b}")
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    let escapeCleared = session.showThirdPartyNotices == false

    #expect(returnCleared)
    #expect(escapeCleared)
}

/// The About path queues the sheet on the next main-queue turn. Wait for that turn.
@MainActor
private func waitForNextMainTurn() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.async {
            continuation.resume()
        }
    }
}

@MainActor
private func noticesScroll(_ view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for child in view.subviews {
        if let found = noticesScroll(child) { return found }
    }
    return nil
}

@MainActor
private func noticesFocusRings(_ view: NSView) -> [NSView] {
    let own = String(describing: type(of: view)) == "_FocusRingView" ? [view] : []
    return own + view.subviews.flatMap { noticesFocusRings($0) }
}

@MainActor
private func noticesPostKey(_ window: NSWindow, keyCode: UInt16, characters: String) {
    guard let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        characters: characters,
        charactersIgnoringModifiers: characters,
        isARepeat: false,
        keyCode: keyCode
    ) else { return }
    window.sendEvent(event)
}

