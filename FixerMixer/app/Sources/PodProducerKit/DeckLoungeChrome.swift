import AppKit
import SwiftUI

/// In-memory show/hide for the DSP column. Sound is not part of this.
struct DeckDSPChrome: Equatable {
    var allowHiding: Bool
    var hidden = false

    var panelVisible: Bool { !allowHiding || !hidden }
    var showsHideButton: Bool { allowHiding && panelVisible }
    var showsShowButton: Bool { allowHiding && !panelVisible }

    mutating func hide() {
        guard allowHiding else { return }
        hidden = true
    }

    mutating func show() {
        hidden = false
    }

    /// SEL on a strip or on Master brings the panel back on that channel.
    mutating func selectChannel() {
        if allowHiding { hidden = false }
    }
}

/// Whether Export may open. Standalone does not block on Record; the Lounge does.
enum DeckExportAccess {
    static func canPresent(
        blocksWhileRecording: Bool,
        hasSession: Bool,
        frameCount: Int,
        isRecording: Bool,
        isBouncing: Bool
    ) -> Bool {
        if blocksWhileRecording, isRecording { return false }
        return hasSession && frameCount > 0 && !isBouncing
    }
}

/// Space plays unless a text field or an editable text view is actually focused.
@MainActor
public enum DeckTextFocus {
    public static func isActivelyEditing(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        if let field = responder as? NSTextField {
            return field.currentEditor() != nil
        }
        if let view = responder as? NSTextView {
            return view.isEditable
        }
        return false
    }

    public static func hitIsTextInput(_ view: NSView?) -> Bool {
        var current = view
        while let view = current {
            if view is NSTextView || view is NSTextField { return true }
            current = view.superview
        }
        return false
    }

    public static func resign(in window: NSWindow?) {
        window?.makeFirstResponder(nil)
    }

    public static func resignKeyWindow() {
        resign(in: NSApp.keyWindow)
    }
}

/// Enter and Escape leave the Lounge project name so the next Space can play.
@MainActor
public enum LoungeProjectNameFocus {
    public enum Key: Equatable, Sendable {
        case submit
        case escape
    }

    public static func shouldRelease(on key: Key) -> Bool {
        switch key {
        case .submit, .escape: return true
        }
    }

    public static func release(_ key: Key) {
        guard shouldRelease(on: key) else { return }
        DeckTextFocus.resignKeyWindow()
    }
}

/// Shortest bay that still shows the pan. The fader is at its minimum throw.
/// Standalone keeps using `DeckWaveformColumn.minimumBay`. The Lounge passes this
/// into `loungeFit`, because a voice strip is taller than that older constant
/// once the name, the five FX chips, mute, and pan are all on screen.
enum ChannelStripBayFloor {
    static let nameRow: CGFloat = 24
    static let headerGap: CGFloat = 3
    static let fileRow: CGFloat = 12
    static let inputRow: CGFloat = 24
    static let bypassRow: CGFloat = 26
    static let fxRow: CGFloat = 30
    static let fxGap: CGFloat = 5
    static let fxRows: CGFloat = 5
    static let reorderHint: CGFloat = 12
    static let muteRow: CGFloat = 28
    static let panBlock: CGFloat = 30
    static let removeButton: CGFloat = 22
    /// Same gap as `ChannelStripView.linkGap`.
    static let linkGap: CGFloat = 22
    /// Same throw as `VerticalFader.minSectionHeight` (90 travel + 22 cap + readout and caption).
    static let faderMin: CGFloat = 146
    /// Matches the strip's `VStack(spacing: 8)`.
    static let sectionGap: CGFloat = 8
    static let stripPadding: CGFloat = 16
    static let clusterPadding: CGFloat = 8
    /// Border and font leading, so the pan is not clipped by a point or two.
    static let clipGuard: CGFloat = 8

    static func points(showsRemoveButton: Bool) -> CGFloat {
        let header = nameRow + headerGap + fileRow + headerGap + inputRow
        let fx = fxRows * fxRow + (fxRows - 1) * fxGap + reorderHint
        var sections = [header, bypassRow, fx, linkGap, faderMin, muteRow, panBlock]
        if showsRemoveButton { sections.append(removeButton) }
        let gaps = sectionGap * CGFloat(sections.count - 1)
        return sections.reduce(0, +) + gaps + stripPadding + clusterPadding + clipGuard
    }

    /// Lounge hides the per-strip Remove button.
    static var lounge: CGFloat { points(showsRemoveButton: false) }
}

/// Waveform column heights. The Lounge cap keeps All Tracks from growing with the lane count.
enum DeckWaveformColumn {
    static let oneTrack: CGFloat = 140
    static let allTracks: CGFloat = 287
    static let minimumBay: CGFloat = 564
    static let spacing: CGFloat = 10

    static func reservedWaveHeight(showAllTracks: Bool, capAllTracks: Bool) -> CGFloat {
        if showAllTracks, capAllTracks == false { return allTracks }
        return oneTrack
    }

