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

    /// Selecting a strip or Master leaves the panel where Show DSP / Hide DSP put it.
    mutating func selectChannel() {}
}

/// Lounge mixdown label. Header buttons are uppercase text; the style does not change case.
enum DeckLoungeExportLabel {
    static let header = "EXPORT TO THEVALET"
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

    /// Walks up from the hit view. A SwiftUI TextEditor is an `NSScrollView` whose
    /// document view is an `NSTextView`, clipped by an `NSClipView`. A click can land
    /// on that scroll view or clip view instead of the text view. A plain scroll view
    /// (a list or a waveform) has some other document view and stays a normal click.
    public static func hitIsTextInput(_ view: NSView?) -> Bool {
        var current = view
        while let view = current {
            if view is NSTextView || view is NSTextField { return true }
            if let scroll = view as? NSScrollView, scroll.documentView is NSTextView { return true }
            if let clip = view as? NSClipView, clip.documentView is NSTextView { return true }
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

/// The window a Lounge monitor was installed for. The monitor closure reads
/// `window` when the event arrives, after the view has been attached.
@MainActor
public final class DeskHostWindow {
    public weak var window: NSWindow?
    public init() {}
}

/// Local monitors see every window in the app. Lounge click and Space handlers
/// act only on the desk that installed them.
@MainActor
public enum DeskEventScope {
    public static func isOwnWindow(_ window: NSWindow?, host: NSWindow?) -> Bool {
        guard let host, let window else { return false }
        return window === host
    }
}

/// Writes the SwiftUI view's window into `host` once AppKit has attached it.
public struct DeskHostWindowReader: NSViewRepresentable {
    public var host: DeskHostWindow

    public init(host: DeskHostWindow) {
        self.host = host
    }

    public func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        let host = host
        if let window = nsView.window {
            host.window = window
        } else {
            DispatchQueue.main.async {
                host.window = nsView.window
            }
        }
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

    /// Lounge-only tighter rhythm. Standalone keeps the constants above.
    /// Header gap 3→2, insert gap 5→3, section gap 8→5, link row 22→14,
    /// fader throw 90→78, padding 8→6, mute row 28→26, pan block 30→28.
    static let compactHeaderGap: CGFloat = 2
    static let compactFxGap: CGFloat = 3
    static let compactLinkGap: CGFloat = 14
    /// 78 pt travel + 22 pt cap + readout, caption, and the two gaps (34). Same as `VerticalFader.compactMinSectionHeight`.
    static let compactFaderMin: CGFloat = 134
    static let compactSectionGap: CGFloat = 5
    static let compactStripPadding: CGFloat = 12
    static let compactMuteRow: CGFloat = 26
    static let compactPanBlock: CGFloat = 28

    static func points(showsRemoveButton: Bool, compact: Bool = false) -> CGFloat {
        let headerGap = compact ? compactHeaderGap : Self.headerGap
        let fxGap = compact ? compactFxGap : Self.fxGap
        let link = compact ? compactLinkGap : linkGap
        let fader = compact ? compactFaderMin : faderMin
        let mute = compact ? compactMuteRow : muteRow
        let pan = compact ? compactPanBlock : panBlock
        let section = compact ? compactSectionGap : sectionGap
        let pad = compact ? compactStripPadding : stripPadding
        let header = nameRow + headerGap + fileRow + headerGap + inputRow
        let fx = fxRows * fxRow + (fxRows - 1) * fxGap + reorderHint
        var sections = [header, bypassRow, fx, link, fader, mute, pan]
        if showsRemoveButton { sections.append(removeButton) }
        let gaps = section * CGFloat(sections.count - 1)
        return sections.reduce(0, +) + gaps + pad + clusterPadding + clipGuard
    }

    /// Lounge hides the per-strip Remove button.
    static var lounge: CGFloat { points(showsRemoveButton: false) }
    /// Same strip with the Lounge spacing. Standalone does not use this.
    static var loungeCompact: CGFloat { points(showsRemoveButton: false, compact: true) }
}

/// All Tracks versus the single waveform. Only the All Tracks button and the one-track button change it.
struct DeckWaveformScope: Equatable {
    var showAllTracks = false

    mutating func showAll() { showAllTracks = true }
    mutating func showOne() { showAllTracks = false }

    /// Selecting a strip or Master leaves the waveform where the button put it.
    mutating func selectChannel() {}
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

    /// Lounge desk. All Tracks and one track share this box. The strip row never goes below `bayFloor`.
    /// The box aims for two lanes, or three when the strip still fits with a little room to spare.
    /// It stays at least `loungeWaveFloor`. It does not grow with the lane count.
    /// If two lanes plus the strip are taller than the room, the waveform gives up height
    /// down to `loungeWaveFloor` before the room scrolls. A shorter room scrolls to the pan.
    struct LoungeFit: Equatable {
        var wave: CGFloat
        var row: CGFloat
        var contentHeight: CGFloat
        var needsScroll: Bool
    }

    /// Lane face inside `OverviewWaveformView`.
    static let overviewLane: CGFloat = 44
    static let overviewLaneGap: CGFloat = 4
    /// Title, clock, hint, and the padding above the lanes.
    static let overviewChrome: CGFloat = 78
    /// Shortest waveform box. Two lanes is the normal height; this is only the floor.
    static let loungeWaveFloor: CGFloat = 90
    /// Matches the selected-channel panel's shortest height.
    static let panelFloor: CGFloat = 600

    static func overviewBox(lanes: Int) -> CGFloat {
        let count = max(1, lanes)
        let stack = CGFloat(count) * overviewLane + CGFloat(max(0, count - 1)) * overviewLaneGap
        return overviewChrome + stack
    }

    static var twoLaneBox: CGFloat { overviewBox(lanes: 2) }
    static var threeLaneBox: CGFloat { overviewBox(lanes: 3) }

    static func loungeFit(viewport: CGFloat, bayFloor: CGFloat = ChannelStripBayFloor.lounge) -> LoungeFit {
        let room = max(0, viewport)
        let floor = max(0, bayFloor)
        let two = twoLaneBox
        let three = threeLaneBox
        func fits(_ wave: CGFloat, slack: CGFloat = 0) -> Bool {
            wave + spacing + floor + slack <= room + 0.5
        }
        func placed(_ wave: CGFloat, scrolls: Bool) -> LoungeFit {
            if scrolls {
                let stack = wave + spacing + floor
                return LoungeFit(wave: wave, row: floor, contentHeight: stack, needsScroll: true)
            }
            let row = max(floor, room - spacing - wave)
            return LoungeFit(wave: wave, row: row, contentHeight: room, needsScroll: false)
        }
        // Three lanes only when the pan still has a little air under it.
        if fits(three, slack: 12) { return placed(three, scrolls: false) }
        if fits(two) { return placed(two, scrolls: false) }
        // Shorten the waveform before the room scrolls. Never under the floor when the room allows it.
        let budget = room - spacing - floor
        if budget >= loungeWaveFloor - 0.5 {
            let wave = min(two, max(loungeWaveFloor, budget))
            return placed(wave, scrolls: false)
        }
        let wave = room >= loungeWaveFloor ? loungeWaveFloor : max(0, min(two, room))
        return placed(wave, scrolls: true)
    }
}

enum DeckColumnMetrics {
    static let gap: CGFloat = 10
}

struct DeckHideDSPButton: View {
    var action: () -> Void
    @Environment(\.kitLounge) private var kitLounge

    var body: some View {
        Button(action: action) {
            Text(LoungeFace.buttonTitle("HIDE DSP", lounge: kitLounge))
                .font(.system(size: kitLounge ? LoungeFace.buttonFontSize : 11, weight: kitLounge ? .semibold : .bold, design: kitLounge ? .default : .rounded))
                .lineLimit(1)
        }
        .buttonStyle(MixerGhostButtonStyle(compact: true))
        .fixedSize(horizontal: true, vertical: false)
        .help(DeckStatusCopy.hideDSPHelp)
        .accessibilityIdentifier("decks.hideDSP")
    }
}

/// Lounge header when a mixer is open. Transport stays on one line. Track buttons sit on that
/// same line, or on one extra line when the window is narrow. DSP shown and hidden use this same row.
struct DeckLoungeHeader: View {
    @ObservedObject var session: MixerSession
    var reorderStrips: Bool
    var dspPanelVisible: Bool
    var showDSPButton: Bool
    var onBackToTop: () -> Void
    var onTogglePlay: () -> Void
    var onStop: () -> Void
    var onStandby: () -> Void
    var onRecord: () -> Void
    var onNewTrack: () -> Void
    var onRemoveTrack: () -> Void
    var onToggleReorder: () -> Void
    var onInput: () -> Void
    var onAddSelected: () -> Void
    var onExport: () -> Void
    var onShowDSP: () -> Void

    private enum ExtraSpan {
        case all
        case top
        case bottom
    }

    var body: some View {
        HStack(alignment: .center, spacing: DeckColumnMetrics.gap) {
            Text(CougarCalcBrand.versionLabel)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.lime)
                .lineLimit(1)
                .fixedSize()
            transport
                .fixedSize(horizontal: true, vertical: true)
                .layoutPriority(2)
            extrasFit
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(dspPanelVisible ? "decks.loungeHeader" : "decks.loungeHeader")
    }

    /// Back, Play, and Stop stay on one line with Standby and Record. They do not stack.
    private var transport: some View {
        HStack(spacing: 6) {
            LoungeTransportStrip(
                isPlaying: session.loungeTimelinePlaying,
                current: session.loungeTransportSeconds(session.playheadFrame),
                total: session.loungeTransportSeconds(session.frameCount),
                cyan: MixerTheme.cyan,
                text: MixerTheme.textPrimary,
                field: MixerTheme.bgBottom,
                ink: MixerTheme.bgBottom,
                buttonsEnabled: !session.isRecording,
                onBack: onBackToTop,
                onPlayPause: onTogglePlay,
                onStop: onStop
            )
            DeckSampleRateReadout(sampleRate: session.sampleRate)
            Button(LoungeFace.buttonTitle("STANDBY"), action: onStandby)
                .buttonStyle(MixerStandbyButtonStyle(engaged: session.isRecordStandby))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(session.isBouncing || session.isRecording)
                .help("Live input meters on armed strips — does not write takes. Record starts tape. Monitor mics on your interface.")
            if session.isRecording {
                Button(LoungeFace.buttonTitle("STOP REC"), action: onRecord)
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
    }

    /// One row at full size, then a tighter row, then one extra row. Never more than two.
    private var extrasFit: some View {
        ViewThatFits(in: .horizontal) {
            extrasLine(compact: false, split: false)
            extrasLine(compact: true, split: false)
            extrasLine(compact: true, split: true)
        }
    }

    private func extrasLine(compact: Bool, split: Bool) -> some View {
        Group {
            if split {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 6) { extraButtons(compact: compact, span: .top) }
                    HStack(spacing: 6) { extraButtons(compact: compact, span: .bottom) }
                }
            } else {
                HStack(spacing: 6) { extraButtons(compact: compact, span: .all) }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    @ViewBuilder
    private func extraButtons(compact: Bool, span: ExtraSpan) -> some View {
        let top = span == .all || span == .top
        let bottom = span == .all || span == .bottom
        if top {
            ghost(
                "NEW TRACK",
                identifier: "decks.newTrack",
                label: ProducerTrackControls.newTrackTitle,
                compact: compact,
                enabled: !session.isRecording,
                help: "Adds an empty speaker strip. If the mixer is not open yet, this starts it and adds the strip. Arm IN, then Record.",
                action: onNewTrack
            )
            ghost(
                "REMOVE TRACK",
                identifier: "decks.removeTrack",
                label: ProducerTrackControls.removeTrackTitle,
                compact: compact,
                enabled: !session.isRecording && session.canRemoveStrip(session.selectedChannelID),
                help: session.allowRemovingTracksWithAudio
                    ? "Removes the selected track. Asks first if it has audio."
                    : "Removes the selected empty speaker strip. Strips that already have audio stay.",
                action: onRemoveTrack
            )
            Button(action: onToggleReorder) {
                Text(LoungeFace.buttonTitle("REORDER"))
                    .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                    .lineLimit(1)
            }
            .buttonStyle(MixerGhostButtonStyle(engaged: reorderStrips, compact: compact))
            .fixedSize(horizontal: true, vertical: false)
            .disabled(session.isRecording)
            .accessibilityIdentifier("decks.reorder")
            .accessibilityLabel(ProducerTrackControls.reorderTitle)
            .help(reorderStrips ? "Reorder is on. Drag strips, then click Reorder again." : "Turn on drag-to-reorder for the strips.")
        }
        if bottom {
            ghost(
                ProducerTrackControls.inputDeviceButtonTitle,
                identifier: "decks.inputDevice",
                label: ProducerTrackControls.inputDeviceTitle,
                compact: compact,
                enabled: !session.isRecording,
                help: "Choose the audio interface TheDecks records from. With no session yet, this opens an empty mixer and then the list.",
                action: onInput
            )
            if session.addSelectedLivesInValet == false {
                ghost(
                    "ADD SELECTED",
                    identifier: "fixer.addSelected",
                    compact: compact,
                    enabled: !session.isRecording,
                    help: "Add the file selected in TheValet. A mono file becomes a speaker strip. A stereo file becomes a music strip.",
                    action: onAddSelected
                )
            }
            ghost(
                DeckLoungeExportLabel.header,
                identifier: "decks.export",
                compact: compact,
                enabled: canExport,
                help: "Bounce the mix into TheValet.",
                action: onExport
            )
            if showDSPButton {
                ghost(
                    "SHOW DSP",
                    identifier: "decks.showDSP",
                    compact: compact,
                    help: "Show this panel. Sound is unchanged.",
                    action: onShowDSP
                )
            }
        }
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
        compact: Bool = false,
        enabled: Bool = true,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(LoungeFace.buttonTitle(title))
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .lineLimit(1)
        }
        .buttonStyle(MixerGhostButtonStyle(compact: compact))
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!enabled)
        .help(help)
        .modifier(DeckButtonIdentity(identifier: identifier, label: label))
    }
}

/// Compact session-rate text for the Decks transport. Whole kilohertz drop the
/// decimal (`48 kHz`); others keep one digit (`44.1 kHz`).
enum DeckSampleRateFormat {
    static func label(_ rate: Double) -> String {
        guard rate.isFinite, rate > 0 else { return "— kHz" }
        let kilo = rate / 1_000
        let tenths = (kilo * 10).rounded() / 10
        if abs(tenths - tenths.rounded()) < 0.05 {
            return "\(Int(tenths.rounded())) kHz"
        }
        return String(format: "%.1f kHz", tenths)
    }
}

/// Dim sample-rate readout that sits beside the transport clock.
struct DeckSampleRateReadout: View {
    var sampleRate: Double

    var body: some View {
        HStack(spacing: 5) {
            Text("·")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.textSecondary.opacity(0.45))
            Text(DeckSampleRateFormat.label(sampleRate))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(MixerTheme.textSecondary.opacity(0.78))
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .help("Session sample rate")
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("decks.sampleRate")
        .accessibilityLabel(DeckSampleRateFormat.label(sampleRate))
    }
}
