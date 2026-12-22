import AppKit
import Foundation
import SwiftUI
import Testing
@testable import PodLounge
@testable import PodLoungeCore

@Test @MainActor func valetSidebarKeepsSelectedVisibleWithTenFiles() throws {
    let tall = try hostedValetSidebar(fileCount: 10, height: 760, workspace: .fixer)
    defer { tall.close() }
    #expect(tall.playCount == 10)
    #expect(tall.actionButtons.count == 5)
    expectFullyVisible(tall.actionButtons.last, in: tall.host)
    expectFullyVisible(tall.importButton, in: tall.host)
    #expect(tall.scrolls == false)
    #expect(tall.gapFromLastPlayToRename > 60)
    #expect(tall.gapFromLastPlayToRename < 120)

    let short = try hostedValetSidebar(fileCount: 10, height: 500, workspace: .fixer)
    defer { short.close() }
    #expect(short.actionButtons.count == 5)
    expectFullyVisible(short.actionButtons.last, in: short.host)
    expectFullyVisible(short.importButton, in: short.host)
    #expect(short.scrolls)
    #expect(short.scrollHeight > 20)
    #expect(short.gapFromScrollToRename > 60)
    #expect(short.gapFromScrollToRename < 120)
}

@Test @MainActor func valetSidebarKeepsSelectedVisibleWithAFewFiles() throws {
    let hosted = try hostedValetSidebar(fileCount: 3, height: 760, workspace: nil)
    defer { hosted.close() }
    #expect(hosted.playCount == 3)
    #expect(hosted.actionButtons.count == 4)
    expectFullyVisible(hosted.actionButtons.last, in: hosted.host)
    #expect(hosted.scrolls == false)
    #expect(hosted.gapFromLastPlayToRename > 60)
    #expect(hosted.gapFromLastPlayToRename < 120)
}

@Test @MainActor func valetColumnHeaderStaysSingleLineWhenTheListScrolls() throws {
    let hosted = try hostedValetSidebar(fileCount: 14, height: 560, workspace: .fixer)
    defer { hosted.close() }
    #expect(hosted.playCount == 14)
    #expect(hosted.scrolls)
    #expect(hosted.scrollHeight > 20)
    #expect(hosted.columnHeaderHeight > 1)
    #expect(hosted.columnHeaderHeight <= 24)
    #expect(hosted.gapFromColumnHeaderToFirstPlay > 0)
    #expect(hosted.gapFromColumnHeaderToFirstPlay <= 16)
    #expect(hosted.actionButtons.count == 5)
    expectFullyVisible(hosted.actionButtons.last, in: hosted.host)
    expectFullyVisible(hosted.importButton, in: hosted.host)
    #expect(hosted.gapFromScrollToRename > 60)
    #expect(hosted.gapFromScrollToRename < 120)
}

@MainActor
private struct HostedValetSidebar {
    let host: NSHostingView<AnyView>
    let window: NSWindow
    let scratch: Scratch
    let defaultsSuite: String
    let defaults: UserDefaults
    let importButton: NSView?
    let playCount: Int
    let actionButtons: [NSView]
    let scrolls: Bool
    let scrollHeight: CGFloat
    let gapFromLastPlayToRename: CGFloat
    let gapFromScrollToRename: CGFloat
    let columnHeaderHeight: CGFloat
    let gapFromColumnHeaderToFirstPlay: CGFloat

    func close() {
        window.contentView = nil
        window.close()
        scratch.cleanup()
        defaults.removePersistentDomain(forName: defaultsSuite)
    }
}

