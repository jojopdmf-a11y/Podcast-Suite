import AppKit
import SwiftUI

/// Inspector for the selected channel: RTA + full DSP strip (mirrors channel ON/BYP).
struct SelectedChannelPanel: View {
    @Binding var channel: ChannelStripState
    @ObservedObject var session: MixerSession
    var rtaBins: [Float]
    /// Polled by the clip lamp. True for about 2 seconds after the post-gain input hits 0 dBFS.
    var inputIsClipping: () -> Bool = { false }
    var onChange: () -> Void
    /// Lounge only. Nil keeps the panel up, which is the standalone desk.
    var onHideDSP: (() -> Void)? = nil

    @State private var isRenaming = false
    @FocusState private var nameFieldFocused: Bool
    @State private var showSavePreset = false
    @State private var presetNameDraft = ""

    /// RTA keeps the bar-graph height it had before the header was tightened.
    /// The points that header gave back, plus the hidden RTA label row, go to EQ 2520.
    /// Para EQ / De-ess and the bottom row keep these heights at every window size.
    /// The window minimum is the strip bay from job 6; this column’s own floor stays 600.
    enum Layout {
        static let gap: CGFloat = 5
        static let sideInset: CGFloat = 4
        /// Para EQ and De-ess. Fixed. Holds the larger knobs and the De-ess GR meter.
        static let midRowH: CGFloat = 136
        /// De-verb, Ambience, and Leveler. Fixed.
        static let bottomRowH: CGFloat = 150
        /// De-verb : Ambience : Leveler. Leveler takes the rest.
        static let deVerbShare: CGFloat = 82
        static let ambienceShare: CGFloat = 96
        static let levelerShare: CGFloat = 110
        /// Name stack (~32), the 5 pt gap, and the stacked input-gain knob (71).
        static let legacyHeaderBlock: CGFloat = 108
        /// Name and input gain. The 34 pt knob face is 42 pt with its ring.
        static let headerTitleRow: CGFloat = 42
        /// DSP ALL, presets, and Hide DSP. `BypassToggle` is 26 pt.
        static let headerToolbarRow: CGFloat = 26
        /// Space between the title row and the toolbar.
        static let headerRowGap: CGFloat = 2
        /// Two-row header: title, gap, and toolbar.
        static let headerBlock: CGFloat = headerTitleRow + headerRowGap + headerToolbarRow
        /// Points the tighter header returns to the card column. EQ 2520 receives them.
        static var headerSavings: CGFloat { legacyHeaderBlock - headerBlock }
        /// `"RTA"` / `"40 Hz → 16 kHz"` row plus the 4 pt gap under it. Hidden on this panel.
        static let rtaLabelRow: CGFloat = 15

        /// Card column under the header. Panel padding is `gap` on top and bottom, plus the gap under the header.
        static func cardColumnHeight(panelHeight: CGFloat) -> CGFloat {
            max(0, panelHeight - gap * 3 - headerBlock)
        }

        /// Room left for RTA and EQ 2520 after the fixed module rows.
        static func shareBudget(columnHeight: CGFloat, voice: Bool) -> CGFloat {
            let fixed = voice ? midRowH + bottomRowH : 0
            let gaps = gap * CGFloat(voice ? 3 : 1)
            return max(0, columnHeight - fixed - gaps)
        }

        /// Half of `shareBudget`. Used to remember the RTA's height before the header shrink.
        static func equalShare(columnHeight: CGFloat, voice: Bool) -> CGFloat {
            shareBudget(columnHeight: columnHeight, voice: voice) / 2
        }

        /// RTA frame with the label row removed, so the bars keep the height they had before the header was tightened.
        static func rtaHeight(columnHeight: CGFloat, voice: Bool) -> CGFloat {
            let preserved = equalShare(columnHeight: max(0, columnHeight - headerSavings), voice: voice)
            let withoutLabel = max(0, preserved - rtaLabelRow)
            return min(withoutLabel, shareBudget(columnHeight: columnHeight, voice: voice))
        }

        /// EQ 2520 gets its old share plus the height the header and the hidden RTA label gave back.
        static func eqHeight(columnHeight: CGFloat, voice: Bool) -> CGFloat {
            max(0, shareBudget(columnHeight: columnHeight, voice: voice) - rtaHeight(columnHeight: columnHeight, voice: voice))
        }
    }

    /// Does not set the window minimum. The strip bay does (job 6).
    static let minimumHeight: CGFloat = DeckWaveformColumn.panelFloor

    /// Speaker and stereo strips. Double-click the name. The session stores it.
    private var canRename: Bool { true }

