import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct StripperRootView: View {
    @ObservedObject var model: StripperLoungeModel
    @StateObject private var runner: EngineRunner
    @State private var inputFile: URL?

    public init(model: StripperLoungeModel) {
        self.model = model
        _runner = StateObject(wrappedValue: EngineRunner())
    }

    init(model: StripperLoungeModel, runner: EngineRunner) {
        self.model = model
        _runner = StateObject(wrappedValue: runner)
    }

    private var lounge: Bool { model.chrome == .lounge }

    private var showingStemLanes: Bool {
        lounge && model.namingVisible && model.namingRows.isEmpty == false
    }

    /// Before a split the lounge zone only has a floor and grows with the window.
    /// After a split the floor keeps a thin source row and readable lanes.
    /// Past three stems the extra lanes scroll, so the floor does not push the cards off screen.
    /// The zone still grows with the window; the stem board cannot pull it shorter.
    private var dropZoneMinHeight: CGFloat {
        if lounge == false { return 168 }
        if showingStemLanes {
            return StripStemLayout.minimumPanelHeight(laneCount: model.namingRows.count)
        }
        return 64
    }

    private var activeInput: URL? {
        lounge ? model.inputURL : inputFile
    }
    @State private var outputFolder: URL?
    @State private var speakerCount: SpeakerCountChoice = .two
    @State private var roomTone: Double = 1
    @State private var introEnds: String = ""
    @State private var exportSampleRate: ExportSampleRateChoice = .native
    @State private var exportAudioFormat: ExportAudioFormatChoice = .wav16
    @State private var showSettings = false
    @State private var showAbout = false
    @State private var showMacNeeds = false
    @State private var isDropTargeted = false

    public var body: some View {
        ZStack {
            StripperTheme.windowBackground.ignoresSafeArea()
            // Soft vignette / panel depth
            RadialGradient(
                colors: [StripperTheme.cyan.opacity(0.07), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: lounge ? 8 : 18) {
                if lounge == false {
                    header
                }
                dropZone
                controlsPanel
                if lounge, model.namingVisible {
                    namingPanel
                }
                statusPanel
                if lounge, let warning = runner.musicFallbackWarning {
                    Text(warning)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(StripperTheme.lime)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("stripper.fallback")
                }
                if lounge == false, let result = runner.result {
                    resultRow(result)
                }
                if let error = runner.errorMessage {
                    errorPanel(error)
                }
                Spacer(minLength: 0)
                footerBrand
            }
            .padding(lounge ? 10 : 24)
        }
        .background {
            StripSlotMarker(identifier: "stripper.column").allowsHitTesting(false)
        }
        .environment(\.kitLounge, lounge)
        .preferredColorScheme(.dark)
        .onAppear {
            runner.refreshSetup()
            if lounge == false {
                restoreOutputFolder()
            }
        }
        .onChange(of: runner.isRunning) { _, running in
            if lounge {
                model.sourceLocked = running
                model.onRunningChange?(running)
            }
        }
        .onChange(of: model.namingVisible) { _, visible in
            if lounge, visible == false {
                model.stopPreview?()
            }
        }
        .onDisappear {
            if lounge {
                model.stopPreview?()
            }
        }
        .onChange(of: runner.finishedToken) { _, _ in
            guard lounge, let result = runner.result else { return }
            model.onSplitFinished?(
                StripperFinishedJob(
                    outputDirectory: result.outputDir,
                    tracks: result.tracks,
                    speakersJSON: result.outputDir.appendingPathComponent("speakers.json"),
                    musicFallback: runner.musicFallbackWarning
                )
            )
        }
        .confirmationDialog("Discard this split?", isPresented: $model.askDiscardNaming, titleVisibility: .visible) {
            Button("Discard Split", role: .destructive) {
                model.onDiscardNaming?()
            }
            .accessibilityIdentifier("stripper.confirmDiscard")
            Button("Keep Naming", role: .cancel) {}
        } message: {
            Text("The new tracks are not in TheValet yet. Closing removes this split.")
        }
        .sheet(isPresented: $showSettings) {
            SettingsView {
                runner.refreshSetup()
            }
            .environment(\.kitLounge, lounge)
        }
        .sheet(isPresented: $showAbout) {
            AboutStripperView(suiteName: model.suiteName)
                .environment(\.kitLounge, lounge)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showStripperAbout)) { _ in
            showAbout = true
        }
        .onChange(of: model.macNeedsRequest) { _, value in
            guard lounge, value > 0 else { return }
            showMacNeeds = true
        }
        .onChange(of: model.settingsRequest) { _, value in
            guard lounge, value > 0 else { return }
            showSettings = true
        }
        .sheet(isPresented: $showMacNeeds) {
            MacNeedsView(inputFile: inputFile)
                .environment(\.kitLounge, lounge)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                QuietTheTitle(name: "Strip", size: lounge ? 18 : 28, color: StripperTheme.cyan)
                    .shadow(color: StripperTheme.cyan.opacity(0.45), radius: 10)
                Text("Stereo Mix → Separate Speaker Tracks + Music / SFX")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(StripperTheme.textSecondary)
                Text("Version \(appVersion)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(StripperTheme.lime)
            }
            Spacer()
            StripperHeaderTools(
                onMac: { showMacNeeds = true },
                onSettings: { showSettings = true }
            )
        }
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(StripperTheme.panel)
            if showingStemLanes == false {
                // Fake “waveform” atmosphere. Hidden once the real stem lanes are up.
                WaveformBackdrop()
                    .opacity(isDropTargeted ? 0.55 : 0.28)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isDropTargeted ? StripperTheme.lime : StripperTheme.cyan.opacity(0.55),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1.2, dash: activeInput == nil ? [7, 6] : [])
                )
                .shadow(color: (isDropTargeted ? StripperTheme.lime : StripperTheme.cyan).opacity(0.4), radius: isDropTargeted ? 12 : 6)

            if showingStemLanes {
                StripStemBoard(
                    sourceURL: model.inputURL,
                    sourceTitle: model.inputTitle.isEmpty ? "Source" : model.inputTitle,
                    lanes: model.namingRows.map {
                        StripStemLane(id: $0.id, url: $0.sourceURL, name: $0.roleLabel, role: $0.roleLabel)
                    },
                    playhead: model.previewPlayhead?() ?? 0,
                    epoch: model.previewEpoch,
                    isPreviewing: { model.isPreviewing?($0) ?? false },
                    onToggle: { model.previewToggle?($0) },
                    onSeek: { model.previewSeek?($0) }
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
            VStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: lounge ? 22 : 40, weight: .light))
                    .foregroundStyle(isDropTargeted ? StripperTheme.lime : StripperTheme.cyan)
                    .shadow(color: StripperTheme.cyan.opacity(0.5), radius: 8)
                if lounge {
                    if model.inputTitle.isEmpty {
                        Text("SELECT A FILE IN THEVALET")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(StripperTheme.textPrimary)
                    } else {
                        HStack(spacing: 8) {
                            if showsStripperPreview, let url = model.inputURL {
                                stripperPreviewButton(url: url, identifier: "stripper.preview.source")
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.inputTitle.uppercased())
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundStyle(StripperTheme.textPrimary)
                                    .lineLimit(1)
                                    .accessibilityIdentifier("stripper.input")
                                Text(model.inputDetail.isEmpty ? "File selected in TheValet" : model.inputDetail)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(StripperTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                } else if let inputFile {
                    Text(inputFile.lastPathComponent.uppercased())
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(StripperTheme.textPrimary)
                        .lineLimit(1)
                    Text(inputFile.deletingLastPathComponent().path)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(StripperTheme.textSecondary)
                        .lineLimit(1)
                } else {
                    Text("DROP AUDIO HERE")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(StripperTheme.textPrimary)
                    Text("MP3 · M4A · WAV · AIFF · FLAC  ·  or click to choose")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(StripperTheme.textSecondary)
                }
            }
            .padding(20)
            }
        }
        .frame(maxWidth: .infinity, minHeight: dropZoneMinHeight)
        .layoutPriority(showingStemLanes ? 1 : 0)
        .background {
            DropZoneSlotMarker().allowsHitTesting(false)
        }
        .modifier(StripDropOpenModifier(enabled: showingStemLanes == false) {
            guard model.sourceLocked == false, runner.isRunning == false else { return }
            pickInput()
        })
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .animation(.easeOut(duration: 0.18), value: isDropTargeted)
    }

    private var controlsPanel: some View {
        VStack(alignment: .leading, spacing: lounge ? 8 : 16) {
            HStack(alignment: .center, spacing: 14) {
                Text("SPEAKERS")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                Picker("Speakers", selection: $speakerCount) {
                    ForEach(SpeakerCountChoice.allCases) { choice in
                        Text(choice == .auto ? "AUTO" : "\(choice.rawValue)").tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 380)
            }

            HStack(alignment: .center, spacing: 14) {
                Text("ROOM TONE")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                Slider(value: $roomTone, in: 0...1)
                    .frame(maxWidth: 380)
                    .accessibilityIdentifier("stripper.roomTone")
                Text(RoomToneSetting.caption(for: roomTone))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(StripperTheme.textPrimary)
                    .frame(width: 72, alignment: .trailing)
            }
            .help("Natural keeps the room you recorded when someone pauses. Off is a hard mute. Drag left to keep less room.")

            HStack(alignment: .center, spacing: 14) {
                Text("INTRO ENDS")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                TextField("mm:ss", text: $introEnds)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .frame(maxWidth: 88)
                    .accessibilityIdentifier("stripper.introEnd")
                Text(introEnds.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Automatic. Voice on music stays with the music."
                     : "Before this time, the whole mix stays on Music/SFX.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .help("Leave empty and TheStrip finds the opening. Type 1:05 if you want the intro to end at a set time.")

            HStack(alignment: .center, spacing: 14) {
                Text("SAMPLE RATE")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                Picker("Sample rate", selection: $exportSampleRate) {
                    ForEach(ExportSampleRateChoice.allCases) { choice in
                        Text(choice.rawValue.uppercased()).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)
                .help("Tracks are split at the file’s native rate. Convert only when writing the files.")
            }

            HStack(alignment: .center, spacing: 14) {
                Text("FORMAT")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                Picker("Format", selection: $exportAudioFormat) {
                    ForEach(ExportAudioFormatChoice.allCases) { choice in
                        Text(choice.rawValue.uppercased()).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)
                .help("WAV 16-bit is the Mixer-friendly default. WAV 24-bit or AIFF 24-bit if your editor wants that.")
            }

            HStack(alignment: .center, spacing: 14) {
                Text("SAVE TO")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyanDim)
                    .frame(width: 102, alignment: .leading)
                Text(saveToText)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(StripperTheme.textSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("stripper.saveTo")
                Spacer(minLength: 8)
                if lounge, model.outsideFolder != nil {
                    Button("Use TheValet") { model.onUseDepot?() }
                        .buttonStyle(StripperGhostButtonStyle())
                        .accessibilityIdentifier("stripper.useDepot")
                }
                if StripperLoungeModel.showsChooseButton(inLounge: lounge) {
                    Button(LoungeFace.buttonTitle("CHOOSE…", lounge: lounge)) { pickOutput() }
                        .buttonStyle(StripperGhostButtonStyle())
                        .disabled(model.sourceLocked || runner.isRunning)
                        .accessibilityIdentifier("stripper.choose")
                }
            }

            HStack(spacing: 12) {
                Button {
                    startSplit()
                } label: {
                    Text(LoungeFace.buttonTitle(splitButtonTitle, lounge: lounge))
                        .font(.system(size: lounge ? LoungeFace.buttonFontSize : 13, weight: lounge ? .semibold : .bold, design: lounge ? .default : .rounded))
                        .tracking(lounge ? 0 : 1.1)
                        .frame(minWidth: lounge ? nil : 180)
                }
                .buttonStyle(StripperPrimaryButtonStyle())
                .disabled(activeInput == nil || runner.isRunning || runner.isPreparingEngine || model.sourceLocked || (lounge && model.namingVisible))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("stripper.split")

                if runner.isRunning {
                    Button(LoungeFace.buttonTitle("CANCEL", lounge: lounge)) { runner.cancel() }
                        .buttonStyle(StripperGhostButtonStyle())
                        .accessibilityIdentifier("stripper.cancel")
                }
            }
        }
        .padding(16)
        .stripperPanel()
    }

    private var statusPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if lounge {
                LoungeThinBar(
                    fraction: progressValue,
                    percent: "\(Int((progressValue * 100).rounded()))%",
                    label: StripperTheme.lime
                )
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(StripperTheme.cyanFaint)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [StripperTheme.cyan, StripperTheme.lime.opacity(0.85)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * CGFloat(progressValue)))
                            .shadow(color: StripperTheme.cyan.opacity(0.55), radius: 6)
                            .animation(.linear(duration: 1.0), value: progressValue)
                    }
                }
                .frame(height: 8)
            }

            HStack(alignment: loungeFinishedResult == nil ? .firstTextBaseline : .center) {
                Text(runner.message.uppercased())
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(StripperTheme.textPrimary)
                    .lineLimit(loungeFinishedResult == nil ? nil : 2)
                    .minimumScaleFactor(loungeFinishedResult == nil ? 1 : 0.85)
                Spacer(minLength: 8)
                if let result = loungeFinishedResult {
                    finderButton(for: result)
                } else if showElapsedClock {
                    Text(runner.elapsedLabel)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(StripperTheme.lime)
                        .help(runner.isRunning ? "Time so far" : "Time this job took")
                }
            }
            if runner.isRunning {
                Text(processingHint)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
            } else if runner.isPreparingEngine {
                Text("First open can take a few minutes and about 2 GB. Stay on Wi-Fi. Homebrew is not required.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
            } else if loungeFinishedResult == nil {
                if runner.result != nil, runner.elapsedSeconds > 0 {
                    Text("Finished in \(runner.elapsedLabel).")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(StripperTheme.textSecondary)
                } else {
                    Text(runner.setup.message)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(StripperTheme.textSecondary)
                }
            }
        }
        .padding(16)
        .stripperPanel()
    }

    /// Lounge, after a split: one card, with Show in Finder on the saved line.
    private var loungeFinishedResult: EngineResult? {
        guard lounge, runner.isRunning == false, runner.isPreparingEngine == false else { return nil }
        return runner.result
    }

    private var progressValue: Double {
        if runner.isPreparingEngine && !runner.isRunning {
            return 0.12
        }
        if runner.isRunning {
            return min(1, max(0.02, runner.percent / 100))
        }
        return runner.result == nil ? 0 : 1
    }

    private var splitButtonTitle: String {
        if runner.isRunning { return "WORKING…" }
        if runner.isPreparingEngine { return "INSTALLING ENGINE…" }
        return "SPLIT INTO TRACKS"
    }

    private var processingHint: String {
        let clock = runner.elapsedLabel
        if runner.engineProgressStale {
            return "No new progress for a while (\(clock)). You can cancel if this looks stuck."
        }
        return "Still working… \(clock). Long episodes can take several minutes."
    }

    private var showElapsedClock: Bool {
        runner.isRunning || runner.elapsedSeconds > 0
    }

    private func resultRow(_ result: EngineResult) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(StripperTheme.success)
            Text("\(result.tracks.count) TRACKS READY")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(StripperTheme.textPrimary)
                .accessibilityIdentifier("stripper.tracksReady")
            if runner.elapsedSeconds > 0 {
                Text("·")
                    .foregroundStyle(StripperTheme.textSecondary)
                Text(runner.elapsedLabel.uppercased())
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(StripperTheme.lime)
            }
            Spacer()
            finderButton(for: result)
        }
        .padding(14)
        .stripperPanel(glow: true)
        .background {
            StripSlotMarker(identifier: "stripper.tracksReady.slot").allowsHitTesting(false)
        }
    }

    private func errorPanel(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SOMETHING WENT WRONG")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StripperTheme.danger)
                Spacer()
                Button(LoungeFace.buttonTitle("COPY ERROR", lounge: lounge)) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(error, forType: .string)
                }
                .buttonStyle(StripperGhostButtonStyle())
                .accessibilityIdentifier("stripper.copyError")
            }
            ScrollView {
                Text(error)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(StripperTheme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: lounge ? 72 : 140)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(StripperTheme.danger.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(StripperTheme.danger.opacity(0.5), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func finderButton(for result: EngineResult) -> some View {
        if lounge {
            Button(LoungeFace.buttonTitle("SHOW IN FINDER")) {
                if let reveal = model.onShowInFinder {
                    reveal()
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([result.outputDir])
                }
            }
            .buttonStyle(StripperGhostButtonStyle())
            .accessibilityIdentifier("stripper.showInFinder")
            .background {
                StripSlotMarker(identifier: "stripper.showInFinder.slot").allowsHitTesting(false)
            }
        } else {
            Button("SHOW IN FINDER") {
                NSWorkspace.shared.activateFileViewerSelecting([result.outputDir])
            }
            .buttonStyle(StripperPrimaryButtonStyle(compact: true))
            .accessibilityIdentifier("stripper.showInFinder")
            .background {
                StripSlotMarker(identifier: "stripper.showInFinder.slot").allowsHitTesting(false)
            }
        }
    }

    private var footerBrand: some View {
        HStack {
            if lounge == false {
                QuietTheTitle(name: "Strip", size: 10, color: StripperTheme.cyanDim)
                Text("·")
                    .foregroundStyle(StripperTheme.textSecondary)
            }
            Text("LOCAL PROCESSING · NOTHING UPLOADED")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(StripperTheme.textSecondary)
            Spacer()
            Text("Version \(appVersion)")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(StripperTheme.textSecondary)
        }
        .padding(.top, 4)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data, let loaded = URL(dataRepresentation: data, relativeTo: nil) {
                url = loaded
            } else if let loaded = item as? URL {
                url = loaded
            } else {
                url = nil
            }
            guard let url else { return }
            DispatchQueue.main.async {
                guard model.sourceLocked == false, runner.isRunning == false else { return }
                if lounge {
                    model.onImportExternal?(url)
                } else {
                    inputFile = url
                    if outputFolder == nil {
                        outputFolder = defaultOutput(for: url)
                    }
                }
            }
        }
        return true
    }

    private var saveToText: String {
        if lounge {
            return model.saveToLabel
        }
        return outputFolder?.path ?? "Same folder as the podcast · new _speakers folder"
    }

    private var namingPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("NAME THE NEW TRACKS")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(StripperTheme.cyan)
            ForEach(model.namingRows.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    if StripperLoungeModel.showsNamingCardPlayButton(chrome: model.chrome), showsStripperPreview {
                        stripperPreviewButton(
                            url: model.namingRows[index].sourceURL,
                            identifier: "stripper.preview.\(index)"
                        )
                    }
                    Text(model.namingRows[index].roleLabel.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(StripperTheme.cyanDim)
                        .frame(width: 110, alignment: .leading)
                    TextField("Name", text: namingBinding(index))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(StripperTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(StripperTheme.panelRaised))
                        .accessibilityIdentifier("stripper.name.\(index)")
                        .accessibilityValue(model.namingRows[index].displayName)
                }
            }
            if let namingMessage = model.namingMessage, namingMessage.isEmpty == false {
                Text(namingMessage)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.lime)
                    .accessibilityIdentifier("stripper.namingMessage")
            }
            HStack(spacing: 8) {
                Button("Add to TheValet") { model.onAddToDepot?() }
                    .buttonStyle(StripperPrimaryButtonStyle(compact: true))
                    .accessibilityIdentifier("stripper.addToDepot")
                Button("Close") { model.askDiscardNaming = true }
                    .buttonStyle(StripperGhostButtonStyle())
                    .accessibilityIdentifier("stripper.closeNaming")
            }
        }
        .padding(10)
        .stripperPanel(glow: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stripper.naming")
    }

    private var showsStripperPreview: Bool {
        StripperLoungeModel.showsPreviewButton(chrome: model.chrome, previewToggleIsSet: model.previewToggle != nil)
    }

    private func stripperPreviewButton(url: URL, identifier: String) -> some View {
        let playing = model.previewEpoch >= 0 && (model.isPreviewing?(url) ?? false)
        return Button {
            model.previewToggle?(url)
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(StripperTheme.cyan)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(StripperTheme.cyan.opacity(playing ? 0.22 : 0.08))
                )
        }
        .buttonStyle(.plain)
        .disabled(runner.isRunning)
        .help(playing ? "Pause" : "Play this file")
        .accessibilityLabel(playing ? "Pause" : "Play")
        .accessibilityIdentifier(identifier)
    }

    private func namingBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard model.namingRows.indices.contains(index) else { return "" }
                return model.namingRows[index].displayName
            },
            set: { newValue in
                guard model.namingRows.indices.contains(index) else { return }
                model.namingRows[index].displayName = newValue
            }
        )
    }

    private func pickInput() {
        guard model.sourceLocked == false, runner.isRunning == false else { return }
        if lounge, StripperUITest.enabled {
            if let raw = StripperUITest.argument("-UITestStripperImport") {
                model.onImportExternal?(URL(fileURLWithPath: raw))
            }
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [
            UTType.mp3, UTType.wav, UTType.aiff, UTType.mpeg4Audio, UTType(filenameExtension: "m4a"),
            UTType(filenameExtension: "flac"), UTType(filenameExtension: "caf"),
        ].compactMap { $0 }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if lounge {
                model.onImportExternal?(url)
            } else {
                inputFile = url
                if outputFolder == nil {
                    outputFolder = defaultOutput(for: url)
                }
            }
        }
    }

    private func pickOutput() {
        guard model.sourceLocked == false, runner.isRunning == false else { return }
        if lounge {
            if StripperUITest.enabled {
                if let raw = StripperUITest.argument("-UITestStripperOutside") {
                    model.onChooseOutsideFolder?()
                    _ = raw
                }
                return
            }
            model.onChooseOutsideFolder?()
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            outputFolder = url
            UserDefaults.standard.set(url.path, forKey: "lastOutputFolder")
        }
    }

    private func startSplit() {
        guard let activeInput, !runner.isRunning, !runner.isPreparingEngine, model.sourceLocked == false else { return }
        let introField = IntroEndField.parse(introEnds)
        if case .invalid = introField {
            runner.errorMessage = "Intro ends needs a time like 1:05, or leave it empty."
            return
        }
        let introSeconds: Double? = if case .seconds(let value) = introField { value } else { nil }
        let roomArgument = RoomToneSetting.cliValue(for: roomTone)
        if lounge {
            guard let make = model.makeStagingDirectory else { return }
            let dest: URL
            do {
                dest = try make()
            } catch {
                runner.errorMessage = error.localizedDescription
                return
            }
            model.activeStagingURL = dest
            model.namingVisible = false
            model.namingRows = []
            model.stopPreview?()
            runner.split(
                input: activeInput,
                outputDir: dest,
                speakerCount: speakerCount,
                sampleRate: exportSampleRate,
                audioFormat: exportAudioFormat,
                cleanup: .ownedStaging,
                roomTone: roomArgument,
                introEnd: introSeconds
            )
            return
        }
        guard let inputFile else { return }
        let dest = outputFolder ?? defaultOutput(for: inputFile)
        outputFolder = dest
        UserDefaults.standard.set(dest.path, forKey: "lastOutputFolder")
        runner.split(
            input: inputFile,
            outputDir: dest,
            speakerCount: speakerCount,
            sampleRate: exportSampleRate,
            audioFormat: exportAudioFormat,
            roomTone: roomArgument,
            introEnd: introSeconds
        )
    }

    private func defaultOutput(for input: URL) -> URL {
        input.deletingLastPathComponent().appendingPathComponent("\(input.deletingPathExtension().lastPathComponent)_speakers")
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func restoreOutputFolder() {
        if let path = UserDefaults.standard.string(forKey: "lastOutputFolder") {
            outputFolder = URL(fileURLWithPath: path)
        }
    }
}