@MainActor
private func hostedValetSidebar(
    fileCount: Int,
    height: CGFloat,
    workspace: WorkspaceID?
) throws -> HostedValetSidebar {
    let scratch = try Scratch()
    let suite = "podlounge-valet-sidebar-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)

    let session = ProjectSession(recentDefaults: defaults)
    let package = try ProjectPackage.create(
        at: scratch.root.appendingPathComponent("Show.podparlor"),
        name: "Show"
    )
    session.package = package
    session.activeWorkspace = workspace
    var urls: [URL] = []
    for index in 1 ... fileCount {
        urls.append(try scratch.file("File \(index).wav", "audio-\(index)"))
    }
    let imported = session.importAudio(urls: urls)
    #expect(imported.count == fileCount)

    let width: CGFloat = 332
    let root = AnyView(
        DepotSidebar()
            .environmentObject(session)
            .environmentObject(session.depotPlayer)
            .frame(width: width, height: height)
    )
    let host = NSHostingView(rootView: root)
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    for _ in 0 ..< 6 {
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    let rings = valetFocusRings(in: host).map { ring -> (NSView, CGRect) in
        (ring, ring.convert(ring.bounds, to: host))
    }
    .sorted { $0.1.minY < $1.1.minY }

    let importButton = rings.first { abs($0.1.height - 30) < 1 && $0.1.minX > 150 }?.0
    let plays = rings.filter { abs($0.1.width - 22) < 1 && abs($0.1.height - 22) < 1 }
    let actionRings = rings.filter { abs($0.1.height - 30) < 1 && $0.1.minX < 80 }
    let actions = actionRings.map(\.0)
    let firstPlay = plays.min { $0.1.minY < $1.1.minY }
    let lastPlay = plays.max { $0.1.maxY < $1.1.maxY }
    let rename = actionRings.first
    let importFrame = rings.first { abs($0.1.height - 30) < 1 && $0.1.minX > 150 }?.1
    let gapFromLastPlay: CGFloat
    if let lastPlay, let rename {
        gapFromLastPlay = rename.1.minY - lastPlay.1.maxY
    } else {
        gapFromLastPlay = 999
    }
    let scroll = valetScrollView(in: host)
    let scrollFrame = scroll.map { $0.convert($0.bounds, to: host) }
    let gapFromScroll: CGFloat
    if let scrollFrame, let rename {
        gapFromScroll = rename.1.minY - scrollFrame.maxY
    } else {
        gapFromScroll = 999
    }
    // NAME / KIND / LENGTH are drawn text, so the hosted AppKit tree has no
    // label views. The header sits in the leftover band between Import Audio
    // and the scrolling rows.
    let columnHeaderHeight: CGFloat
    let gapFromHeaderToFirstPlay: CGFloat
    if let importFrame, let scrollFrame, let firstPlay {
        let headerTop = importFrame.maxY + ValetSidebarLayout.stackSpacing
        let headerBottom = scrollFrame.minY - ValetSidebarLayout.listSpacing
        columnHeaderHeight = headerBottom - headerTop
        gapFromHeaderToFirstPlay = firstPlay.1.minY - headerBottom
    } else {
        columnHeaderHeight = 999
        gapFromHeaderToFirstPlay = 999
    }

    return HostedValetSidebar(
        host: host,
        window: window,
        scratch: scratch,
        defaultsSuite: suite,
        defaults: defaults,
        importButton: importButton,
        playCount: plays.count,
        actionButtons: actions,
        scrolls: scroll != nil,
        scrollHeight: scroll?.bounds.height ?? 0,
        gapFromLastPlayToRename: gapFromLastPlay,
        gapFromScrollToRename: gapFromScroll,
        columnHeaderHeight: columnHeaderHeight,
        gapFromColumnHeaderToFirstPlay: gapFromHeaderToFirstPlay
    )
}

@MainActor
private func expectFullyVisible(_ view: NSView?, in host: NSView) {
    guard let view else {
        #expect(view != nil)
        return
    }
    let frame = view.convert(view.bounds, to: host)
    #expect(frame.width > 1)
    #expect(frame.height > 1)
    #expect(frame.minX >= -1)
    #expect(frame.minY >= -1)
    #expect(frame.maxX <= host.bounds.width + 1)
    #expect(frame.maxY <= host.bounds.height + 1)
}

@MainActor
private func valetFocusRings(in view: NSView) -> [NSView] {
    let own = String(describing: type(of: view)) == "_FocusRingView" ? [view] : []
    return own + view.subviews.flatMap { valetFocusRings(in: $0) }
}

@MainActor
private func valetScrollView(in view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for child in view.subviews {
        if let found = valetScrollView(in: child) { return found }
    }
    return nil
}
