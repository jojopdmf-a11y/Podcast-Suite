import AppKit
import LilLevelerKit
import PodLoungeCore
import SwiftUI

/// File and app menu shortcuts. Save As names Shift itself.
/// `.keyboardShortcut("S")` stays Command-S in the menu: a capital letter does not add Shift.
enum LoungeMenuShortcuts {
    static let newProject = KeyboardShortcut("n", modifiers: .command)
    static let openProject = KeyboardShortcut("o", modifiers: .command)
    static let saveProject = KeyboardShortcut("s", modifiers: .command)
    static let saveProjectAs = KeyboardShortcut("s", modifiers: [.command, .shift])
    static let backToLounge = KeyboardShortcut(.leftArrow, modifiers: [.command])
    /// Quick Check menu. Installed only while UI tests are on.
    static let fitMinimumWindow = KeyboardShortcut("m", modifiers: [.command, .option, .shift])
    static let hideApp = KeyboardShortcut("h", modifiers: .command)
    static let hideOthers = KeyboardShortcut("h", modifiers: [.command, .option])

    static let all: [KeyboardShortcut] = [
        newProject, openProject, saveProject, saveProjectAs, backToLounge, fitMinimumWindow,
        hideApp, hideOthers,
    ]
}

/// Standard macOS Hide / Hide Others / Show All. SwiftUI’s `.commands` block
/// replaces About and never owns `.appVisibility`, so these items are pinned
/// here and again on the AppKit menu if a rebuild drops them.
enum LoungeAppVisibility {
    static let hideTitle = "Hide \(ClubPodNaming.product)"
    static let hideOthersTitle = "Hide Others"
    static let showAllTitle = "Show All"

    @MainActor
    static func hideApp() {
        NSApplication.shared.hide(nil)
    }

    @MainActor
    static func hideOthers() {
        NSApplication.shared.hideOtherApplications(nil)
    }

    @MainActor
    static func showAll() {
        NSApplication.shared.unhideAllApplications(nil)
    }