    /// One face size for every rotary, including the header INPUT GAIN knob.
    private let cardKnob: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.gap) {
            header
            cardColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, Layout.sideInset)
        .padding(.vertical, Layout.gap)
        .frame(width: 460, alignment: .topLeading)
        .frame(minHeight: Self.minimumHeight, maxHeight: .infinity, alignment: .top)
        .background(APILook.charcoal)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(APILook.accentBlue.opacity(0.55), lineWidth: 1.2)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: channel) { _, _ in onChange() }
        .onAppear { session.reloadChannelDSPPresets() }
        .sheet(isPresented: $showSavePreset) {
            savePresetSheet
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Layout.headerRowGap) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    nameControl
                    channelSubtitle
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                inputGainCluster
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(height: Layout.headerTitleRow, alignment: .center)

            HStack(alignment: .center, spacing: 6) {
                if !channel.isStereo {
                    dspAllInline
                    Rectangle()
                        .fill(APILook.border.opacity(0.85))
                        .frame(width: 1, height: 14)
                }
                dspPresetControls
                Spacer(minLength: 4)
                if let onHideDSP {
                    DeckHideDSPButton(action: onHideDSP)
                }
            }
            .frame(height: Layout.headerToolbarRow, alignment: .center)
        }
        .frame(height: Layout.headerBlock, alignment: .center)
    }

    private var channelSubtitle: some View {
        HStack(spacing: 6) {
            Text("SELECTED CHANNEL")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(APILook.accentBlue)
                .lineLimit(1)
                .fixedSize()
            Text("Export name → \(channel.bounceStemBaseName)_fixed.wav")
                .font(.system(size: 7, weight: .medium, design: .monospaced))
                .foregroundStyle(APILook.labelDim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(channel.fileURL?.lastPathComponent ?? "—")
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(APILook.labelDim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder
    private var nameControl: some View {
        if canRename && isRenaming {
            TextField("Channel name", text: $channel.name)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(APILook.label)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(APILook.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(APILook.accentBlue.opacity(0.7), lineWidth: 1)
                )
                .focused($nameFieldFocused)
                .onSubmit { commitRename() }
                .onChange(of: nameFieldFocused) { _, focused in
                    if !focused { commitRename() }
                }
        } else {
            Text(channel.name)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(APILook.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .help(canRename ? "Double-click to rename" : channel.name)
                .onTapGesture(count: 2) {
                    guard canRename else { return }
                    isRenaming = true
                    DispatchQueue.main.async { nameFieldFocused = true }
                }
        }
    }

    private var dspAllInline: some View {
        HStack(spacing: 4) {
            BypassToggle(bypass: $channel.dspBypass)
            Text("DSP ALL")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(channel.dspBypass ? APILook.labelDim : APILook.ledGreen)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var dspPresetControls: some View {
        HStack(spacing: 4) {
            Menu("Presets") {
                if session.savedChannelDSPPresets.isEmpty {
                    Button("No presets") {}
                        .disabled(true)
                } else {
                    ForEach(session.savedChannelDSPPresets) { preset in
                        Button(preset.name) {
                            session.applySavedChannelDSPPreset(named: preset.name)
                        }
                    }
                }
                Divider()
                Button("Save Preset…") {
                    presetNameDraft = channel.name
                    showSavePreset = true
                }
                if session.savedChannelDSPPresets.isEmpty == false {
                    Menu("Delete Preset") {
                        ForEach(session.savedChannelDSPPresets) { preset in
                            Button(preset.name, role: .destructive) {
                                session.deleteChannelDSPPreset(named: preset.name)
                            }
                        }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .help("Load, save, or delete a channel DSP preset")

            Button("Copy") { session.copySelectedChannelDSP() }
                .buttonStyle(MixerGhostButtonStyle(compact: true))
                .help("Copy this channel’s DSP")
            Button("Paste") { session.pasteCopiedChannelDSP() }
                .buttonStyle(MixerGhostButtonStyle(compact: true))
                .disabled(session.copiedChannelDSP == nil)
                .help("Paste copied DSP onto this channel")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var savePresetSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save Preset")
                .font(.system(size: 14, weight: .bold, design: .rounded))
            TextField("Preset name", text: $presetNameDraft)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { showSavePreset = false }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    session.saveSelectedChannelDSPPreset(named: presetNameDraft)
                    showSavePreset = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    /// Input trim sits in the header. The clip lamp is the signal right after this gain.
    private var inputGainCluster: some View {
        HStack(alignment: .center, spacing: 6) {
            InputClipLamp(isClipping: inputIsClipping)
            DSPPanelKnob(
                value: Binding(
                    get: { channel.inputGainDb },
                    set: {
                        channel.inputGainDb = $0
                        channel.clampInputGain()
                    }
                ),
                range: ChannelStripState.minInputGainDb...ChannelStripState.maxInputGainDb,
                label: "INPUT GAIN",
                valueText: { abs($0) < 0.05 ? "0.0" : String(format: "%+.1f", $0) },
                diameter: cardKnob,
                defaultValue: 0,
                dragSensitivity: 0.55,
                step: 0.5,
                inline: true
            )
            .help("Trim before DSP (−18…+36 dB). The strip IN meter reads after this gain. Double-click to reset. Drag snaps to 0.5 dB.")
        }
    }

    private func commitRename() {
        channel.commitDisplayName()
        isRenaming = false
        nameFieldFocused = false
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private func flowNumber(_ slot: ChannelDSPSlot) -> Int {
        (channel.dspOrder.firstIndex(of: slot) ?? 0) + 1
    }

    /// RTA stays at its previous height. EQ 2520 receives the space the header gave back.
    private var cardColumn: some View {
        GeometryReader { geo in
            let gap = Layout.gap
            let voice = !channel.isStereo
            let inner = geo.size.width
            let rta = Layout.rtaHeight(columnHeight: geo.size.height, voice: voice)
            let eq = Layout.eqHeight(columnHeight: geo.size.height, voice: voice)
            let shares = Layout.deVerbShare + Layout.ambienceShare + Layout.levelerShare
            let deVerbW = (inner - gap * 2) * Layout.deVerbShare / shares
            let ambienceW = (inner - gap * 2) * Layout.ambienceShare / shares
            VStack(alignment: .leading, spacing: gap) {
                RTAView(bins: rtaBins, apiStyle: true, showHeader: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .frame(height: rta)
                eqCard
                    .frame(height: eq, alignment: .top)
                if voice {
                    HStack(alignment: .top, spacing: gap) {
                        paraCard
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        deessCard
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .frame(height: Layout.midRowH)
                    HStack(alignment: .top, spacing: gap) {
                        deVerbCard
                            .frame(width: deVerbW)
                            .frame(maxHeight: .infinity, alignment: .top)
                        ambienceCard
                            .frame(width: ambienceW)
                            .frame(maxHeight: .infinity, alignment: .top)
                        levelerCard
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .frame(height: Layout.bottomRowH)
                }
            }
            .frame(width: inner, height: geo.size.height, alignment: .top)
        }
        .opacity(channel.dspBypass && !channel.isStereo ? 0.55 : 1)
    }

    private var eqCard: some View {
        dspCard(
            title: "EQ 2520",
            subtitle: "10-band graphic · ±16 dB · 0.5 dB detents",
            bypass: $channel.eq.bypass,
            flow: flowNumber(.eq),
            dotOn: !channel.eq.bypass && !channel.dspBypass,
            expands: true,
            fillsBody: true
        ) {
            HStack(alignment: .center, spacing: 4) {
                API560EQView(eq: $channel.eq)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                hpfKnob
                    .frame(width: 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var hpfKnob: some View {
        DSPPanelKnob(
            value: Binding(
                get: { channel.eq.hpfHz < HighPass24DSP.minHz ? 0 : channel.eq.hpfHz },
                set: { raw in
                    if raw < HighPass24DSP.minHz {
                        channel.eq.hpfHz = 0
                    } else {
                        channel.eq.hpfHz = min(HighPass24DSP.maxHz, raw)
                    }
                }
            ),
            range: 0...HighPass24DSP.maxHz,
            label: "HPF",
            valueText: { Self.hpfReadout($0) },
            diameter: cardKnob,
            defaultValue: 0,
            dragSensitivity: 0.35
        )
        .help("24 dB/oct high-pass. Double-click for off.")
    }

    /// Frequency readout for the HPF knob. Off stays OFF. kHz only if the cutoff is ever shown that way.
    private static func hpfReadout(_ hz: Float) -> String {
        if hz < HighPass24DSP.minHz { return "OFF" }
        if hz >= 1_000 {
            let k = hz / 1_000
            return String(format: k >= 10 ? "%.1f kHz" : "%.2f kHz", k)
        }
        return String(format: "%.0f Hz", hz)
    }

    private var paraCard: some View {
        dspCard(
            title: "PARA EQ",
            subtitle: nil,
            bypass: $channel.para.bypass,
            flow: flowNumber(.eq),
            dotOn: !channel.para.bypass && !channel.dspBypass,
            expands: true,
            fillsBody: true
        ) {
            ParaEQView(para: $channel.para, knob: cardKnob, showsCaption: false)
        }
    }

    private var deessCard: some View {
        dspCard(
            title: "DE-ESS",
            subtitle: nil,
            bypass: $channel.deess.bypass,
            flow: flowNumber(.deess),
            dotOn: !channel.deess.bypass && !channel.dspBypass,
            expands: true,
            fillsBody: true,
            headerExtra: AnyView(listenButton)
        ) {
            DeEsserView(deess: $channel.deess, grDb: channel.deessGRDb, knob: cardKnob)
        }
    }

    private var listenButton: some View {
        Button {
            channel.deessListen.toggle()
        } label: {
            DSPBevelPillLabel(
                title: "LISTEN",
                lit: channel.deessListen,
                kind: channel.deessListen ? .gold : .off,
                fontSize: 8,
                horizontal: 7,
                vertical: 2
            )
        }
        .buttonStyle(.plain)
        .help("Monitor only: this channel’s output becomes the de-ess band at FREQ and WIDTH. Not recorded, not exported, and it turns off when a session loads.")
    }

    private var deVerbCard: some View {
        dspCard(
            title: "DE-VERB",
            subtitle: nil,
            bypass: $channel.voice.deVerbBypass,
            flow: flowNumber(.deVerb),
            dotOn: !channel.voice.deVerbBypass && !channel.dspBypass,
            expands: true,
            fillsBody: true
        ) {
            DSPPanelKnob(
                value: $channel.voice.deVerb,
                range: 0...1,
                label: "AMOUNT",
                valueText: { String(format: "%.0f%%", $0 * 100) },
                diameter: cardKnob,
                defaultValue: 0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var ambienceCard: some View {
        dspCard(
            title: "AMBIENCE",
            subtitle: nil,
            bypass: $channel.voice.wetterBypass,
            flow: flowNumber(.wetter),
            dotOn: !channel.voice.wetterBypass && !channel.dspBypass,
            expands: true,
            fillsBody: true
        ) {
            HStack(alignment: .center, spacing: 6) {
                DSPPanelKnob(
                    value: $channel.voice.wetter,
                    range: 0...1,
                    label: "AMOUNT",
                    valueText: { String(format: "%.0f%%", $0 * 100) },
                    diameter: cardKnob,
                    defaultValue: 0
                )
                DSPSegmentedSelector(
                    options: Array(WetterRoom.allCases),
                    title: { $0.title },
                    isSelected: { channel.voice.wetterRoom == $0 },
                    help: { $0.help },
                    select: { channel.voice.wetterRoom = $0 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var levelerCard: some View {
        dspCard(
            title: "LEVELER",
            subtitle: nil,
            bypass: $channel.voice.levelerBypass,
            flow: flowNumber(.leveler),
            dotOn: !channel.voice.levelerBypass && !channel.dspBypass,
            expands: true,
            fillsBody: true
        ) {
            VStack(spacing: 4) {
                gateButton
                HStack(alignment: .center, spacing: 4) {
                    driveKnob
                    limiterKnob
                    HStack(alignment: .bottom, spacing: 4) {
                        LevelerDynMeter(db: channel.levelerBoostDb, maxDb: 24, label: "BST", fromBottom: true)
                        LevelerDynMeter(db: channel.levelerGRDb, maxDb: 24, label: "GR", fromBottom: false)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var driveKnob: some View {
        DSPPanelKnob(
            value: Binding(
                get: { channel.voice.levelerDriveDb },
                set: {
                    channel.voice.levelerDriveDb = $0
                    channel.voice.clampLeveler()
                }
            ),
            range: 0...24,
            label: "DRIVE",
            valueText: { String(format: "%+.1f", $0) },
            diameter: cardKnob,
            defaultValue: 0
        )
        .frame(maxWidth: .infinity)
    }

    private var limiterKnob: some View {
        DSPPanelKnob(
            value: Binding(
                get: { channel.voice.levelerLimiterDb },
                set: {
                    channel.voice.levelerLimiterDb = $0
                    channel.voice.clampLeveler()
                }
            ),
            range: -24...0,
            label: "LIMITER",
            valueText: { String(format: "%+.1f", $0) },
            diameter: cardKnob,
            defaultValue: 0
        )
        .frame(maxWidth: .infinity)
    }

    private var gateButton: some View {
        let on = channel.voice.levelerGate
        return Button {
            channel.voice.levelerGate.toggle()
        } label: {
            DSPBevelPillLabel(
                title: "GATE",
                lit: on,
                kind: on ? .blue : .off,
                fontSize: 9,
                vertical: 3,
                expands: true
            )
        }
        .buttonStyle(.plain)
        .help("On: a gentle gate under DRIVE so silence and room noise are not boosted. Default on.")
    }

    /// Fixed card. The number is this channel’s strip order. Cards themselves do not move.
    private func dspCard<Content: View>(
        title: String,
        subtitle: String?,
        bypass: Binding<Bool>,
        flow: Int,
        dotOn: Bool,
        expands: Bool = false,
        fillsBody: Bool = false,
        headerExtra: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let controlsLocked = bypass.wrappedValue || channel.dspBypass
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                CardBypassPill(bypass: bypass)
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(controlsLocked ? APILook.labelDim : APILook.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let headerExtra {
                    headerExtra
                }
                Spacer(minLength: 2)
                FlowDot(number: flow, on: dotOn)
            }
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(APILook.labelDim)
                    .lineLimit(1)
            }
            content()
                .frame(maxWidth: .infinity, maxHeight: fillsBody ? .infinity : nil, alignment: .topLeading)
                .opacity(controlsLocked ? 0.4 : 1)
                .allowsHitTesting(!controlsLocked)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: expands ? .infinity : nil, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: bypass.wrappedValue
                            ? [Color(white: 0.09), Color(white: 0.055)]
                            : [
                                Color(red: 0.15, green: 0.16, blue: 0.185),
                                Color(red: 0.09, green: 0.10, blue: 0.115)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.38), radius: 2.5, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(APILook.border, lineWidth: 1)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(bypass.wrappedValue ? 0.06 : 0.28))
                .frame(height: 1)
                .padding(.horizontal, 7)
                .padding(.top, 1)
                .allowsHitTesting(false)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(bypass.wrappedValue ? 0.22 : 0))
                .allowsHitTesting(false)
        )
    }
}

/// Card ON/BYP. Smaller bevelled capsule. DSP ALL and the master section keep `BypassToggle`.
private struct CardBypassPill: View {
    @Binding var bypass: Bool

    var body: some View {
        Button {
            bypass.toggle()
        } label: {
            DSPBevelPillLabel(
                title: bypass ? "BYP" : "ON",
                lit: true,
                kind: bypass ? .red : .green,
                fontSize: 8,
                fixedSize: CGSize(width: 32, height: 17)
            )
        }
        .buttonStyle(.plain)
        .help(bypass ? "Bypassed — click to engage" : "Engaged — click to bypass")
    }
}

private struct FlowDot: View {
    var number: Int
    var on: Bool

    var body: some View {
        Text("\(number)")
            .font(.system(size: 7, weight: .bold, design: .rounded))
            .foregroundStyle(Color(white: 0.04))
            .frame(width: 12, height: 12)
            .background(
                Circle().fill(on ? Color(red: 0.22, green: 0.89, blue: 0.48) : Color(white: 0.42))
            )
            .help("Signal-flow step on this channel’s strip. Drag the strip chips to change the order.")
    }
}

/// Red while any post-gain, pre-DSP sample is at 0 dBFS, then for about 2 seconds.
private struct InputClipLamp: View {
    var isClipping: () -> Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let on = isClipping()
            VStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(on ? APILook.ledRed : Color(red: 0.32, green: 0.06, blue: 0.05))
                    .frame(width: 18, height: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .stroke(Color.white.opacity(on ? 0.5 : 0.14), lineWidth: 0.8)
                    )
                    .shadow(color: on ? APILook.ledRed.opacity(0.95) : .clear, radius: on ? 5 : 0)
                Text("CLIP")
                    .font(.system(size: 7, weight: .bold, design: .rounded))
                    .foregroundStyle(on ? APILook.ledRed : APILook.labelDim)
            }
        }
        .help("Lights when the signal after input gain reaches 0 dBFS, before any DSP. Holds about 2 seconds, then clears.")
    }
}

private struct LevelerDynMeter: View {
    var db: Float
    var maxDb: Float
    var label: String
    /// BOOST fills from the bottom. GR fills from the top.
    var fromBottom: Bool

    var body: some View {
        VStack(spacing: 2) {
            DSPLEDSlot(
                fraction: CGFloat(min(1, max(0, db / max(0.001, maxDb)))),
                color: fromBottom ? APILook.ledGreen : APILook.ledYellow,
                fromBottom: fromBottom
            )
            .frame(width: 21)
            .frame(maxHeight: .infinity)
            Text(String(format: fromBottom ? "%+.1f" : "%.1f", max(0, db)))
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(db > 0.15 ? APILook.accentBlue : APILook.labelDim)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(APILook.labelDim)
        }
        .frame(width: 28)
        .frame(maxHeight: .infinity)
        .help(fromBottom ? "Leveler upward boost" : "Leveler downward gain reduction")
    }
}

struct DeEsserView: View {
    @Binding var deess: ChannelDeEsser
    var grDb: Float
    var knob: CGFloat = 24

    private var logFreq: Binding<Float> {
        Binding(
            get: { log2(max(ChannelDeEsser.minHz, deess.freqHz)) },
            set: {
                deess.freqHz = min(ChannelDeEsser.maxHz, max(ChannelDeEsser.minHz, exp2($0)))
                deess.clamp()
            }
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            DSPPanelKnob(
                value: logFreq,
                range: log2(ChannelDeEsser.minHz)...log2(ChannelDeEsser.maxHz),
                label: "FREQ",
                valueText: { Self.freqLabel(hz: exp2($0)) },
                diameter: knob,
                defaultValue: log2(Float(6_000)),
                dragSensitivity: 0.32
            )
            DSPPanelKnob(
                value: Binding(
                    get: { deess.thresholdDb },
                    set: {
                        deess.thresholdDb = $0
                        deess.clamp()
                    }
                ),
                range: ChannelDeEsser.minThresholdDb...ChannelDeEsser.maxThresholdDb,
                label: "THRESH",
                valueText: { String(format: "%+.0f", $0) },
                diameter: knob,
                defaultValue: 0,
                dragSensitivity: 0.45
            )
            DeEssGRMeter(grDb: grDb)
            DSPSegmentedSelector(
                options: Array(ParaEQWidth.allCases),
                title: { $0.title },
                isSelected: { deess.width == $0 },
                help: { _ in "Detection / reduction bandwidth — carries split vs wideband" },
                select: { deess.width = $0 }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .help(widthHelp)
    }

    private var widthHelp: String {
        switch deess.width {
        case .notch: return "Narrow split · surgical. LISTEN solos this band."
        case .narrow: return "Split leaning · voice ess. LISTEN solos this band."
        case .wide: return "Wideband leaning · broader. LISTEN solos this band."
        }
    }

    private static func freqLabel(hz: Float) -> String {
        if hz >= 1000 {
            return String(format: hz >= 10_000 ? "%.1fk" : "%.2fk", hz / 1000)
        }
        return String(format: "%.0f Hz", hz)
    }
}

/// Vertical De-ess gain-reduction bar beside THRESH. Display is 0…12 dB. Yellow while reduction is happening.
private struct DeEssGRMeter: View {
    var grDb: Float
    private let maxDisplay: Float = 12

    var body: some View {
        let active = grDb > 0.15
        VStack(spacing: 2) {
            DSPLEDSlot(
                fraction: CGFloat(min(1, max(0, grDb / maxDisplay))),
                color: active ? APILook.ledYellow : Color(white: 0.34),
                fromBottom: false
            )
            .frame(width: 12, height: 52)
            Text(String(format: "%.1f", max(0, grDb)))
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(active ? APILook.ledYellow : APILook.labelDim)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("GR")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(APILook.labelDim)
        }
        .frame(width: 30)
        .help("De-ess gain reduction, 0–12 dB")
    }
}

struct RTAView: View {
    var bins: [Float]
    var apiStyle: Bool = false
    /// Master DSP keeps the title row. The selected-channel panel hides it and overlays the hover readout.
    var showHeader: Bool = true

    @State private var hoveredBin: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: showHeader ? 4 : 0) {
            if showHeader {
                HStack {
                    Text("RTA")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(apiStyle ? APILook.accentBlue : MixerTheme.cyanDim)
                    Spacer()
                    Text(headerReadout)
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(apiStyle ? APILook.labelDim : MixerTheme.textSecondary)
                        .lineLimit(1)
                        .frame(minWidth: 108, alignment: .trailing)
                }
            }

            VStack(spacing: 3) {
                GeometryReader { geo in
                    let count = max(bins.count, 1)
                    let layout = RTAAnalyzer.barLayout(width: Double(geo.size.width), count: count)
                    ZStack(alignment: .bottomLeading) {
                        octaveGrid(in: geo.size)
                        if let hoveredBin, hoveredBin < count {
                            hoverHighlight(bin: hoveredBin, layout: layout, height: geo.size.height)
                        }
                        HStack(alignment: .bottom, spacing: CGFloat(layout.gap)) {
                            ForEach(0..<count, id: \.self) { i in
                                let v = bins.indices.contains(i) ? bins[i] : 0
                                let h = max(2, CGFloat(v) * geo.size.height)
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(barColor(v))
                                    .frame(width: CGFloat(layout.barWidth), height: h)
                                    .brightness(hoveredBin == i ? 0.14 : 0)
                                    .shadow(color: (apiStyle ? APILook.accentBlue : MixerTheme.cyan).opacity(0.25), radius: v > 0.64 ? 3 : 0)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            hoveredBin = RTAAnalyzer.displayBinIndex(
                                x: Double(location.x),
                                width: Double(geo.size.width),
                                count: count
                            )
                        case .ended:
                            hoveredBin = nil
                        }
                    }
                }

                frequencyScale
                    .frame(height: 11)
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(apiStyle ? Color.black.opacity(0.55) : MixerTheme.bgBottom.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(apiStyle ? APILook.border : MixerTheme.cyan.opacity(0.3), lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                if !showHeader, hoveredBin != nil {
                    Text(headerReadout)
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(apiStyle ? APILook.label : MixerTheme.textSecondary)
                        .lineLimit(1)
                        .padding(4)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.black.opacity(0.62))
                        )
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var headerReadout: String {
        guard let hoveredBin else { return RTAAnalyzer.defaultRangeLabel }
        let height = bins.indices.contains(hoveredBin) ? bins[hoveredBin] : 0
        return RTAAnalyzer.hoverReadout(bin: hoveredBin, normalizedHeight: height)
    }

    private func octaveGrid(in size: CGSize) -> some View {
        let grid = apiStyle ? Color.white.opacity(0.10) : MixerTheme.cyan.opacity(0.12)
        return ZStack(alignment: .topLeading) {
            ForEach(RTAAnalyzer.octaveTickPositions(), id: \.hz) { tick in
                let x = CGFloat(tick.x) * size.width
                Rectangle()
                    .fill(grid)
                    .frame(width: 1, height: size.height)
                    .offset(x: min(max(0, x - 0.5), max(0, size.width - 1)))
            }
        }
        .allowsHitTesting(false)
    }

    private func hoverHighlight(bin: Int, layout: RTABarLayout, height: CGFloat) -> some View {
        let fill = apiStyle ? Color.white.opacity(0.10) : MixerTheme.cyan.opacity(0.14)
        return Rectangle()
            .fill(fill)
            .frame(width: CGFloat(layout.barWidth), height: height)
            .offset(x: CGFloat(layout.x(forBin: bin)))
            .allowsHitTesting(false)
    }

    private var frequencyScale: some View {
        GeometryReader { geo in
            let placements = RTAAnalyzer.axisLabelPlacements(width: Double(geo.size.width))
            ZStack(alignment: .topLeading) {
                ForEach(placements, id: \.hz) { placement in
                    Text(placement.label)
                        .font(.system(size: 7, weight: .medium, design: .monospaced))
                        .foregroundStyle(apiStyle ? APILook.labelDim.opacity(0.85) : MixerTheme.textSecondary.opacity(0.85))
                        .lineLimit(1)
                        .frame(width: CGFloat(placement.width), alignment: .center)
                        .offset(x: CGFloat(placement.leadingX))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func barColor(_ v: Float) -> Color {
        // RTA maps −80…−10 dB onto 0…1. Shift yellow/red +6 dB.
        if v > 0.936 { return apiStyle ? APILook.ledRed : MixerTheme.meterRed }
        if v > 0.736 { return apiStyle ? APILook.ledYellow : MixerTheme.meterYellow }
        return apiStyle ? APILook.accentBlue : MixerTheme.cyan
    }
}

struct ParaEQView: View {
    @Binding var para: ChannelParaEQ
    var knob: CGFloat = 24
    /// The panel hides the oct/Q line so the card matches the spacing mockup.
    var showsCaption: Bool = true

    private var logFreq: Binding<Float> {
        Binding(
            get: { log2(max(ChannelParaEQ.minHz, para.freqHz)) },
            set: {
                para.freqHz = min(ChannelParaEQ.maxHz, max(ChannelParaEQ.minHz, exp2($0)))
                para.clamp()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("vs GRAPHIC")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(APILook.labelDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                ForEach(ParaEQPlacement.allCases) { mode in
                    placementButton(mode)
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .center, spacing: 4) {
                DSPPanelKnob(
                    value: logFreq,
                    range: log2(ChannelParaEQ.minHz)...log2(ChannelParaEQ.maxHz),
                    label: "FREQ",
                    valueText: { Self.freqLabel(hz: exp2($0)) },
                    diameter: knob,
                    defaultValue: log2(Float(1_000)),
                    dragSensitivity: 0.32
                )
                DSPPanelKnob(
                    value: Binding(
                        get: { para.gainDb },
                        set: {
                            para.gainDb = $0
                            para.clamp()
                        }
                    ),
                    range: ChannelParaEQ.minGainDb...ChannelParaEQ.maxGainDb,
                    label: "GAIN",
                    valueText: { abs($0) < 0.05 ? "0.0" : String(format: "%+.1f", $0) },
                    diameter: knob,
                    defaultValue: 0,
                    dragSensitivity: 0.45,
                    step: 0.5,
                    bipolar: true
                )
                .help("±18 dB. Double-click to reset to 0. Option-drag for fine. Drag snaps to 0.5 dB.")
                DSPSegmentedSelector(
                    options: Array(ParaEQWidth.allCases),
                    title: { $0.title },
                    isSelected: { para.width == $0 },
                    help: { _ in "How quickly the band narrows as you boost or cut" },
                    select: { para.width = $0 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            if showsCaption {
                Text(widthCaption)
                    .font(.system(size: 7, weight: .medium, design: .monospaced))
                    .foregroundStyle(APILook.accentBlue)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var widthCaption: String {
        let bw = para.width.bandwidthOctaves(gainDb: para.gainDb)
        let q = para.width.q(gainDb: para.gainDb)
        if abs(para.gainDb) < 0.05 {
            return "flat · \(para.width.title.lowercased()) ready"
        }
        return String(format: "%.2f oct · Q %.1f", bw, q)
    }

    private func placementButton(_ mode: ParaEQPlacement) -> some View {
        let on = para.placement == mode
        return Button {
            para.placement = mode
        } label: {
            DSPBevelPillLabel(
                title: mode.title,
                lit: on,
                kind: on ? .blue : .off,
                fontSize: 8,
                horizontal: 7,
                vertical: 2
            )
        }
        .buttonStyle(.plain)
        .help(mode.help)
    }

    private static func freqLabel(hz: Float) -> String {
        if hz >= 1000 {
            return String(format: hz >= 10_000 ? "%.1fk" : "%.2fk", hz / 1000)
        }
        return String(format: "%.0f Hz", hz)
    }
}

/// 24 dB/oct high-pass under the graphic. Does not move graphic faders. Left = Off.
struct HPFControl: View {
    @Binding var hpfHz: Float

    private var sliderValue: Binding<Double> {
        Binding(
            get: {
                if hpfHz < HighPass24DSP.minHz { return 0 }
                return Double(hpfHz)
            },
            set: { raw in
                if raw < Double(HighPass24DSP.minHz) * 0.5 {
                    hpfHz = 0
                } else {
                    hpfHz = Float(raw)
                    // clamp via ChannelEQ helper path
                    if hpfHz > 0 {
                        hpfHz = min(HighPass24DSP.maxHz, max(HighPass24DSP.minHz, hpfHz))
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("HPF 24 dB/oct")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(APILook.labelDim)
                Spacer()
                Text(hpfHz < HighPass24DSP.minHz ? "OFF" : String(format: "%.0f Hz", hpfHz))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(hpfHz < HighPass24DSP.minHz ? APILook.labelDim : APILook.accentBlue)
            }
            Slider(
                value: sliderValue,
                in: 0...Double(HighPass24DSP.maxHz)
            )
            .tint(APILook.accentBlue)
            .onTapGesture(count: 2) {
                hpfHz = 0
            }
        }
        .help("Double-click to turn HPF off")
    }
}

struct MixerLabeledSlider: View {
    var title: String
    @Binding var value: Float
    var range: ClosedRange<Float>
    var asPercent: Bool
    var defaultValue: Float = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(APILook.labelDim)
                Spacer()
                Text(asPercent
                       ? String(format: "%.0f%%", value * 100)
                       : String(format: "%.1f", value))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(APILook.accentBlue)
            }
            Slider(value: Binding(
                get: { Double(value) },
                set: { value = Float($0) }
            ), in: Double(range.lowerBound)...Double(range.upperBound))
            .tint(APILook.accentBlue)
            .onTapGesture(count: 2) {
                value = max(range.lowerBound, min(range.upperBound, defaultValue))
            }
        }
        .help("Double-click to reset")
    }
}