    /// Same split the desk uses: the strip bay keeps its minimum, and the waveform gets what is left.
    static func columnHeights(available: CGFloat, showAllTracks: Bool, capAllTracks: Bool) -> (wave: CGFloat, bay: CGFloat) {
        let waveIdeal = reservedWaveHeight(showAllTracks: showAllTracks, capAllTracks: capAllTracks)
        let room = max(0, available - spacing)
        let bay = min(room, max(minimumBay, room - waveIdeal))
        let wave = max(0, room - bay)
        return (wave, bay)
    }

    /// Lounge desk when the window is not tall enough for the full strip.
    /// One track and All Tracks share the wave cap. The strip row never goes below `bayFloor`.
    /// If that stack is taller than the room, `needsScroll` is true and the room scrolls
    /// far enough to reach the pan. Hiding DSP wraps the header into a second line, so the
    /// desk is shorter than when the panel is open. The row still has to hold the whole strip.
    struct LoungeFit: Equatable {
        var wave: CGFloat
        var row: CGFloat
        var contentHeight: CGFloat
        var needsScroll: Bool
    }

    /// About 28% of the room, and never taller than the one-track waveform.
    static let loungeWaveFraction: CGFloat = 0.28
    static let loungeWaveFloor: CGFloat = 64
    /// Matches the selected-channel panel's shortest height, so that column is not the thing that overflows.
    static let panelFloor: CGFloat = 600

    static func loungeFit(viewport: CGFloat, bayFloor: CGFloat = ChannelStripBayFloor.lounge) -> LoungeFit {
        let room = max(0, viewport)
        let floor = max(0, bayFloor)
        let share = room * loungeWaveFraction
        let wave = min(oneTrack, max(loungeWaveFloor, share))
        let stripStack = wave + spacing + floor
        let columnFloor = max(stripStack, panelFloor)
        if columnFloor <= room + 0.5 {
            let row = max(floor, room - spacing - wave)
            return LoungeFit(wave: wave, row: row, contentHeight: room, needsScroll: false)
        }
        let row = max(floor, columnFloor - spacing - wave)
        let content = max(columnFloor, wave + spacing + row)
        return LoungeFit(wave: wave, row: row, contentHeight: content, needsScroll: true)
    }
}

enum DeckColumnMetrics {
    static let dspWidth: CGFloat = 460
    static let masterWidth: CGFloat = 110
    static let gap: CGFloat = 10
    /// DSP pane, the gap beside it, and the Master strip.
    static var rightWidth: CGFloat { dspWidth + gap + masterWidth }
    /// Slim extras cluster once the DSP column is collapsed.
    static let slimExtrasWidth: CGFloat = 292
    /// New Track through Show DSP on one line. A second header line shortens the desk
    /// and was clipping the pan when DSP was hidden.
    static let oneLineExtras: CGFloat = 600
}

/// Buttons wrap inside their own column. Each button is drawn once.
struct DeckWrapLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 4
    var alignTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(maxWidth: proposal.width, subviews: subviews)
        let height = lines.reduce(CGFloat(0)) { $0 + $1.height }
            + lineSpacing * CGFloat(max(0, lines.count - 1))
        let used = lines.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let lines = lines(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        var index = 0
        for line in lines {
            var x = alignTrailing ? bounds.maxX - line.width : bounds.minX
            for size in line.sizes {
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + spacing
                index += 1
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(maxWidth: CGFloat?, subviews: Subviews) -> [Line] {
        let limit = maxWidth ?? .greatestFiniteMagnitude
        var lines: [Line] = []
        var line = Line()
        func commit() {
            guard !line.sizes.isEmpty else { return }
            lines.append(line)
            line = Line()
        }
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let next = line.sizes.isEmpty ? size.width : line.width + spacing + size.width
            if !line.sizes.isEmpty, next > limit + 0.5 {
                commit()
            }
            if !line.sizes.isEmpty { line.width += spacing }
            line.width += size.width
            line.height = max(line.height, size.height)
            line.sizes.append(size)
        }
        commit()
        return lines
    }
}

struct DeckHideDSPButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("HIDE DSP")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .buttonStyle(MixerGhostButtonStyle(compact: true))
        .fixedSize(horizontal: true, vertical: false)
        .help("Hide this panel. Sound is unchanged. SEL or Show DSP brings it back.")
        .accessibilityIdentifier("decks.hideDSP")
    }
}