/// Invisible stand-in for the drop zone's frame. Tests read it. It does not draw or take clicks.
struct DropZoneSlotMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier("stripper.dropZone.slot")
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct StripDropOpenModifier: ViewModifier {
    var enabled: Bool
    var action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.onTapGesture(perform: action)
        } else {
            content
        }
    }
}

// MARK: - Decorative waveform

private struct WaveformBackdrop: View {
    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.55
            var path = Path()
            let steps = 64
            for i in 0 ... steps {
                let x = size.width * CGFloat(i) / CGFloat(steps)
                let phase = Double(i) * 0.45
                let amp = (sin(phase) * 0.35 + sin(phase * 2.3) * 0.2 + 0.15) * size.height * 0.35
                let y = midY - amp
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            for i in stride(from: steps, through: 0, by: -1) {
                let x = size.width * CGFloat(i) / CGFloat(steps)
                let phase = Double(i) * 0.45
                let amp = (sin(phase) * 0.35 + sin(phase * 2.3) * 0.2 + 0.15) * size.height * 0.35
                path.addLine(to: CGPoint(x: x, y: midY + amp))
            }
            path.closeSubpath()
            context.fill(path, with: .color(StripperTheme.cyan.opacity(0.22)))
        }
    }
}

// MARK: - Buttons

