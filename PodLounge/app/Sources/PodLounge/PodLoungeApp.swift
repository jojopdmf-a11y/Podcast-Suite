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

    static let all: [KeyboardShortcut] = [
        newProject, openProject, saveProject, saveProjectAs, backToLounge, fitMinimumWindow,
    ]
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

    func applicationDidBecomeActive(_ notification: Notification) {
        session?.refreshRecentProjects()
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