/// Lounge header when a mixer is open. Playback sits over the waveform. Extras sit over DSP and Master.
struct DeckLoungeHeader: View {
    @ObservedObject var session: MixerSession
    var reorderStrips: Bool
    var dspPanelVisible: Bool
    var showDSPButton: Bool
    var onBackToTop: () -> Void
    var onTogglePlay: () -> Void
    var onStandby: () -> Void
    var onRecord: () -> Void
    var onNewTrack: () -> Void
    var onRemoveTrack: () -> Void
    var onToggleReorder: () -> Void
    var onInput: () -> Void
    var onAddSelected: () -> Void
    var onExport: () -> Void
    var onShowDSP: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: DeckColumnMetrics.gap) {
            playbackColumn
            extrasColumn
        }
    }

    private var playbackColumn: some View {
        HStack(alignment: .center, spacing: 8) {
            wordmark
            DeckWrapLayout {
                ghost("BACK TO TOP", help: "Jump to the start of the timeline", action: onBackToTop)
                Button(action: onTogglePlay) {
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
                Button("STANDBY", action: onStandby)
                    .buttonStyle(MixerStandbyButtonStyle(engaged: session.isRecordStandby))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(session.isBouncing || session.isRecording)
                    .help("Live input meters on armed strips — does not write takes. Record starts tape. Monitor mics on your interface.")
                if session.isRecording {
                    Button("STOP REC", action: onRecord)
                        .buttonStyle(MixerRecordButtonStyle())
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(session.isBouncing)
                        .help("Stop recording. The take is renamed into TheValet. Back to Lounge does not stop a take.")
                    Text("Dropouts: \(session.recordDropouts)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(session.recordDropouts > 0 ? Color.red : MixerTheme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    ghost(
                        "RECORD",
                        enabled: !session.isBouncing,
                        help: "Records every speaker strip that has an IN. Overwrites from the playhead. Monitor mics on your interface — TheDecks does not play the mic back. Standby is optional.",
                        action: onRecord
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var extrasColumn: some View {
        DeckWrapLayout(alignTrailing: true) {
            ghost(
                "NEW TRACK",
                identifier: "decks.newTrack",
                label: ProducerTrackControls.newTrackTitle,
                enabled: !session.isRecording,
                help: "Adds an empty speaker strip. If the mixer is not open yet, this starts it and adds the strip. Arm IN, then Record.",
                action: onNewTrack
            )
            ghost(
                "REMOVE TRACK",
                identifier: "decks.removeTrack",
                label: ProducerTrackControls.removeTrackTitle,
                enabled: !session.isRecording && session.canRemoveStrip(session.selectedChannelID),
                help: session.allowRemovingTracksWithAudio
                    ? "Removes the selected track. Asks first if it has audio."
                    : "Removes the selected empty speaker strip. Strips that already have audio stay.",
                action: onRemoveTrack
            )
            Button(action: onToggleReorder) {
                Text("REORDER")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
            }
            .buttonStyle(MixerGhostButtonStyle(engaged: reorderStrips))
            .fixedSize(horizontal: true, vertical: false)
            .disabled(session.isRecording)
            .accessibilityIdentifier("decks.reorder")
            .accessibilityLabel(ProducerTrackControls.reorderTitle)
            .help(reorderStrips ? "Reorder is on. Drag strips, then click Reorder again." : "Turn on drag-to-reorder for the strips.")
            ghost(
                ProducerTrackControls.inputDeviceButtonTitle,
                identifier: "decks.inputDevice",
                label: ProducerTrackControls.inputDeviceTitle,
                enabled: !session.isRecording,
                help: "Choose the audio interface TheDecks records from. With no session yet, this opens an empty mixer and then the list.",
                action: onInput
            )
            if session.addSelectedLivesInValet == false {
                ghost(
                    "ADD SELECTED",
                    identifier: "fixer.addSelected",
                    enabled: !session.isRecording,
                    help: "Add the file selected in TheValet. A mono file becomes a speaker strip. A stereo file becomes a music strip.",
                    action: onAddSelected
                )
            }
            ghost(
                "EXPORT",
                identifier: "decks.export",
                enabled: canExport,
                help: "Bounce the mix into TheValet.",
                action: onExport
            )
            if showDSPButton {
                ghost(
                    "SHOW DSP",
                    identifier: "decks.showDSP",
                    help: "Show this panel. Sound is unchanged.",
                    action: onShowDSP
                )
            }
        }
        .frame(
            minWidth: dspPanelVisible ? DeckColumnMetrics.rightWidth : DeckColumnMetrics.slimExtrasWidth,
            idealWidth: dspPanelVisible ? DeckColumnMetrics.rightWidth : DeckColumnMetrics.oneLineExtras,
            maxWidth: dspPanelVisible ? DeckColumnMetrics.rightWidth : .infinity,
            alignment: .trailing
        )
        .layoutPriority(dspPanelVisible ? 0 : 1)
    }

    private var wordmark: some View {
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
    }

    private var canExport: Bool {
        DeckExportAccess.canPresent(
            blocksWhileRecording: true,
            hasSession: session.hasSession,
            frameCount: session.frameCount,
            isRecording: session.isRecording,
            isBouncing: session.isBouncing
        )
    }

    private func ghost(
        _ title: String,
        identifier: String? = nil,
        label: String? = nil,
        enabled: Bool = true,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .buttonStyle(MixerGhostButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!enabled)
        .help(help)
        .modifier(DeckButtonIdentity(identifier: identifier, label: label))
    }
}