struct StripperPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var lounge: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        StripperPrimaryFace(configuration: configuration, compact: compact, forcedLounge: lounge)
    }
}

private struct StripperPrimaryFace: View {
    let configuration: ButtonStyleConfiguration
    let compact: Bool
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let radius: CGFloat = lounge ? LoungeFace.buttonCornerRadius : 10
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : (compact ? 12 : 18))
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : (compact ? 8 : 11))
            .foregroundStyle(StripperTheme.bgBottom)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: configuration.isPressed
                                ? [StripperTheme.lime, StripperTheme.cyan]
                                : [StripperTheme.cyan, StripperTheme.cyan.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: StripperTheme.cyan.opacity(configuration.isPressed ? 0.2 : 0.55), radius: configuration.isPressed ? 4 : 10)
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

struct StripperGhostButtonStyle: ButtonStyle {
    var lounge: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        StripperGhostFace(configuration: configuration, forcedLounge: lounge)
    }
}

private struct StripperGhostFace: View {
    let configuration: ButtonStyleConfiguration
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let radius: CGFloat = lounge ? LoungeFace.buttonCornerRadius : 10
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : 12)
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : 8)
            .foregroundStyle(configuration.isPressed ? StripperTheme.lime : StripperTheme.cyan)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(StripperTheme.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(StripperTheme.cyan.opacity(0.45), lineWidth: 1)
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face.shadow(color: StripperTheme.cyan.opacity(0.15), radius: 4)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    var onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.kitLounge) private var kitLounge
    @State private var token = ""
    @State private var status = ""
    @State private var tokenAlreadySaved = false

    var body: some View {
        ZStack {
            StripperTheme.windowBackground.ignoresSafeArea()
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("SPEAKER MODEL")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(StripperTheme.cyan)
                    .shadow(color: StripperTheme.cyan.opacity(0.35), radius: 8)
                Text(SpeakerModelCredit.full)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
                    .textSelection(.enabled)
                Text("HUGGING FACE TOKEN")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(StripperTheme.cyan)
                Text("You do not need a Hugging Face account. This token is only a backup, if this copy of the app is missing the included speaker model.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
                Text("Only if you are using that backup:")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
                Link("1. Create a read token", destination: URL(string: "https://huggingface.co/settings/tokens")!)
                    .foregroundStyle(StripperTheme.cyan)
                Link(
                    "2. Accept the speaker-diarization-community-1 terms",
                    destination: URL(string: "https://huggingface.co/pyannote/speaker-diarization-community-1")!
                )
                .foregroundStyle(StripperTheme.cyan)
                SecureField("Paste token (starts with hf_)", text: $token)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(StripperTheme.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(StripperTheme.cyan.opacity(0.35), lineWidth: 1)
                    )
                    .foregroundStyle(StripperTheme.textPrimary)
                Text("If macOS asks for a Keychain password, use your Mac login password (the one that unlocks this user account), then click Always Allow. That is not your Hugging Face password.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(StripperTheme.textSecondary)
                if tokenAlreadySaved {
                    Text("A token is already saved in your Keychain.")
                        .font(.caption)
                        .foregroundStyle(StripperTheme.textSecondary)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(StripperTheme.lime)
                }
                HStack {
                    Button(LoungeFace.buttonTitle("SAVE TOKEN", lounge: kitLounge)) {
                        do {
                            try HuggingFaceKeychain.save(token)
                            token = ""
                            tokenAlreadySaved = true
                            status = "Saved to the macOS Keychain."
                            onSave()
                        } catch {
                            status = error.localizedDescription
                        }
                    }
                    .buttonStyle(StripperPrimaryButtonStyle(compact: true))
                    .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button(LoungeFace.buttonTitle("REMOVE", lounge: kitLounge)) {
                        HuggingFaceKeychain.clear()
                        tokenAlreadySaved = false
                        status = "Removed."
                        onSave()
                    }
                    .buttonStyle(StripperGhostButtonStyle())
                    Spacer()
                    Button(LoungeFace.buttonTitle("DONE", lounge: kitLounge)) { dismiss() }
                        .buttonStyle(StripperPrimaryButtonStyle(compact: true))
                        .keyboardShortcut(.defaultAction)
                }
                HStack(spacing: 14) {
                    Link("Privacy", destination: URL(string: "https://cougarcalc.com/privacy")!)
                        .foregroundStyle(StripperTheme.cyan)
                    Link("Terms", destination: URL(string: "https://cougarcalc.com/terms")!)
                        .foregroundStyle(StripperTheme.cyan)
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .padding(24)
            }
        }
        .frame(width: 560, height: 560)
        .preferredColorScheme(.dark)
        .onAppear {
            // Attributes-only check; usually avoids the password prompt that load() triggers.
            tokenAlreadySaved = HuggingFaceKeychain.hasSavedToken()
        }
    }
}