    /// Puts Hide PodParlor (⌘H), Hide Others, and Show All on `menu` when missing.
    @MainActor
    @discardableResult
    static func ensure(on menu: NSMenu) -> NSMenuItem? {
        if let existing = hideItem(in: menu) {
            if existing.keyEquivalent.lowercased() != "h" {
                existing.keyEquivalent = "h"
                existing.keyEquivalentModifierMask = [.command]
            }
            if existing.action == nil {
                existing.action = #selector(NSApplication.hide(_:))
                existing.target = NSApp
            }
            ensureHideOthers(on: menu)
            ensureShowAll(on: menu)
            return existing
        }
        let hide = NSMenuItem(
            title: hideTitle,
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hide.target = NSApp
        let insertAt = insertionIndex(in: menu)
        menu.insertItem(hide, at: insertAt)
        ensureHideOthers(on: menu)
        ensureShowAll(on: menu)
        return hide
    }

    static func hideItem(in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { item in
            item.title == hideTitle
                || item.title.hasPrefix("Hide ") && item.title != hideOthersTitle
                || item.action == #selector(NSApplication.hide(_:))
        }
    }

    @MainActor
    static func ensureOnMainMenu() {
        guard let main = NSApp.mainMenu else { return }
        let appMenu = main.items.first?.submenu
            ?? main.item(withTitle: ClubPodNaming.product)?.submenu
        guard let appMenu else { return }
        ensure(on: appMenu)
    }

    @MainActor
    private static func ensureHideOthers(on menu: NSMenu) {
        if menu.items.contains(where: { $0.title == hideOthersTitle || $0.action == #selector(NSApplication.hideOtherApplications(_:)) }) {
            if let item = menu.items.first(where: { $0.title == hideOthersTitle }) {
                if item.keyEquivalent.lowercased() != "h" {
                    item.keyEquivalent = "h"
                    item.keyEquivalentModifierMask = [.command, .option]
                }
            }
            return
        }
        let item = NSMenuItem(
            title: hideOthersTitle,
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        item.keyEquivalentModifierMask = [.command, .option]
        item.target = NSApp
        let hideIndex = menu.items.firstIndex(where: { $0.title == hideTitle || $0.action == #selector(NSApplication.hide(_:)) }) ?? (menu.items.count - 1)
        menu.insertItem(item, at: min(hideIndex + 1, menu.items.count))
    }

    @MainActor
    private static func ensureShowAll(on menu: NSMenu) {
        if menu.items.contains(where: { $0.title == showAllTitle || $0.action == #selector(NSApplication.unhideAllApplications(_:)) }) {
            return
        }
        let item = NSMenuItem(
            title: showAllTitle,
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        item.target = NSApp
        let othersIndex = menu.items.firstIndex(where: { $0.title == hideOthersTitle }) ?? (menu.items.count - 1)
        menu.insertItem(item, at: min(othersIndex + 1, menu.items.count))
    }

    private static func insertionIndex(in menu: NSMenu) -> Int {
        if let quit = menu.items.firstIndex(where: { $0.action == #selector(NSApplication.terminate(_:)) || $0.title.hasPrefix("Quit ") }) {
            return quit
        }
        return menu.items.count
    }
}

@main
struct PodLoungeApp: App {
    @NSApplicationDelegateAdaptor(LoungeAppDelegate.self) private var appDelegate
    @StateObject private var session = ProjectSession()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .environmentObject(session.depotPlayer)
                .preferredColorScheme(.dark)
                .onAppear { appDelegate.session = session }
        }
        .defaultSize(width: 1280, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Project") { session.newProject() }
                    .keyboardShortcut(LoungeMenuShortcuts.newProject)
                    .disabled(session.canSwitchProject == false)
                Button("Open Project…") { session.openProject() }
                    .keyboardShortcut(LoungeMenuShortcuts.openProject)
                    .disabled(session.canSwitchProject == false)
                Menu("Open Recent") {
                    if session.recentProjectURLs.isEmpty {
                        Button("None") {}
                            .disabled(true)
                    } else {
                        ForEach(session.recentProjectURLs, id: \.path) { url in
                            Button(recentTitle(url)) { session.openRecent(url) }
                                .disabled(session.canSwitchProject == false)
                        }
                    }
                    Divider()
                    Button("Clear Menu") { session.clearRecentProjects() }
                        .disabled(session.recentProjectURLs.isEmpty)
                }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Project") { session.saveShowingError() }
                    .keyboardShortcut(LoungeMenuShortcuts.saveProject)
                    .disabled(session.package == nil || !session.isDirty)
                Button("Save Project As…") { session.saveAs() }
                    .keyboardShortcut(LoungeMenuShortcuts.saveProjectAs)
                    .disabled(session.package == nil || session.navigationLocked)
            }
            CommandGroup(after: .sidebar) {
                Button("Back to Lounge") { session.leaveWorkspace() }
                    .keyboardShortcut(LoungeMenuShortcuts.backToLounge)
                    .disabled(session.activeWorkspace == nil || session.navigationLocked)
            }
            CommandGroup(replacing: .appInfo) {
                Button("About \(ClubPodNaming.product)") { session.showAbout = true }
                Button("Third-Party Notices") { session.presentThirdPartyNotices() }
            }
            CommandGroup(replacing: .appVisibility) {
                Button(LoungeAppVisibility.hideTitle) { LoungeAppVisibility.hideApp() }
                    .keyboardShortcut(LoungeMenuShortcuts.hideApp)
                Button(LoungeAppVisibility.hideOthersTitle) { LoungeAppVisibility.hideOthers() }
                    .keyboardShortcut(LoungeMenuShortcuts.hideOthers)
                Button(LoungeAppVisibility.showAllTitle) { LoungeAppVisibility.showAll() }
            }
            if UITestMode.enabled {
                CommandMenu("Quick Check") {
                    Button("Fit Minimum Window") {
                        NotificationCenter.default.post(name: .uiTestFitMinimumWindow, object: nil)
                    }
                    .keyboardShortcut(LoungeMenuShortcuts.fitMinimumWindow)
                }
            }
        }

        // Shown from the app menu (Settings… / ⌘,) only. It does not open with the main window.
        Settings {
            LoungeSettingsView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 480, height: 220)
    }

    private func recentTitle(_ url: URL) -> String {
        PackageLayout.projectMenuTitle(for: url)
    }
}

/// Quit from the menu or the Dock. The alert runs here, then the app quits or stays.
@MainActor
final class LoungeAppDelegate: NSObject, NSApplicationDelegate {
    weak var session: ProjectSession? {
        didSet { flushPendingDocuments() }
    }

    /// Finder can deliver a double-click before the window exists.
    private var pendingDocumentURLs: [URL] = []

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session else { return .terminateNow }
        return session.allowQuit() ? .terminateNow : .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LoungeAppVisibility.ensureOnMainMenu()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        session?.refreshRecentProjects()
        LoungeAppVisibility.ensureOnMainMenu()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        pendingDocumentURLs.append(contentsOf: urls)
        flushPendingDocuments()
    }

    private func flushPendingDocuments() {
        guard let session, pendingDocumentURLs.isEmpty == false else { return }
        let urls = pendingDocumentURLs
        pendingDocumentURLs.removeAll()
        session.openExternalDocuments(urls)
    }
}
