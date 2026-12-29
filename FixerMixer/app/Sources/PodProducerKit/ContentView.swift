import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var session: MixerSession
    var chrome: ProducerChrome = .application
    var onAddSelectedDepot: (() -> Void)? = nil
    var onImportURLs: (([URL]) -> Void)? = nil
    /// Lounge groups playback over the waveform and track buttons over DSP. Standalone leaves this off.
    var splitTopBar: Bool = false
    /// Lounge passes PodParlor. Standalone keeps ClubPod.
    var suiteName: String = CougarCalcBrand.suiteName
    @State private var isDropTargeted = false
    @State private var spaceMonitor: Any?
    @State private var deskFocusMonitor: Any?
    @State private var hostWindow = DeskHostWindow()
    /// Hidden only while `session.allowHidingDSP` is on. A new mixer starts with the panel shown.
    @State private var dspHidden = false
    @State private var showAbout = false
    @State private var showExport = false
    @State private var exportItems: [MixerExportItem] = []
    @State private var exportFolder: URL?
    @State private var exportSampleRate: MixerBounceRate = .native
    @State private var exportFormat: MixerBounceFormat = .wav16
    @State private var waveformScope = DeckWaveformScope()
    @State private var reorderStrips = false
    @State private var reorderDropID: Int?
    @State private var confirmRemoveStrip = false
    @State private var showInputPicker = false
    /// Voice-strip fader block, so stereo beds use the same throw.
    @State private var voiceFaderSectionHeight: CGFloat = VerticalFader.minSectionHeight
    /// Link-gap center in the strip cluster. Negative until the first layout.
    @State private var linkGapMidY: CGFloat = -1

    /// Half/half seam control between adjacent mono strips (no gutter).
    private static let monoLinkSeamWidth: CGFloat = 36
    private static let monoLinkSeamHeight: CGFloat = 22
    /// Content height that fits a voice strip at `VerticalFader.minTravel`.
    /// Measured from the live layout: chrome outside the desk 80, one-track
    /// waveform 140, column spacing 10, strip 556, cluster padding 8.
    /// 80 + 140 + 10 + 556 + 8 = 794. The 600 pt DSP floor is inside this.
    private static let minimumContentHeight: CGFloat = 794
    private static let stripColumnSpacing: CGFloat = DeckWaveformColumn.spacing

    var body: some View {
        applyOverlays(deskWithEvents)
    }

    /// Split out of `body` so the compiler type-checks it in reasonable time.
    private var deskWithEvents: some View {
        ZStack {
            MixerTheme.windowBackground.ignoresSafeArea()
            RadialGradient(
                colors: [MixerTheme.cyan.opacity(0.06), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 500
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                deskColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.kitLounge, chrome == .lounge)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .background {
            if chrome == .lounge {
                DeskHostWindowReader(host: hostWindow)
            }
        }
        // Min height keeps the fader throw usable and the DSP column on screen.
        .frame(
            minWidth: 960,
            idealWidth: 1100,
            maxWidth: .infinity,
            minHeight: session.capAllTracksWaveform ? 240 : Self.minimumContentHeight,
            idealHeight: 820,
            maxHeight: .infinity,
            alignment: .top
        )
        .preferredColorScheme(.dark)
        .onAppear(perform: startSession)
        .onChange(of: session.hasSession) { _, open in
            if open {
                dspHidden = false
                session.refreshInputDevices()
            }
        }
        .onChange(of: session.selectedInputUID) { _, _ in
            session.adoptInterfaceSampleRateIfEmpty()
        }
        .onDisappear(perform: endAppearance)
        .onReceive(NotificationCenter.default.publisher(for: .cougarCalcShowAbout), perform: showAboutFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerUpdateMix), perform: updateMixFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerSaveMix), perform: saveMixFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerLoadMix), perform: loadMixFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerAddStrip), perform: addStripFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerRemoveStrip), perform: removeStripFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerToggleReorder), perform: toggleReorderFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerImportFolder), perform: importFolderFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerImportFiles), perform: importFilesFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerExport), perform: exportFromMenu)
        .onReceive(NotificationCenter.default.publisher(for: .fixerMixerPickInput), perform: pickInputFromMenu)
    }

    /// Pop-ups and sheets, kept apart from the desk layout for the same reason.
    private func applyOverlays<V: View>(_ content: V) -> some View {
        content
        .background {
            // Standalone keeps one shortcut for the whole desk. Lounge Space is
            // only the key monitor below. A second shortcut here fires again
            // after that monitor stops a take, and playback then starts at 0:00.
            if chrome != .lounge {
                Button("Play or pause") {
                    session.togglePlay()
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(session.isRecording || !session.hasSession)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
        }
        .popover(isPresented: $showInputPicker, arrowEdge: .top) {
            inputDeviceMenuContent
                .padding(12)
                .frame(minWidth: 280)
        }
        .confirmationDialog(
            removeDialogTitle,
            isPresented: $confirmRemoveStrip,
            titleVisibility: .visible
        ) {
            Button(removeDialogConfirm, role: .destructive) {
                session.removeEmptyStrip(session.selectedChannelID)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeDialogMessage)
        }
        .sheet(isPresented: $showAbout) {
            AboutSupportPanel(
                appName: DeckWordmark.joined,
                tagline: "Record a strip, punch a cough, mix — still not an editor",
                accent: MixerTheme.cyan,
                suiteName: suiteName,
                loungeLabels: chrome == .lounge
            )
        }
        .sheet(isPresented: $showExport) {
            MixerExportSheet(
                items: $exportItems,
                folder: $exportFolder,
                nativeSampleRate: session.sampleRate,
                sampleRate: $exportSampleRate,
                format: $exportFormat,
                showsFolderChooser: !session.exportIntoValet,
                confirmTitle: chrome == .lounge ? DeckLoungeExportLabel.header : "EXPORT",
                onCancel: { showExport = false },
                onExport: {
                    showExport = false
                    if let exportFolder {
                        session.bounce(
                            items: exportItems,
                            folder: exportFolder,
                            sampleRate: exportSampleRate,
                            format: exportFormat
                        )
                    }
                }
            )
            .environment(\.kitLounge, chrome == .lounge)
        }
    }

    private func showAboutFromMenu(_: Notification) { showAbout = true }
    private func updateMixFromMenu(_: Notification) { session.updateMix() }
    private func saveMixFromMenu(_: Notification) { session.saveMix() }
    private func loadMixFromMenu(_: Notification) { pickMixFile() }
    private func addStripFromMenu(_: Notification) { newTrack() }
    private func newTrack() {
        guard !session.isRecording else { return }
        session.newTrack()
    }
    private func removeStripFromMenu(_: Notification) {
        guard session.hasSession, !session.isRecording, session.canRemoveStrip(session.selectedChannelID) else { return }
        confirmRemoveStrip = true
    }
    private func toggleReorderFromMenu(_: Notification) {
        reorderStrips = ProducerTrackControls.toggledReorder(
            reorderStrips,
            hasSession: session.hasSession,
            isRecording: session.isRecording
        )
    }
    private func importFolderFromMenu(_: Notification) { pickFolder() }
    private func importFilesFromMenu(_: Notification) { pickFiles(append: session.hasSession) }
    private func exportFromMenu(_: Notification) {
        guard DeckExportAccess.canPresent(
            blocksWhileRecording: chrome == .lounge,
            hasSession: session.hasSession,
            frameCount: session.frameCount,
            isRecording: session.isRecording,
            isBouncing: session.isBouncing
        ) else { return }
        exportItems = session.makeExportItems(mixOnly: session.exportIntoValet)
        exportFolder = session.suggestedExportFolder()
        exportSampleRate = .native
        exportFormat = .wav16
        showExport = true
    }
    private func pickInputFromMenu(_: Notification) {
        guard session.prepareForInputSelection() else {
            showInputPicker = false
            return
        }
        showInputPicker = true
    }

    private func endAppearance() {
        let recordingInLounge = chrome == .lounge && session.isRecording
        if !recordingInLounge {
            session.engine.stop()
        }
        removeSpacebarMonitor()
        removeDeskFocusMonitor()
    }

    private func startSession() {
        session.bindEngine()
        installSpacebarMonitor()
        installDeskFocusMonitor()
        DeckTextFocus.resignKeyWindow()
        // Layout checks only, and only while -UITestMode is on. A normal launch leaves the desk alone.
        guard chrome == .lounge, CommandLine.arguments.contains("-UITestMode") else { return }
        if CommandLine.arguments.contains("-UITestHideDSP") {
            dspHidden = true
        }
        if CommandLine.arguments.contains("-UITestAllTracks") {
            waveformScope.showAll()
        }
    }

    private func installSpacebarMonitor() {
        guard spaceMonitor == nil else { return }
        let lounge = chrome == .lounge
        let host = hostWindow
        spaceMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak session] event in
            // Space = play/pause (keyCode 49). Only skip while actively editing text.
            guard event.keyCode == 49 else { return event }
            if lounge {
                // Settings and other windows keep the key. A repeat of the key
                // that just stopped a take must not start playback.
                guard DeskEventScope.isOwnWindow(event.window, host: host.window),
                      event.window?.isKeyWindow == true else { return event }
                if DeckTextFocus.isActivelyEditing(event.window?.firstResponder) { return event }
                if event.isARepeat { return nil }
            } else if DeckTextFocus.isActivelyEditing(NSApp.keyWindow?.firstResponder) {
                return event
            }
            guard let session, !session.isBouncing else { return event }
            if session.isRecording || session.frameCount > 0 {
                if lounge {
                    session.loungeTransportSpacebar()
                } else {
                    session.togglePlay()
                }
                return nil
            }
            return event
        }
    }

    private func removeSpacebarMonitor() {
        if let spaceMonitor {
            NSEvent.removeMonitor(spaceMonitor)
            self.spaceMonitor = nil
        }
    }

    /// Clicks on the desk leave a name field so the next Space can play. A text field keeps the click.
    /// In the Lounge this desk is only TheDecks, and Project Notes is a sheet on top of it.
    /// Resigning on a sheet click clears the notes caret. Standalone sheets keep the old path.
    private func installDeskFocusMonitor() {
        guard deskFocusMonitor == nil else { return }
        let lounge = chrome == .lounge
        let host = hostWindow
        deskFocusMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if lounge {
                // Same rule as the project-name monitor: Settings is another
                // window, and a sheet click must not clear Project Notes.
                guard DeskEventScope.isOwnWindow(event.window, host: host.window) else { return event }
                if event.window?.isSheet == true || event.window?.sheetParent != nil {
                    return event
                }
            }
            guard let content = event.window?.contentView else { return event }
            let point = content.convert(event.locationInWindow, from: nil)
            let hit = content.hitTest(point)
            if DeckTextFocus.hitIsTextInput(hit) { return event }
            DeckTextFocus.resign(in: event.window)
            return event
        }
    }

    private func removeDeskFocusMonitor() {
        if let deskFocusMonitor {
            NSEvent.removeMonitor(deskFocusMonitor)
            self.deskFocusMonitor = nil
        }
    }

    /// Waveform over the strips, or the empty drop zone. The Lounge splits the header only while a mixer is open.
    private var deskColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if splitTopBar, session.hasSession {
                loungeHeader
                openDesk
            } else {
                header
                if session.hasSession {
                    openDesk
                } else {
                    dropZone
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var openDesk: some View {
        Group {
            if session.capAllTracksWaveform {
                loungeScrollingDesk
            } else {
                sessionDesk
                    .frame(maxWidth: .infinity, minHeight: SelectedChannelPanel.minimumHeight, maxHeight: .infinity)
            }
        }
    }

    /// The waveform stays at two or three lanes. If the strips still do not fit, this room
    /// scrolls so the fader, meters, and pan can be reached. The clear color takes the
    /// space the window actually gave us. The scroll view is locked to that size, so a
    /// tall strip scrolls instead of stretching the desk and getting clipped.
    private var loungeScrollingDesk: some View {
        GeometryReader { geo in
            let floor = ChannelStripBayFloor.points(
                showsRemoveButton: session.hideStripRemoveButton == false,
                compact: session.compactLoungeStrips
            )
            let fit = DeckWaveformColumn.loungeFit(viewport: geo.size.height, bayFloor: floor)
            let stripColumn = fit.wave + Self.stripColumnSpacing + fit.row
            let column = max(stripColumn, dspPanelVisible ? DeckWaveformColumn.panelFloor : 0)
            let scrolls = column > geo.size.height + 0.5
            ScrollView(.vertical) {
                fittedSessionDesk(fit, column: column)
                    .frame(width: max(0, geo.size.width), alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(DeckLegacyScroller(shows: scrolls))
            }
            .scrollIndicators(scrolls ? .visible : .hidden, axes: .vertical)
            .scrollDisabled(scrolls == false)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: max(0, geo.size.width), height: max(0, geo.size.height), alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("decks.scrollDesk")
    }

    /// SwiftUI's overlay scroller fades out. The Lounge desk keeps a real scrollbar
    /// when the strips are taller than the room, so the pan can be reached with the mouse.
    private struct DeckLegacyScroller: NSViewRepresentable {
        var shows: Bool

        func makeNSView(context: Context) -> NSView { NSView() }

        func updateNSView(_ nsView: NSView, context: Context) {
            let shows = shows
            DispatchQueue.main.async {
                guard let scroll = nsView.enclosingScrollView else { return }
                scroll.hasVerticalScroller = shows
                scroll.autohidesScrollers = shows == false
                if shows {
                    scroll.scrollerStyle = .legacy
                    scroll.verticalScroller?.scrollerStyle = .legacy
                }
            }
        }
    }

    private func fittedSessionDesk(_ fit: DeckWaveformColumn.LoungeFit, column: CGFloat) -> some View {
        let row = max(fit.row, column - Self.stripColumnSpacing - fit.wave)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: Self.stripColumnSpacing) {
                waveformSlot(height: fit.wave)
                stripBay
                    .frame(maxWidth: .infinity)
                    .frame(height: row)
            }
            .frame(maxWidth: .infinity, alignment: .top)

            if dspPanelVisible {
                selectedChannelPane
                    .frame(height: column, alignment: .top)
            }

            masterStrip
                .frame(height: column, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .frame(height: column, alignment: .top)
    }

    private var loungeHeader: some View {
        DeckLoungeHeader(
            session: session,
            reorderStrips: reorderStrips,
            dspPanelVisible: dspPanelVisible,
            showDSPButton: session.allowHidingDSP && dspHidden,
            onBackToTop: { session.loungeTransportBackToStart() },
            onTogglePlay: { session.loungeTransportToggle() },
            onStop: { session.loungeTransportStop() },
            onStandby: { session.toggleRecordStandby() },
            onRecord: { session.toggleRecord() },
            onNewTrack: { newTrack() },
            onRemoveTrack: { removeStripFromMenu(Notification(name: .fixerMixerRemoveStrip)) },
            onToggleReorder: { toggleReorderFromMenu(Notification(name: .fixerMixerToggleReorder)) },
            onInput: {
                NotificationCenter.default.post(name: ProducerTrackControls.inputDeviceNotification, object: nil)
            },
            onAddSelected: { onAddSelectedDepot?() },
            onExport: { exportFromMenu(Notification(name: .fixerMixerExport)) },
            onShowDSP: { showDSP() }
        )
    }

    private var dspPanelVisible: Bool {
        DeckDSPChrome(allowHiding: session.allowHidingDSP, hidden: dspHidden).panelVisible
    }

    private func hideDSP() {
        var chrome = DeckDSPChrome(allowHiding: session.allowHidingDSP, hidden: dspHidden)
        chrome.hide()
        dspHidden = chrome.hidden
    }

    private func showDSP() {
        var chrome = DeckDSPChrome(allowHiding: session.allowHidingDSP, hidden: dspHidden)
        chrome.show()
        dspHidden = chrome.hidden
    }

    private func revealDSPOnSelect() {
        var chrome = DeckDSPChrome(allowHiding: session.allowHidingDSP, hidden: dspHidden)
        chrome.selectChannel()
        dspHidden = chrome.hidden
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if chrome == .application {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 0) {
                        Text(DeckWordmark.quiet)
                            .font(.system(size: 18, weight: .medium, design: .rounded))
                            .foregroundStyle(MixerTheme.cyan.opacity(0.55))
                        Text(DeckWordmark.name)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(MixerTheme.cyan)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(DeckWordmark.joined)
                    Text(CougarCalcBrand.versionLabel)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(MixerTheme.lime)
                }
                .fixedSize()
            } else {
                Text(CougarCalcBrand.versionLabel)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(MixerTheme.lime)
                    .lineLimit(1)
                    .fixedSize()
            }
            if chrome == .application {
                ProducerStatusCluster(
                    status: session.status,
                    progress: session.busyProgress,
                    progressLabel: session.busyProgressLabel,
                    showMicrophoneSettings: session.microphoneSettingsVisible,
                    hint: DeckStatusCopy.hint(lounge: false),
                    onOpenMicrophoneSettings: { session.openMicrophoneSettings() }
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                Spacer(minLength: 8)
            }
            // One row when it fits. A tight window stacks the track buttons above Play / Standby / Record
            // so those three stay on screen.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    trackControls
                    sessionControls
                }
                VStack(alignment: .trailing, spacing: 4) {
                    trackControls
                    sessionControls
                }
            }
            .layoutPriority(1)
        }
    }

    private var sessionControls: some View {
        HStack(spacing: 6) {
            if session.hasSession {
                if onAddSelectedDepot != nil, session.addSelectedLivesInValet == false {
                    deskButton(
                        "ADD SELECTED",
                        identifier: "fixer.addSelected",
                        enabled: !session.isRecording,
                        help: "Add the file selected in TheValet. A mono file becomes a speaker strip. A stereo file becomes a music strip."
                    ) { onAddSelectedDepot?() }
                }
                if chrome == .lounge {
                    LoungeTransportStrip(
                        isPlaying: session.loungeTimelinePlaying,
                        current: session.loungeTransportSeconds(session.playheadFrame),
                        total: session.loungeTransportSeconds(session.frameCount),
                        cyan: MixerTheme.cyan,
                        text: MixerTheme.textPrimary,
                        field: MixerTheme.bgBottom,
                        ink: MixerTheme.bgBottom,
                        buttonsEnabled: !session.isRecording,
                        onBack: { session.loungeTransportBackToStart() },
                        onPlayPause: { session.loungeTransportToggle() },
                        onStop: { session.loungeTransportStop() }
                    )
                    DeckSampleRateReadout(sampleRate: session.sampleRate)
                } else {
                    deskButton("BACK TO TOP", help: "Jump to the start of the timeline") {
                        session.restartPlay()
                    }
                    Button {
                        session.togglePlay()
                    } label: {
                        Text(session.isPlaying && !session.isRecording && !session.isRecordStandby ? "PAUSE" : "PLAY")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .lineLimit(1)
                    }
                    .buttonStyle(MixerPrimaryButtonStyle(compact: true))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(session.isRecording)
                    .help(
                        session.isRecording
                            ? "Spacebar stops Record"
                            : (session.isRecordStandby ? "Spacebar leaves Standby" : "Spacebar toggles play/pause")
                    )
                    DeckSampleRateReadout(sampleRate: session.sampleRate)
                }
                Button(LoungeFace.buttonTitle("STANDBY", lounge: chrome == .lounge)) { session.toggleRecordStandby() }
                    .buttonStyle(MixerStandbyButtonStyle(engaged: session.isRecordStandby))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(session.isBouncing || session.isRecording)
                    .help("Live input meters on armed strips — does not write takes. Record starts tape. Monitor mics on your interface.")
                if session.isRecording {
                    Button(LoungeFace.buttonTitle("STOP REC", lounge: chrome == .lounge)) { session.toggleRecord() }
                        .buttonStyle(MixerRecordButtonStyle())
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(session.isBouncing)
                        .help(chrome == .lounge
                            ? "Stop recording. The take is renamed into TheValet. Back to Lounge does not stop a take."
                            : "Stop recording. TheDecks writes WAV takes into the session folder on the Desktop.")
                } else {
                    deskButton(
                        "RECORD",
                        enabled: !session.isBouncing,
                        help: "Records every speaker strip that has an IN. Overwrites from the playhead. Monitor mics on your interface — TheDecks does not play the mic back. Standby is optional."
                    ) { session.toggleRecord() }
                }
                if session.isRecording {
                    Text("Dropouts: \(session.recordDropouts)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(session.recordDropouts > 0 ? Color.red : MixerTheme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            } else {
                deskButton("ABOUT", help: "About TheDecks") { showAbout = true }
                deskButton("LOAD MIX…", help: "Load a saved mix") { pickMixFile() }
            }
        }
    }

    private var trackControls: some View {
        HStack(spacing: 6) {
            deskButton(
                "NEW TRACK",
                identifier: "decks.newTrack",
                label: ProducerTrackControls.newTrackTitle,
                enabled: !session.isRecording,
                help: "Adds an empty speaker strip. If the mixer is not open yet, this starts it and adds the strip. Arm IN, then Record."
            ) { newTrack() }
            deskButton(
                "REMOVE TRACK",
                identifier: "decks.removeTrack",
                label: ProducerTrackControls.removeTrackTitle,
                enabled: !session.isRecording && session.canRemoveStrip(session.selectedChannelID),
                help: session.allowRemovingTracksWithAudio
                    ? "Removes the selected track. Asks first if it has audio."
                    : "Removes the selected empty speaker strip. Strips that already have audio stay."
            ) { removeStripFromMenu(Notification(name: .fixerMixerRemoveStrip)) }
            Button { toggleReorderFromMenu(Notification(name: .fixerMixerToggleReorder)) } label: {
                Text(LoungeFace.buttonTitle("REORDER", lounge: chrome == .lounge))
                    .font(.system(size: chrome == .lounge ? LoungeFace.buttonFontSize : 11, weight: chrome == .lounge ? .semibold : .bold, design: chrome == .lounge ? .default : .rounded))
                    .lineLimit(1)
            }
            .buttonStyle(MixerGhostButtonStyle(engaged: reorderStrips))
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!session.hasSession || session.isRecording)
            .accessibilityIdentifier("decks.reorder")
            .accessibilityLabel(ProducerTrackControls.reorderTitle)
            .help(reorderStrips ? "Reorder is on. Drag strips, then click Reorder again." : "Turn on drag-to-reorder for the strips.")
            deskButton(
                ProducerTrackControls.inputDeviceButtonTitle,
                identifier: "decks.inputDevice",
                label: ProducerTrackControls.inputDeviceTitle,
                enabled: !session.isRecording,
                help: "Choose the audio interface TheDecks records from. With no session yet, this opens an empty mixer and then the list."
            ) {
                NotificationCenter.default.post(name: ProducerTrackControls.inputDeviceNotification, object: nil)
            }
        }
    }

    private func deskButton(
        _ title: String,
        identifier: String? = nil,
        label: String? = nil,
        enabled: Bool = true,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(LoungeFace.buttonTitle(title, lounge: chrome == .lounge))
                .font(.system(size: chrome == .lounge ? LoungeFace.buttonFontSize : 11, weight: chrome == .lounge ? .semibold : .bold, design: chrome == .lounge ? .default : .rounded))
                .lineLimit(1)
        }
        .buttonStyle(MixerGhostButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!enabled)
        .help(help)
        .modifier(DeckButtonIdentity(identifier: identifier, label: label))
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(MixerTheme.panel)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isDropTargeted ? MixerTheme.lime : MixerTheme.cyan.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1.4, dash: [7, 6])
                )
                .shadow(color: MixerTheme.cyan.opacity(0.35), radius: 8)
            VStack(spacing: 10) {
                Image(systemName: "rectangle.stack.badge.play")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(MixerTheme.cyan)
                Text("DROP AUDIO OR A TheStrip FOLDER")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(MixerTheme.textPrimary)
                if chrome != .lounge {
                    Text("Any WAV, AIFF, MP3, M4A… becomes a channel — mono files are speakers (up to 8), stereo files are beds (up to 2). A _speakers folder still builds the TheStrip layout. New Track adds one empty speaker strip.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(MixerTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                Button(LoungeFace.buttonTitle("NEW SESSION", lounge: chrome == .lounge)) { session.newRecordSession() }
                    .buttonStyle(MixerPrimaryButtonStyle())
                    .padding(.top, 6)
                    .help("Empty mixer, no tracks. New Track adds one empty speaker strip. Arm IN, then Record. Monitor through your interface.")
                if let onAddSelectedDepot, session.addSelectedLivesInValet == false {
                    Button(LoungeFace.buttonTitle("ADD SELECTED", lounge: chrome == .lounge)) { onAddSelectedDepot() }
                        .buttonStyle(MixerPrimaryButtonStyle())
                        .accessibilityIdentifier("fixer.addSelected")
                        .help("Add the file selected in TheValet. A mono file becomes a speaker strip. A stereo file becomes a music strip.")
                }
                if chrome == .application {
                    Button("CHOOSE FOLDER…") { pickFolder() }
                        .buttonStyle(MixerGhostButtonStyle())
                }
                Button(LoungeFace.buttonTitle("CHOOSE FILES…", lounge: chrome == .lounge)) { pickFiles(append: false) }
                    .buttonStyle(MixerGhostButtonStyle())
                    .help("Pick one or more audio files. Mono → speaker (up to 8); stereo → bed (up to 2).")
                Button(LoungeFace.buttonTitle("LOAD MIX…", lounge: chrome == .lounge)) { pickMixFile() }
                    .buttonStyle(MixerGhostButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 280)
    }

    /// Waveform over the strips; selected-channel DSP and master share the column to the right.
    /// Hiding DSP drops only that column. The Master strip stays, and the waveform uses the width.
    private var sessionDesk: some View {
        HStack(alignment: .top, spacing: 10) {
            stripColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if dspPanelVisible {
                selectedChannelPane
                    .frame(maxHeight: .infinity, alignment: .top)
                    .layoutPriority(1)
            }

            masterStrip
                .layoutPriority(1)
        }
    }

    /// Waveform keeps its height until the strip would drop below its minimum.
    /// All Tracks then scrolls in a shorter box so the fader, meters, and the
    /// rows under them stay on screen.
    private var stripColumn: some View {
        GeometryReader { geo in
            let fit = DeckWaveformColumn.columnHeights(
                available: max(0, geo.size.height),
                showAllTracks: waveformScope.showAllTracks,
                capAllTracks: session.capAllTracksWaveform
            )
            VStack(alignment: .leading, spacing: Self.stripColumnSpacing) {
                waveformSlot(height: fit.wave)
                stripBay
                    .frame(maxWidth: .infinity)
                    .frame(height: fit.bay)
            }
        }
    }

    @ViewBuilder
    private func waveformSlot(height: CGFloat) -> some View {
        let pane = waveformPane
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
        if session.capAllTracksWaveform {
            pane.clipped()
        } else {
            pane
        }
    }

    @ViewBuilder
    private var waveformPane: some View {
        if waveformScope.showAllTracks {
            OverviewWaveformView(
                lanes: session.waveformLanes,
                playhead: session.playheadNormalized,
                currentTime: formatTime(session.playheadFrame),
                duration: formatTime(session.frameCount),
                onSeek: { session.seekNormalized($0) },
                onFocusLane: { focusChannel($0) },
                onShowOne: { waveformScope.showOne() },
                locksToParent: session.capAllTracksWaveform
            )
        } else {
            TimelineWaveformView(
                peaks: session.waveformDetailPeaks.isEmpty ? session.waveformPeaks : session.waveformDetailPeaks,
                playhead: session.playheadNormalized,
                channelName: session.selectedChannelName,
                currentTime: formatTime(session.playheadFrame),
                duration: formatTime(session.frameCount),
                muteSpans: session.selectedMuteSpansNormalized,
                peakBinFrames: session.waveformDetailBinFrames,
                frameCount: session.frameCount,
                onSeek: { session.seekNormalized($0) },
                onPaintMute: { session.paintMute(normalizedFrom: $0, to: $1) },
                onClearMute: { session.clearMute(normalizedFrom: $0, to: $1) },
                onShowAllTracks: { waveformScope.showAll() }
            )
            .id(session.sourceFolder?.path ?? "empty")
        }
    }

    /// Strips fill this bay from the top. Fader travel absorbs the height; the rest of
    /// the strip stays put. Extra channels scroll sideways.
    private var stripBay: some View {
        GeometryReader { geo in
            let cluster = mixerClusterWidth
            ScrollView(.horizontal, showsIndicators: cluster > geo.size.width + 1) {
                stripCluster
                    .frame(height: max(0, geo.size.height), alignment: .top)
            }
            .frame(width: max(0, geo.size.width), height: max(0, geo.size.height))
        }
    }

    private var stripCluster: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(session.displayChannelOrder.enumerated()), id: \.element) { index, id in
                    stripView(for: id)
                    // Tiny gap only before a non-linkable neighbor (e.g. stereo bed).
                    if shouldGapAfterStrip(at: index) {
                        Color.clear.frame(width: 8)
                    }
                }
            }
            .padding(.vertical, 4)

            ForEach(monoLinkSeamIndices, id: \.self) { index in
                let order = session.displayChannelOrder
                let leftID = order[index]
                let rightID = order[index + 1]
                monoLinkSeamButton(leftID: leftID, rightID: rightID)
                    .offset(
                        x: linkSeamCenterX(afterStripIndex: index) - Self.monoLinkSeamWidth / 2,
                        y: linkGapMidY - Self.monoLinkSeamHeight / 2
                    )
                    .opacity(linkGapMidY >= 0 ? 1 : 0)
            }
        }
        .coordinateSpace(name: "stripCluster")
        .onPreferenceChange(StripFaderSectionKey.self) { height in
            guard height > 1, abs(height - voiceFaderSectionHeight) > 0.5 else { return }
            voiceFaderSectionHeight = height
        }
        .onPreferenceChange(StripLinkGapKey.self) { y in
            guard y >= 0, abs(y - linkGapMidY) > 0.5 else { return }
            linkGapMidY = y
        }
    }

    /// Speaker + stereo strips only (master stays pinned at the side). Extra strips scroll sideways.
    private var mixerClusterWidth: CGFloat {
        let order = session.displayChannelOrder
        let channels = order.count
        var softGaps = 0
        for i in 0..<max(0, channels - 1) {
            if shouldGapAfterStrip(at: i) { softGaps += 1 }
        }
        return CGFloat(channels) * ChannelStripView.stripWidth
            + CGFloat(softGaps) * 8
    }

    /// Indices `i` where `order[i]` and `order[i+1]` are both mono speakers (LINK seam).
    private var monoLinkSeamIndices: [Int] {
        let order = session.displayChannelOrder
        var result: [Int] = []
        for i in 0..<max(0, order.count - 1) {
            if monoLinkNeighbor(after: i) != nil {
                result.append(i)
            }
        }
        return result
    }

    /// Soft gap when the next strip is not a linkable mono pair (beds / end of row).
    private func shouldGapAfterStrip(at index: Int) -> Bool {
        let order = session.displayChannelOrder
        guard index + 1 < order.count else { return false }
        return monoLinkNeighbor(after: index) == nil
    }

    /// X center of the seam after strip `index`, accounting for soft gaps before it.
    private func linkSeamCenterX(afterStripIndex index: Int) -> CGFloat {
        var x = ChannelStripView.stripWidth * CGFloat(index + 1)
        for i in 0..<index where shouldGapAfterStrip(at: i) {
            x += 8
        }
        return x
    }

    /// Next display id when both this strip and the following are mono speakers.
    private func monoLinkNeighbor(after index: Int) -> Int? {
        let order = session.displayChannelOrder
        guard index >= 0, index + 1 < order.count else { return nil }
        let a = order[index]
        let b = order[index + 1]
        guard session.voices.contains(where: { $0.id == a }),
              session.voices.contains(where: { $0.id == b }) else { return nil }
        return b
    }

    @ViewBuilder
    private func monoLinkSeamButton(leftID: Int, rightID: Int) -> some View {
        let linked = session.voices.first(where: { $0.id == leftID })?.linkedPeerID == rightID
            && session.voices.first(where: { $0.id == rightID })?.linkedPeerID == leftID
        let leftBusy = session.isMonoLinked(leftID) && !linked
        let rightBusy = session.isMonoLinked(rightID) && !linked
        let canToggle = linked || (!leftBusy && !rightBusy)
        let lit = linked
        let dark = !canToggle

        Button {
            session.toggleMonoLink(between: leftID, and: rightID)
        } label: {
            DSPBevelPillLabel(
                title: "link",
                lit: lit && !dark,
                kind: .lime,
                fontSize: 9,
                fixedSize: CGSize(width: Self.monoLinkSeamWidth, height: Self.monoLinkSeamHeight)
            )
            .opacity(dark ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!canToggle || session.isRecording)
        .help(
            linked
                ? "Unlink these speakers. DSP + fader + mute stay at the last shared values; solo/pan stay independent."
                : (canToggle
                   ? "Link adjacent monos: shared DSP + fader + mute. Solo, pan, and record IN stay independent."
                   : "One of these strips is already linked to another mono.")
        )
        .zIndex(2)
    }

    /// Top-bar Remove Track stays. The Lounge turns off the button on the strip itself.
    private func stripRemoveIsVisible(_ id: Int) -> Bool {
        session.hideStripRemoveButton == false && session.canRemoveStrip(id)
    }

    @ViewBuilder
    private func stripView(for id: Int) -> some View {
        if let index = session.voices.firstIndex(where: { $0.id == id }) {
            ChannelStripView(
                channel: $session.voices[index],
                faderDb: session.voiceFaderBinding(at: index),
                autoDriven: session.autoMixMode.isActive,
                autoGainDb: session.autoGainDb.indices.contains(index) ? session.autoGainDb[index] : nil,
                showAutoInclude: session.autoMixMode.isActive,
                isSelected: session.selectedChannelID == id,
                hardwareInputChannels: session.selectedInputChannelCount,
                isRecording: session.isRecording,
                canRemove: stripRemoveIsVisible(id),
                stripHasAudio: session.stripHasAudio(id),
                allowsLoadedRemoval: session.allowRemovingTracksWithAudio,
                onSelect: { focusChannel(id) },
                onChange: {
                    session.syncParamsToEngine()
                    session.syncLinkedFrom(id)
                },
                onRemove: { session.removeEmptyStrip(id) },
                stripReorderable: reorderStrips,
                isReorderDropTarget: reorderDropID == id,
                onReorderDrop: { session.moveChannel(fromID: $0, toID: id) },
                onReorderTargeted: { targeted in
                    reorderDropID = targeted ? id : (reorderDropID == id ? nil : reorderDropID)
                },
                compactVertical: session.compactLoungeStrips,
                showsNoiseReduction: chrome == .lounge,
                noiseProgress: session.noiseReductionProgress[id]
            )
        } else if let index = session.stereos.firstIndex(where: { $0.id == id }) {
            ChannelStripView(
                channel: $session.stereos[index],
                faderDb: $session.stereos[index].faderDb,
                autoDriven: false,
                isSelected: session.selectedChannelID == id,
                canRemove: stripRemoveIsVisible(id),
                stripHasAudio: session.stripHasAudio(id),
                allowsLoadedRemoval: session.allowRemovingTracksWithAudio,
                onSelect: { focusChannel(id) },
                onChange: { session.syncParamsToEngine() },
                onRemove: { session.removeEmptyStrip(id) },
                stripReorderable: reorderStrips,
                isReorderDropTarget: reorderDropID == id,
                onReorderDrop: { session.moveChannel(fromID: $0, toID: id) },
                onReorderTargeted: { targeted in
                    reorderDropID = targeted ? id : (reorderDropID == id ? nil : reorderDropID)
                },
                compactVertical: session.compactLoungeStrips,
                alignedFaderSectionHeight: voiceFaderSectionHeight
            )
        }
    }

    private var removeDialogHasAudio: Bool {
        session.allowRemovingTracksWithAudio && session.stripHasAudio(session.selectedChannelID)
    }

    private var removeDialogTitle: String {
        if removeDialogHasAudio {
            return "Delete \(session.selectedChannelName)?"
        }
        return "Remove this empty strip?"
    }

    private var removeDialogConfirm: String {
        removeDialogHasAudio ? "Delete Track" : "Remove Track"
    }

    private var removeDialogMessage: String {
        if removeDialogHasAudio {
            return "This removes the track and its audio from TheDecks. Your original file stays in TheValet. This can't be undone."
        }
        return "Only empty speaker strips can be removed. This cannot be undone."
    }

    private func focusChannel(_ id: Int) {
        session.selectChannel(id)
        waveformScope.selectChannel()
        revealDSPOnSelect()
    }

    private func selectMaster() {
        session.selectChannel(ChannelStripState.masterID)
        waveformScope.selectChannel()
        revealDSPOnSelect()
    }

    private func selectMasterFromPointer(_ hit: DeckStripSelection.Hit) {
        DeckStripSelection.apply(hit) { selectMaster() }
    }

    private var inputDeviceMenuContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("INPUT DEVICE")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.cyanDim)
            Picker(
                "Input",
                selection: Binding(
                    get: { session.selectedInputUID ?? "" },
                    set: {
                        session.selectedInputUID = $0.isEmpty ? nil : $0
                        showInputPicker = false
                    }
                )
            ) {
                Text(session.inputDevices.isEmpty ? "No interface" : "—").tag("")
                ForEach(session.inputDevices) { device in
                    if let hz = device.nominalSampleRate, hz > 0 {
                        Text("\(device.name) · \(device.inputChannels) in · \(Int(hz.rounded())) Hz").tag(device.uid)
                    } else {
                        Text("\(device.name) · \(device.inputChannels) in").tag(device.uid)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 320)
            .disabled(session.isRecording || session.isRecordStandby)
            .help("The interface Mixer records from. New recordings use this box’s sample rate. Assign IN 1 / IN 2 on each speaker strip. Standby meters live input on armed strips.")
            Text("Choose the interface for the next recording. INPUT in the header opens this list.")
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(MixerTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var selectedChannelPane: some View {
        if session.selectedChannelID == ChannelStripState.masterID {
            MasterCompressorPanel(
                state: $session.masterComp,
                rtaBins: session.rtaBins,
                inL: session.masterCompInL,
                inR: session.masterCompInR,
                outL: session.masterCompOutL,
                outR: session.masterCompOutR,
                grDb: session.masterCompGRDb,
                onChange: { session.syncParamsToEngine() },
                onHideDSP: session.allowHidingDSP ? { hideDSP() } : nil
            )
        } else if let idx = session.stereos.firstIndex(where: { $0.id == session.selectedChannelID }) {
            let channelID = session.stereos[idx].id
            SelectedChannelPanel(
                channel: $session.stereos[idx],
                session: session,
                rtaBins: session.rtaBins,
                inputIsClipping: { session.inputIsClipping(channelID: channelID) },
                onChange: { session.syncParamsToEngine() },
                onHideDSP: session.allowHidingDSP ? { hideDSP() } : nil
            )
        } else if let idx = session.voices.firstIndex(where: { $0.id == session.selectedChannelID }) {
            let channelID = session.voices[idx].id
            SelectedChannelPanel(
                channel: $session.voices[idx],
                session: session,
                rtaBins: session.rtaBins,
                inputIsClipping: { session.inputIsClipping(channelID: channelID) },
                onChange: {
                    session.syncParamsToEngine()
                    session.syncLinkedFrom(session.voices[idx].id)
                },
                onHideDSP: session.allowHidingDSP ? { hideDSP() } : nil
            )
        } else {
            VStack(spacing: 8) {
                HStack {
                    Text("SELECTED CHANNEL")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(MixerTheme.cyanDim)
                    Spacer(minLength: 4)
                    if session.allowHidingDSP {
                        DeckHideDSPButton { hideDSP() }
                    }
                }
                Text("Select a strip")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(MixerTheme.textSecondary)
                Spacer()
            }
            .padding(12)
            .frame(width: 460, alignment: .top)
            .frame(maxHeight: .infinity, alignment: .top)
            .mixerPanel()
        }
    }

    private var masterStrip: some View {
        VStack(spacing: 6) {
            Text("MASTER")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(session.selectedChannelID == ChannelStripState.masterID ? MixerTheme.lime : MixerTheme.lime.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .help("Click to select master. Compressor and DSP open in the selected-channel panel. This strip stays pinned.")

            HStack(spacing: 4) {
                BypassToggle(bypass: $session.masterComp.bypass, onToggle: { selectMasterFromPointer(.control) })
                Button {
                    selectMasterFromPointer(.control)
                } label: {
                    Text("COMP")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.4)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(session.masterComp.bypass ? MixerTheme.textSecondary : (session.selectedChannelID == ChannelStripState.masterID ? MixerTheme.bgBottom : MixerTheme.cyan))
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(!session.masterComp.bypass && session.selectedChannelID == ChannelStripState.masterID ? MixerTheme.lime : MixerTheme.panelRaised)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(MixerTheme.cyan.opacity(0.45), lineWidth: 1)
                        )
                        .opacity(session.masterComp.bypass ? 0.55 : 1)
                }
                .buttonStyle(.plain)
            }
            .onChange(of: session.masterComp.bypass) { _, _ in
                session.syncParamsToEngine()
            }

            Button {
                selectMasterFromPointer(.control)
                session.toggleAutoMix()
            } label: {
                VStack(spacing: 1) {
                    Text("AUTO")
                        .font(.system(size: 7, weight: .bold, design: .rounded))
                    Text("MIX")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .foregroundStyle(session.autoMixMode == .mix ? MixerTheme.bgBottom : MixerTheme.cyan)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(session.autoMixMode == .mix ? MixerTheme.meterGreen : MixerTheme.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(MixerTheme.cyan.opacity(0.45), lineWidth: 1)
                )
                .opacity(session.autoMixMode == .duck ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(session.autoMixMode == .duck)
            .help("Auto Mix: per-channel vocal rider around each fader baseline. Click again for OFF. Greys Auto Duck while on.")

            Button {
                selectMasterFromPointer(.control)
                session.toggleAutoDuck()
            } label: {
                VStack(spacing: 1) {
                    Text("AUTO")
                        .font(.system(size: 7, weight: .bold, design: .rounded))
                    Text("DUCK")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .foregroundStyle(session.autoMixMode == .duck ? MixerTheme.bgBottom : MixerTheme.cyan)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(session.autoMixMode == .duck ? MixerTheme.meterGreen : MixerTheme.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(MixerTheme.cyan.opacity(0.45), lineWidth: 1)
                )
                .opacity(session.autoMixMode == .mix ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(session.autoMixMode == .mix)
            .help("Auto Duck: hold featured talker at baseline; duck other included monos. Click again for OFF. Greys Auto Mix while on.")

            if session.autoMixMode == .duck {
                VStack(spacing: 2) {
                    Text("MAX PULL")
                        .font(.system(size: 7, weight: .bold, design: .rounded))
                        .foregroundStyle(MixerTheme.cyanDim)
                    Text(String(format: "%.0f dB", session.autoDuckMaxAttenuationDb))
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(MixerTheme.lime)
                    Slider(value: Binding(
                        get: { Double(session.autoDuckMaxAttenuationDb) },
                        set: {
                            if session.selectedChannelID != ChannelStripState.masterID {
                                selectMasterFromPointer(.control)
                            }
                            session.autoDuckMaxAttenuationDb = Float($0)
                            session.syncParamsToEngine()
                        }
                    ), in: 0...18)
                    .tint(MixerTheme.cyan)
                }
                .help("Limits how far Auto Duck can attenuate a channel (0 = no duck).")
            }

            VStack(spacing: 2) {
                Text(masterOutLabel)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(masterOutColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                Text("dBFS")
                    .font(.system(size: 7, weight: .bold, design: .rounded))
                    .foregroundStyle(MixerTheme.cyanDim)
                    .frame(maxWidth: .infinity)
                HStack(alignment: .bottom, spacing: 6) {
                    LevelMeter(level: session.masterPeakL, label: "L", stripChrome: true)
                        .frame(maxHeight: .infinity)
                        .onTapGesture { selectMasterFromPointer(.background) }
                    VerticalFader(
                        valueDb: Binding(
                            get: { session.masterDb },
                            set: {
                                session.masterDb = $0
                                session.syncParamsToEngine()
                            }
                        ),
                        defaultValue: 0,
                        range: -24...12,
                        caption: "OUT",
                        expands: true,
                        onEdit: { selectMasterFromPointer(.faderDrag) }
                    )
                    LevelMeter(level: session.masterPeakR, label: "R", stripChrome: true)
                        .frame(maxHeight: .infinity)
                        .onTapGesture { selectMasterFromPointer(.background) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
            .help("Live peak on the master bus after the OUT fader")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(width: 110)
        .frame(maxHeight: .infinity, alignment: .top)
        .mixerPanel(glow: true)
        .overlay(
            RoundedRectangle(cornerRadius: chrome == .lounge ? LoungeFace.panelCornerRadius : 12, style: .continuous)
                .stroke(
                    session.selectedChannelID == ChannelStripState.masterID
                        ? (chrome == .lounge ? LoungeFace.selectionStroke : MixerTheme.lime)
                        : .clear,
                    lineWidth: chrome == .lounge ? 1 : 2
                )
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded { selectMasterFromPointer(.background) }
        )
    }

    private var masterOutDb: Float {
        let peak = max(session.masterPeakL, session.masterPeakR)
        return 20 * log10(max(peak, 1e-5))
    }

    private var masterOutLabel: String {
        masterOutDb <= -59 ? "—" : String(format: "%+.1f", masterOutDb)
    }

    private var masterOutColor: Color {
        if masterOutDb >= 0 { return MixerTheme.meterRed }
        if masterOutDb > -12 { return MixerTheme.meterYellow }
        return MixerTheme.lime
    }

    private func formatTime(_ frames: Int) -> String {
        guard session.sampleRate > 0 else { return "0:00" }
        let sec = Double(frames) / session.sampleRate
        if chrome == .lounge {
            return LoungeTransportClock.format(sec)
        }
        return String(format: "%d:%02d", Int(sec) / 60, Int(sec) % 60)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let onImportURLs, chrome == .lounge {
                onImportURLs([url])
            } else {
                session.loadStripperFolder(url)
            }
        }
    }

    private func pickFiles(append: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio]
        panel.message = append
            ? "Add audio files — each file becomes a channel"
            : "Choose audio files — each file becomes a channel"
        panel.begin { response in
            guard response == .OK else { return }
            if let onImportURLs, chrome == .lounge {
                onImportURLs(panel.urls)
            } else {
                session.importAudioFiles(panel.urls, append: append)
            }
        }
    }

    private func pickMixFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a mix JSON file"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let onImportURLs, chrome == .lounge {
                onImportURLs([url])
            } else {
                session.openMixFile(url)
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let collected = NSMutableArray()
        let lock = NSLock()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = item as? URL
                }
                guard let url else { return }
                lock.lock()
                collected.add(url)
                lock.unlock()
            }
        }
        group.notify(queue: .main) {
            let urls = collected.compactMap { $0 as? URL }
            if let onImportURLs, chrome == .lounge {
                onImportURLs(urls)
            } else {
                session.importDroppedURLs(urls)
            }
        }
        return true
    }
}

struct DeckButtonIdentity: ViewModifier {
    var identifier: String?
    var label: String?

    func body(content: Content) -> some View {
        content
            .modifier(OptionalAccessibilityID(identifier: identifier))
            .modifier(OptionalAccessibilityLabel(label: label))
    }
}

struct OptionalAccessibilityID: ViewModifier {
    var identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

struct OptionalAccessibilityLabel: ViewModifier {
    var label: String?

    func body(content: Content) -> some View {
        if let label {
            content.accessibilityLabel(label)
        } else {
            content
        }
    }
}
