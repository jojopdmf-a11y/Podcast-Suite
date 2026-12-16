import LilLevelerKit
import PodLoungeCore
import PodStripperKit
import SwiftUI

/// PodStripper aimed at the selected depot file.
struct StripperWorkspaceView: View {
    @EnvironmentObject private var session: ProjectSession
    @StateObject private var model = StripperLoungeModel(chrome: .lounge, suiteName: ClubPodNaming.product)
    @State private var showNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Button("← Lounge") { session.leaveWorkspace() }
                    .buttonStyle(LoungeButtonStyle())
                    .disabled(session.navigationLocked)
                    .accessibilityIdentifier("lounge.back")
                RoomTitleText(workspace: .stripper, size: 18)
                Spacer(minLength: 8)
                StripperLoungeBarExtras(model: model)
                Button("Project Notes") { showNotes = true }
                    .buttonStyle(LoungeButtonStyle())
                    .accessibilityIdentifier("stripper.notes")
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 2)

            StripperRootView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            wire()
            session.sweepAbandonedStripperStaging(keeping: nil)
            refreshInput()
            revealSampleNamingIfAsked()
        }
        .onChange(of: session.selectedAssetID) { _, _ in
            refreshInput()
        }
        .onChange(of: session.package?.rootURL) { _, _ in
            refreshInput()
        }
        .onReceive(session.depotPlayer.$playingAssetID) { _ in
            model.previewEpoch += 1
        }
        .onReceive(session.depotPlayer.$playhead) { _ in
            model.previewEpoch += 1
        }
        .onChange(of: model.namingVisible) { _, _ in
            publishUnaddedSplit()
        }
        .onChange(of: model.namingRows.count) { _, _ in
            publishUnaddedSplit()
        }
        .onChange(of: model.inputTitle) { _, _ in
            publishUnaddedSplit()
        }
        .onDisappear {
            model.stopPreview?()
        }
        .sheet(isPresented: $showNotes) {
            ProjectNotesSheet()
        }
    }

    private func wire() {
        model.makeStagingDirectory = {
            session.sweepAbandonedStripperStaging(keeping: nil)
            guard let package = session.package else {
                throw PackageError.operationFailed("Create or open a project before splitting.")
            }
            return try package.makeStripperStagingDirectory()
        }
        model.onImportExternal = { url in
            session.importStripperSource(url)
        }
        model.onChooseOutsideFolder = {
            session.chooseStripperOutsideFolder(model)
        }
        model.onUseDepot = {
            model.outsideFolder = nil
        }
        model.onShowInFinder = {
            session.revealStripperFinder(model)
        }
        model.onSplitFinished = { job in
            session.presentStripperNaming(job, model: model)
        }
        model.onAddToDepot = {
            session.addStripperTracks(model)
        }
        model.onDiscardNaming = {
            session.discardStripperNaming(model)
        }
        model.onRunningChange = { running in
            session.noteStripperRunning(running)
        }
        model.previewToggle = { url in
            session.toggleStripperPreview(url)
        }
        model.isPreviewing = { url in
            session.isStripperPreviewing(url)
        }
        model.previewSeek = { time in
            session.depotPlayer.seek(to: time)
        }
        model.previewPlayhead = {
            session.depotPlayer.playhead
        }
        model.stopPreview = {
            session.stopDepotPlayback()
        }
        publishUnaddedSplit()
    }

    private func publishUnaddedSplit() {
        guard model.namingVisible, model.namingRows.isEmpty == false else {
            session.clearUnaddedStripperSplit()
            return
        }
        let name = model.inputTitle
        let count = model.namingRows.count
        session.setUnaddedStripperSplit(
            sourceName: name,
            trackCount: count,
            add: {
                session.addStripperTracks(model)
                return model.namingVisible == false
            },
            discard: {
                session.discardStripperNaming(model)
            }
        )
    }

    private func refreshInput() {
        guard session.stripperRunning == false else { return }
        guard let package = session.package else {
            model.inputURL = nil
            model.inputTitle = ""
            model.inputDetail = "Open a project, then pick a file in TheValet."
            return
        }
        guard let id = session.selectedAssetID,
              let asset = session.assets.first(where: { $0.id == id })
        else {
            model.inputURL = nil
            model.inputTitle = ""
            model.inputDetail = "Select a file in TheValet to split."
            return
        }
        guard session.health(of: asset) == .present, let url = try? package.resolvedURL(for: asset) else {
            model.inputURL = nil
            model.inputTitle = asset.displayName
            model.inputDetail = "That file is missing from TheValet."
            return
        }
        model.inputURL = url
        model.inputTitle = asset.displayName
        model.inputDetail = ""
    }

    private func revealSampleNamingIfAsked() {
        guard UITestMode.argument("-UITestRevealNaming") == "1" else { return }
        let tracks = [
            URL(fileURLWithPath: "/tmp/Speaker_1.wav"),
            URL(fileURLWithPath: "/tmp/Speaker_2.wav"),
            URL(fileURLWithPath: "/tmp/Music_and_SFX.wav"),
        ]
        let drafts = StripperNaming.drafts(sourceDisplayName: "Episode.wav", splitIndex: 1, tracks: tracks)
        model.namingRows = drafts.map {
            StripperEditableTrack(id: $0.id, sourceURL: $0.sourceURL, roleLabel: $0.roleLabel, displayName: $0.displayName)
        }
        model.namingVisible = true
    }
}
