import AppKit
import SwiftUI

/// Mid-Y of the voice-strip link gap, in the `stripCluster` coordinate space.
struct StripLinkGapKey: PreferenceKey {
    static let defaultValue: CGFloat = -1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next >= 0 { value = next }
    }
}

/// Height of the flexible fader block on a voice strip (track + readout + caption).
struct StripFaderSectionKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct LevelMeter: View {
    var level: Float
    var label: String
    /// Strip meters: bar matches the fader track, with the same readout spacer above
    /// and the same label slot below. Nil keeps the master column’s flexible meter.
    var barHeight: CGFloat? = nil
    /// Recessed segmented LEDs, the same drawing as strip IN/OUT. Master L/R pass true.
    var stripChrome: Bool = false

    private var dbNorm: CGFloat {
        let db = 20 * log10(max(level, 1e-5))
        let norm = (db + 60) / 60
        return CGFloat(max(0, min(1, norm)))
    }

    var body: some View {
        if let barHeight {
            VStack(spacing: VerticalFader.stackSpacing) {
                Color.clear.frame(height: VerticalFader.readoutHeight)
                meterBar(height: barHeight)
                meterLabel
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: MeterDbScaleMarks.meterColumnBudget, height: VerticalFader.captionHeight)
            }
            .frame(width: MeterDbScaleMarks.meterColumnBudget)
        } else {
            VStack(spacing: 2) {
                GeometryReader { geo in
                    meterBar(height: geo.size.height)
                }
                .frame(width: 8)
                meterLabel
            }
        }
    }

    @ViewBuilder
    private func meterBar(height: CGFloat) -> some View {
        if stripChrome {
            StripLEDMeter(fraction: dbNorm)
                .frame(width: 8, height: height)
        } else {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(MixerTheme.cyanFaint)
                RoundedRectangle(cornerRadius: 2)
                    .fill(meterColor)
                    .frame(height: max(0, height * dbNorm))
                    .shadow(color: meterColor.opacity(0.5), radius: 3)
            }
            .frame(width: 8, height: height)
        }
    }

    @ViewBuilder
    private var meterLabel: some View {
        if stripChrome {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(MixerTheme.cyanDim)
        } else {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.cyanDim)
        }
    }

    private var meterColor: Color {
        // 60 dB meter: yellow was −18, red −6. Shift both +6 dB.
        if dbNorm >= 1.0 { return MixerTheme.meterRed }
        if dbNorm > 0.8 { return MixerTheme.meterYellow }
        return MixerTheme.meterGreen
    }
}

/// dB labels for the strip IN/OUT meters. The meter is 0 dBFS at the top and −60 at the bottom.
/// +12 is a fader tick only: it sits above 0 dBFS, so it is not on this scale.
enum MeterDbScaleMarks {
    static let faderMarks: [Float] = [12, 0, -12, -24, -36, -48, -60]
    static let marks: [Float] = [0, -12, -24, -36, -48, -60]
    static let spanDb: Float = 60
    /// One column of numbers. Narrow enough that two of them fit in the strip.
    static let labelWidth: CGFloat = 16
    /// Space between a meter, its numbers, and the fader slot.
    static let columnGap: CGFloat = 2
    /// Room for the IN/OUT caption beside the 8pt LED. The LED itself stays 8pt.
    static let meterColumnBudget: CGFloat = 20
    /// Same width as `VerticalFader.trackWidth`. Kept here so the layout math is not main-actor isolated.
    static let faderSlotWidth: CGFloat = 36

    struct Slots: Equatable {
        var inMeter: ClosedRange<CGFloat>
        var leftNumbers: ClosedRange<CGFloat>
        var fader: ClosedRange<CGFloat>
        var rightNumbers: ClosedRange<CGFloat>
        var outMeter: ClosedRange<CGFloat>
    }

    /// IN LED, numbers, fader slot, numbers, OUT LED. Each range is the column’s x span.
    static var slots: Slots {
        let gap = columnGap
        let inMeter = CGFloat(0)...meterColumnBudget
        let left = (inMeter.upperBound + gap)...(inMeter.upperBound + gap + labelWidth)
        let fader = (left.upperBound + gap)...(left.upperBound + gap + faderSlotWidth)
        let right = (fader.upperBound + gap)...(fader.upperBound + gap + labelWidth)
        let out = (right.upperBound + gap)...(right.upperBound + gap + meterColumnBudget)
        return Slots(inMeter: inMeter, leftNumbers: left, fader: fader, rightNumbers: right, outMeter: out)
    }

    static var reservedRowWidth: CGFloat { slots.outMeter.upperBound }

    static func fractionFromTop(_ db: Float) -> CGFloat {
        let clamped = min(0, max(-spanDb, db))
        return CGFloat(-clamped / spanDb)
    }

    /// Cap travel is +12 at the top and −60 at the bottom. Meter numbers do not use this.
    static func faderFractionFromTop(_ db: Float) -> CGFloat {
        let lower: Float = -60
        let upper: Float = 12
        let span = upper - lower
        let fromBottom = (db - lower) / span
        return CGFloat(1 - fromBottom)
    }

    static func label(_ db: Float) -> String {
        if db == 0 { return "0" }
        return String(format: "%.0f", db)
    }
}

/// One meter scale. The strip places a copy in each gap: IN meter, numbers, fader, numbers, OUT meter.
private struct MeterDbScale: View {
    var barHeight: CGFloat

    var body: some View {
        VStack(spacing: VerticalFader.stackSpacing) {
            Color.clear.frame(height: VerticalFader.readoutHeight)
            ZStack(alignment: .topLeading) {
                ForEach(Array(MeterDbScaleMarks.marks.enumerated()), id: \.offset) { _, db in
                    Text(MeterDbScaleMarks.label(db))
                        .font(.system(size: 8, weight: db == 0 ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(db == 0 ? Color.white.opacity(0.92) : MixerTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(width: MeterDbScaleMarks.labelWidth, height: 10, alignment: .center)
                        .position(
                            x: MeterDbScaleMarks.labelWidth / 2,
                            y: MeterDbScaleMarks.fractionFromTop(db) * barHeight
                        )
                }
            }
            .frame(width: MeterDbScaleMarks.labelWidth, height: barHeight)
            Color.clear.frame(height: VerticalFader.captionHeight)
        }
        .frame(width: MeterDbScaleMarks.labelWidth)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Strip IN/OUT. Segments use the same thresholds as `LevelMeter.meterColor`:
/// red at 0 dBFS, yellow above −12 dB, green below that.
private struct StripLEDMeter: View {
    var fraction: CGFloat

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 1.5
            let innerH = max(4, geo.size.height - inset * 2)
            let innerW = max(2, geo.size.width - inset * 2)
            let count = max(8, Int((innerH / 3.2).rounded()))
            let gap: CGFloat = 1
            let segH = max(1, (innerH - gap * CGFloat(count - 1)) / CGFloat(count))
            ZStack {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.black.opacity(0.78))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.7)
                VStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { i in
                        let bottom = CGFloat(count - 1 - i) / CGFloat(count)
                        let top = CGFloat(count - i) / CGFloat(count)
                        let on = fraction > bottom + 0.0001
                        let color = segmentColor(top)
                        RoundedRectangle(cornerRadius: 0.4, style: .continuous)
                            .fill(on ? color : Color(white: 0.09))
                            .frame(width: innerW, height: segH)
                            .shadow(color: on ? color.opacity(0.65) : .clear, radius: on ? 1.1 : 0)
                    }
                }
                .padding(inset)
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.black.opacity(0.45), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: min(6, geo.size.height * 0.18))
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .allowsHitTesting(false)
            }
        }
    }

    private func segmentColor(_ topNorm: CGFloat) -> Color {
        if topNorm >= 1 { return MixerTheme.meterRed }
        if topNorm > 0.8 { return MixerTheme.meterYellow }
        return MixerTheme.meterGreen
    }
}

/// Last left mouse-down, taken before SwiftUI runs the strip’s tap.
/// Selecting a strip on the first click rebuilds the deck and drops
/// `onTapGesture(count: 2)`. The next mouse-down still carries AppKit’s click count.
fileprivate enum DeckClickSample {
    private static let box = Box()

    static func arm() { box.arm() }

    @MainActor
    static func sample() -> (clickCount: Int, option: Bool) { box.sample() }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var clickCount = 1
        private var option = false
        private var monitor: Any?

        func arm() {
            lock.lock()
            let already = monitor != nil
            lock.unlock()
            guard already == false else { return }
            let installed = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                DeckClickSample.box.store(
                    clickCount: max(event.clickCount, 1),
                    option: event.modifierFlags.contains(.option)
                )
                return event
            }
            lock.lock()
            if monitor == nil {
                monitor = installed
            } else if let installed {
                NSEvent.removeMonitor(installed)
            }
            lock.unlock()
        }

        func store(clickCount: Int, option: Bool) {
            lock.lock()
            self.clickCount = clickCount
            self.option = option
            lock.unlock()
        }

        @MainActor
        func sample() -> (clickCount: Int, option: Bool) {
            arm()
            let event = NSApp.currentEvent
            lock.lock()
            let storedClicks = clickCount
            let storedOption = option
            lock.unlock()
            if let event {
                switch event.type {
                case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
                    let clicks = event.clickCount > 0 ? event.clickCount : storedClicks
                    return (max(clicks, 1), event.modifierFlags.contains(.option))
                default:
                    break
                }
            }
            return (max(storedClicks, 1), storedOption)
        }
    }
}

/// Fader pointer. Double-click and Option-click restore the default (0 dB on every strip and on Master).
/// Command-click is a normal click: the cap follows the pointer.
enum FaderPointerReset {
    static let unityDb: Float = 0

    static func shouldReset(clickCount: Int, option: Bool, command: Bool = false) -> Bool {
        if command && option == false && clickCount < 2 {
            return false
        }
        return option || clickCount >= 2
    }

    static func restoredDb(
        _ valueDb: Float,
        clickCount: Int,
        option: Bool,
        command: Bool = false,
        defaultValue: Float = unityDb
    ) -> Float {
        shouldReset(clickCount: clickCount, option: option, command: command) ? defaultValue : valueDb
    }
}

/// Pan pointer. Double-click centers. Option does not — that reset belongs to the fader.
enum PanPointerReset {
    static let center: Float = 0

    static func shouldCenter(clickCount: Int, option: Bool = false) -> Bool {
        if option && clickCount < 2 { return false }
        return clickCount >= 2
    }

    static func restored(_ pan: Float, clickCount: Int, option: Bool = false) -> Float {
        shouldCenter(clickCount: clickCount, option: option) ? center : pan
    }
}

/// Strip name. A second click renames. A single click only selects.
enum StripNamePointer {
    static func shouldRename(clickCount: Int, canRename: Bool) -> Bool {
        canRename && clickCount >= 2
    }
}

struct VerticalFader: View {
    @Binding var valueDb: Float
    var autoDriven: Bool = false
    var defaultValue: Float = 0
    var range: ClosedRange<Float> = -60...12
    var caption: String? = nil
    /// Master column: the track grows to the height the parent proposes.
    var expands: Bool = false
    /// Strip faders: exact slot height. dB position is a fraction of this slot, so the
    /// taper stays put when the window gives the strip a different travel.
    var trackHeight: CGFloat? = nil
    /// Recessed slot, dB ticks, machined cap. Master leaves this off.
    var stripChrome: Bool = false
    /// Once when a drag, double-click, or Option-click starts. Strips use this to select.
    var onEdit: (() -> Void)? = nil
    @State private var editStarted = false
    /// This gesture restores `defaultValue` and must not follow the pointer.
    @State private var resetToDefault = false

    /// Slot, cap, and tick column. The dB numbers sit outside this width.
    static let trackWidth: CGFloat = MeterDbScaleMarks.faderSlotWidth
    /// Cap-center travel never goes below this. Slot height is travel plus the cap.
    static let minTravel: CGFloat = 90
    static let capHeight: CGFloat = 22
    static var minTrackHeight: CGFloat { minTravel + capHeight }
    /// Fixed chrome around the moving slot (dB readout, gaps, FADER caption).
    static let readoutHeight: CGFloat = 13
    static let captionHeight: CGFloat = 13
    static let stackSpacing: CGFloat = 4
    static var columnChrome: CGFloat { readoutHeight + captionHeight + stackSpacing * 2 }
    static var minSectionHeight: CGFloat { minTrackHeight + columnChrome }
    /// Lounge strips. Standalone keeps `minTravel` (90).
    static let compactMinTravel: CGFloat = 78
    static var compactMinTrackHeight: CGFloat { compactMinTravel + capHeight }
    static var compactMinSectionHeight: CGFloat { compactMinTrackHeight + columnChrome }

    private let fixedTrackHeight: CGFloat = 110
    private let capWidth: CGFloat = 28

    private var normalized: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0.5 }
        return CGFloat((valueDb - range.lowerBound) / span)
    }

    private var accent: Color {
        autoDriven ? MixerTheme.lime : MixerTheme.cyan
    }

    var body: some View {
        if expands {
            GeometryReader { geo in
                VStack(spacing: 4) {
                    valueReadout
                    GeometryReader { trackGeo in
                        track(height: max(48, trackGeo.size.height))
                    }
                    captionReadout
                }
                .frame(width: Self.trackWidth, height: geo.size.height, alignment: .top)
            }
            .frame(width: Self.trackWidth)
            .frame(maxHeight: .infinity)
        } else if let trackHeight {
            VStack(spacing: Self.stackSpacing) {
                valueReadout
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.trackWidth, height: Self.readoutHeight)
                track(height: trackHeight)
                captionReadout
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.trackWidth, height: Self.captionHeight)
            }
            .frame(width: Self.trackWidth)
        } else {
            VStack(spacing: 4) {
                valueReadout
                track(height: fixedTrackHeight)
                captionReadout
            }
        }
    }

    private var valueReadout: some View {
        Text(String(format: "%+.0f", valueDb))
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(accent)
    }

    @ViewBuilder
    private var captionReadout: some View {
        if stripChrome {
            Text(caption ?? "FADER")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(MixerTheme.cyanDim)
                .padding(.bottom, 1)
        } else {
            Text(caption ?? "FADER")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.cyanDim)
                .padding(.bottom, 1)
        }
    }

    /// Y of cap center: 1 = top of the range, 0 = bottom.
    private func capCenterY(trackHeight: CGFloat) -> CGFloat {
        let travel = trackHeight - Self.capHeight
        return (1 - normalized) * travel + Self.capHeight / 2
    }

    private func zeroTickOffset(trackHeight: CGFloat) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        let zeroNorm = CGFloat((0 - range.lowerBound) / span)
        let travel = trackHeight - 8
        return travel / 2 - zeroNorm * travel
    }

    private func track(height trackHeight: CGFloat) -> some View {
        Group {
            if stripChrome {
                consoleTrack(height: trackHeight)
            } else {
                classicTrack(height: trackHeight)
            }
        }
        .frame(width: Self.trackWidth, height: trackHeight)
        .contentShape(Rectangle())
        .onAppear { DeckClickSample.arm() }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    // The strip’s tap selects on click 1 and rebuilds the deck, so
                    // `onTapGesture(count: 2)` never completes. AppKit’s click count
                    // on this mouse-down is what still knows it was a double-click.
                    // Option is latched here, before the cap is moved to the pointer.
                    var resetting = resetToDefault
                    if editStarted == false {
                        editStarted = true
                        let sample = DeckClickSample.sample()
                        if FaderPointerReset.shouldReset(clickCount: sample.clickCount, option: sample.option) {
                            resetting = true
                        }
                        onEdit?()
                    }
                    resetToDefault = resetting
                    if resetting {
                        valueDb = defaultValue
                        return
                    }
                    let y = min(trackHeight, max(0, g.location.y))
                    let travel = trackHeight - Self.capHeight
                    let n = 1 - ((y - Self.capHeight / 2) / max(travel, 1))
                    let clamped = Float(min(1, max(0, n)))
                    let span = range.upperBound - range.lowerBound
                    valueDb = range.lowerBound + clamped * span
                }
                .onEnded { _ in
                    if resetToDefault {
                        valueDb = defaultValue
                    }
                    editStarted = false
                    resetToDefault = false
                }
        )
        .onTapGesture(count: 2) {
            onEdit?()
            valueDb = defaultValue
        }
        .help("Double-click or Option-click to zero")
    }

    /// Master column. Slot, zero tick, and cap position are unchanged.
    private func classicTrack(height trackHeight: CGFloat) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.14), Color(white: 0.08), Color(white: 0.12)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: Self.trackWidth, height: trackHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color.black.opacity(0.85))
                .frame(width: 5, height: trackHeight - 8)
                .overlay(
                    RoundedRectangle(cornerRadius: 1.5)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.12), Color.clear, Color.white.opacity(0.06)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: 0.8
                        )
                )
                .overlay(alignment: .center) {
                    Rectangle()
                        .fill(accent.opacity(0.7))
                        .frame(width: 14, height: 1)
                        .offset(y: zeroTickOffset(trackHeight: trackHeight))
                }
                .offset(y: 4)

            FaderCap(accent: accent, autoDriven: autoDriven)
                .frame(width: capWidth, height: Self.capHeight)
                .position(x: Self.trackWidth / 2, y: capCenterY(trackHeight: trackHeight))
                .shadow(color: .black.opacity(0.55), radius: 2, y: 1.5)
        }
    }

    /// Strip slot. Same cap travel as `classicTrack`. The well, ticks, and cap are paint only.
    private func consoleTrack(height trackHeight: CGFloat) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.05), Color(white: 0.015), Color(white: 0.06)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: Self.trackWidth, height: trackHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                )
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [Color.black.opacity(0.55), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: min(14, trackHeight * 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .allowsHitTesting(false)
                }

            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color.black.opacity(0.92))
                .frame(width: 5, height: trackHeight - 8)
                .overlay(
                    RoundedRectangle(cornerRadius: 1.5)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.10), Color.clear, Color.white.opacity(0.05)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: 0.8
                        )
                )
                .offset(y: 4)

            stripFaderTicks(trackHeight: trackHeight)
                .allowsHitTesting(false)

            FaderCap(accent: accent, autoDriven: autoDriven, machined: true)
                .frame(width: capWidth, height: Self.capHeight)
                .position(x: Self.trackWidth / 2, y: capCenterY(trackHeight: trackHeight))
                .shadow(color: .black.opacity(0.55), radius: 2, y: 1.5)
        }
    }

    /// Side ticks on the cap’s travel, every 12 dB, plus the ends of the strip range.
    private func stripFaderTicks(trackHeight: CGFloat) -> some View {
        let marks = MeterDbScaleMarks.faderMarks
        return ZStack {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, db in
                if range.contains(db) {
                    tickPair(db: db, trackHeight: trackHeight)
                }
            }
        }
        .frame(width: Self.trackWidth, height: trackHeight)
    }

    private func tickPair(db: Float, trackHeight: CGFloat) -> some View {
        let y = tickCenterY(db: db, trackHeight: trackHeight)
        let ink = Color.white.opacity(db == 0 ? 0.40 : 0.16)
        return ZStack {
            Capsule()
                .fill(ink)
                .frame(width: 4, height: 1)
                .position(x: 3, y: y)
            Capsule()
                .fill(ink)
                .frame(width: 4, height: 1)
                .position(x: Self.trackWidth - 3, y: y)
        }
        .frame(width: Self.trackWidth, height: trackHeight)
    }

    private func tickCenterY(db: Float, trackHeight: CGFloat) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        let n = CGFloat((db - range.lowerBound) / max(span, 0.0001))
        let travel = trackHeight - Self.capHeight
        return (1 - n) * travel + Self.capHeight / 2
    }
}

/// Console-style plastic / metal fader knob.
private struct FaderCap: View {
    var accent: Color
    var autoDriven: Bool
    /// Strip cap: machined metal and one centre line. Master keeps the ridged cap.
    var machined: Bool = false

    var body: some View {
        if machined {
            machinedBody
        } else {
            classicBody
        }
    }

    private var machinedBody: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.84),
                            Color(white: 0.64),
                            Color(white: 0.42),
                            Color(white: 0.56),
                            Color(white: 0.34)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.75), Color.black.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                )

            Rectangle()
                .fill(accent.opacity(0.95))
                .frame(height: 1.4)
                .padding(.horizontal, 4)
                .shadow(color: accent.opacity(0.45), radius: 1)

            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.42), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 5)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 2)
                .padding(.top, 1.5)
                .allowsHitTesting(false)
        }
    }

    private var classicBody: some View {
        ZStack {
            // Cap body
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: autoDriven
                            ? [Color(white: 0.55), accent.opacity(0.85), Color(white: 0.28)]
                            : [
                                Color(white: 0.92),
                                Color(white: 0.78),
                                Color(white: 0.55),
                                Color(white: 0.68)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.65), Color.black.opacity(0.35)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )

            // Grip ridges
            VStack(spacing: 2.2) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule()
                        .fill(Color.black.opacity(i == 2 ? 0.35 : 0.18))
                        .frame(height: 1.2)
                        .padding(.horizontal, 4)
                }
            }

            // Center indicator line
            Rectangle()
                .fill(accent.opacity(0.9))
                .frame(width: 18, height: 1.5)
                .shadow(color: accent.opacity(0.5), radius: 1)

            // Top specular
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.5), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 6)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(1.5)
                .allowsHitTesting(false)
        }
    }
}

/// Pan −1…+1 with ±50 readout; fill grows from center outward toward the thumb.
private struct CenterOutPanSlider: View {
    @Binding var pan: Float

    var trackHeight: CGFloat = 16
    var onEdit: () -> Void = {}
    @State private var editStarted = false
    /// This gesture centers pan and must not follow the pointer.
    @State private var resetToCenter = false

    private var panReadout: Int {
        Int((pan * 50).rounded())
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text("PAN")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(MixerTheme.cyanDim)
                Spacer(minLength: 0)
                Text(panReadout == 0 ? "0" : String(format: "%+d", panReadout))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(MixerTheme.lime)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let trackH: CGFloat = 4
                let thumbW: CGFloat = 10
                let travel = max(w - thumbW, 1)
                let norm = CGFloat((pan + 1) / 2) // 0…1
                let thumbX = thumbW / 2 + norm * travel
                let centerX = w / 2
                let fillLeft = min(centerX, thumbX)
                let fillWidth = abs(thumbX - centerX)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.02), Color(white: 0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.10), lineWidth: 0.6)
                        )
                        .frame(height: trackH)
                        .frame(maxWidth: .infinity)
                        .position(x: w / 2, y: h / 2)

                    Capsule()
                        .fill(MixerTheme.lime.opacity(0.85))
                        .frame(width: max(fillWidth, 0), height: trackH)
                        .position(x: fillLeft + fillWidth / 2, y: h / 2)

                    Rectangle()
                        .fill(MixerTheme.cyan.opacity(0.7))
                        .frame(width: 1.5, height: trackH + 6)
                        .position(x: centerX, y: h / 2)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.84), Color(white: 0.55), Color(white: 0.32)],
                                center: UnitPoint(x: 0.38, y: 0.32),
                                startRadius: 0.4,
                                endRadius: thumbW * 0.7
                            )
                        )
                        .overlay(
                            Circle().stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.7), Color.black.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.7
                            )
                        )
                        .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
                        .frame(width: thumbW, height: thumbW)
                        .position(x: thumbX, y: h / 2)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            // Same selection rebuild that drops the fader’s double-click.
                            var centering = resetToCenter
                            if editStarted == false {
                                editStarted = true
                                let sample = DeckClickSample.sample()
                                if PanPointerReset.shouldCenter(clickCount: sample.clickCount, option: sample.option) {
                                    centering = true
                                }
                                onEdit()
                            }
                            resetToCenter = centering
                            if centering {
                                pan = PanPointerReset.center
                                return
                            }
                            let x = min(w - thumbW / 2, max(thumbW / 2, g.location.x))
                            let n = (x - thumbW / 2) / travel
                            pan = Float(min(1, max(-1, n * 2 - 1)))
                        }
                        .onEnded { _ in
                            if resetToCenter {
                                pan = PanPointerReset.center
                            }
                            editStarted = false
                            resetToCenter = false
                        }
                )
                .onTapGesture(count: 2) {
                    onEdit()
                    pan = PanPointerReset.center
                }
            }
            .frame(height: trackHeight)
        }
        .help("Pan L/R (−50…+50). Double-click to center.")
    }
}

struct GraphicEQView: View {
    @Binding var eq: ChannelEQ

    var body: some View {
        // Keep a compact strip-friendly version; selected panel uses API560EQView
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(GraphicEQBand.allCases) { band in
                VStack(spacing: 3) {
                    Text(gainLabel(eq[band]))
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(abs(eq[band]) < 0.05 ? MixerTheme.cyanDim : MixerTheme.lime)
                        .frame(width: 36)
                    Slider(value: Binding(
                        get: { Double(Graphic2520.normalized(fromGainDb: eq[band])) },
                        set: { eq[band] = Graphic2520.gainDb(fromNormalized: Float($0)) }
                    ), in: 0...1)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 120, height: 16)
                    .frame(width: 16, height: 120)
                    .tint(MixerTheme.cyan)
                    .onTapGesture(count: 2) { eq[band] = 0 }
                    Text(band.shortLabel)
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(MixerTheme.textSecondary)
                }
            }
        }
    }

    private func gainLabel(_ db: Float) -> String {
        String(format: "%+.1f", db)
    }
}

struct BypassToggle: View {
    @Binding var bypass: Bool
    /// Shorter pill for the DSP cards. Strips keep the full 26 pt control.
    var compact: Bool = false
    var onToggle: (() -> Void)? = nil

    var body: some View {
        Button {
            onToggle?()
            bypass.toggle()
        } label: {
            Text(bypass ? "BYP" : "ON")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .frame(width: 28, height: compact ? 18 : 26)
                .foregroundStyle(MixerTheme.bgBottom)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(bypass ? MixerTheme.danger : MixerTheme.meterGreen)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(bypass ? "Bypassed — click to engage" : "Engaged — click to bypass")
    }
}

private struct StripHitMarker: NSViewRepresentable {
    var identifier: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.identifier = NSUserInterfaceItemIdentifier(identifier)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}

private struct StripReorderDrag: ViewModifier {
    var enabled: Bool
    var channelID: Int
    var onDrop: (Int) -> Bool
    var onTargeted: (Bool) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable("ch:\(channelID)") {
                    Text("MOVE")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(MixerTheme.lime)
                        .foregroundStyle(MixerTheme.bgBottom)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first, raw.hasPrefix("ch:"),
                          let moved = Int(raw.dropFirst(3)),
                          moved != channelID else { return false }
                    return onDrop(moved)
                } isTargeted: { targeted in
                    onTargeted(targeted)
                }
        } else {
            content
        }
    }
}

private struct FXChipButton: View {
    var title: String
    var active: Bool
    var bypassed: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.6)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .foregroundStyle(chipForeground)
                .background { StripRecessedPlate(active: active, bypassed: bypassed) }
                .overlay(alignment: .leading) {
                    if active && !bypassed {
                        Circle()
                            .fill(MixerTheme.lime)
                            .frame(width: 4.5, height: 4.5)
                            .shadow(color: MixerTheme.lime.opacity(0.85), radius: 2)
                            .padding(.leading, 5)
                    }
                }
                .opacity(bypassed ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .help("Select channel to edit \(title) in the detail panel")
    }

    private var chipForeground: Color {
        if bypassed { return MixerTheme.textSecondary }
        return MixerTheme.cyan
    }
}

/// Slim recessed chip. Active (the processor is changing the sound) is a lime edge and LED, not a fill.
private struct StripRecessedPlate: View {
    var active: Bool
    var bypassed: Bool

    private var glowing: Bool { active && !bypassed }

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
                LinearGradient(
                    colors: bypassed
                        ? [Color(white: 0.07), Color(white: 0.045)]
                        : [Color(white: 0.04), Color(white: 0.085)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.black.opacity(0.85), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(hairline, lineWidth: glowing ? 1.15 : 0.8)
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.black.opacity(0.45))
                    .frame(height: 2)
                    .blur(radius: 0.4)
                    .padding(.horizontal, 5)
                    .padding(.top, 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: glowing ? MixerTheme.lime.opacity(0.45) : Color.black.opacity(0.35), radius: glowing ? 3 : 1, y: 1)
    }

    private var hairline: Color {
        if bypassed { return Color.white.opacity(0.08) }
        if glowing { return MixerTheme.lime.opacity(0.9) }
        return DSPPanelStyle.cyan.opacity(0.7)
    }
}

/// Strip ON/BYP. Same 28×26 slot as `BypassToggle`. Master and DSP ALL keep that control.
/// Compact NR switch in the strip header. The strength slider sits in a popover
/// so the fader, meters, and pan stay where they are.
private struct NoiseReductionStripControl: View {
    @Binding var enabled: Bool
    @Binding var position: Float
    var progress: Double?
    var onInteract: () -> Void = {}
    @State private var showStrength = false

    private var isCleaning: Bool {
        guard let progress, enabled, progress < 0.999 else { return false }
        return true
    }

    private var clampedProgress: Double {
        min(1, max(0, progress ?? 0))
    }

    var body: some View {
        HStack(spacing: 2) {
            Button {
                onInteract()
                enabled.toggle()
                if enabled { showStrength = true }
            } label: {
                DSPBevelPillLabel(
                    title: "NR",
                    lit: enabled,
                    kind: .lime,
                    fontSize: 8,
                    fixedSize: CGSize(width: 26, height: 18)
                )
                .overlay(alignment: .bottom) {
                    if isCleaning {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(MixerTheme.bgBottom.opacity(0.85))
                                .frame(width: geo.size.width * clampedProgress, height: 2)
                        }
                        .frame(height: 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("decks.nr")
            .background {
                StripHitMarker(identifier: "decks.nr.slot")
                    .allowsHitTesting(false)
            }
            .help(enabled
                  ? "Noise reduction is on. Click to hear the original. The cleaned copy stays."
                  : "Noise reduction is off. Click to clean this voice.")

            if enabled {
                Button {
                    onInteract()
                    showStrength = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(MixerTheme.lime)
                        .frame(width: 14, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("decks.nr.strength")
                .help("Noise reduction strength, from Light to Strong")
                .popover(isPresented: $showStrength, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Noise reduction")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer(minLength: 8)
                            Text(NoiseReductionMix.formattedStrengthDB(position: position))
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .accessibilityIdentifier("decks.nr.db")
                        }
                        if isCleaning {
                            ProgressView(value: clampedProgress)
                                .progressViewStyle(.linear)
                                .accessibilityIdentifier("decks.nr.progress")
                            Text("Cleaning… \(Int((clampedProgress * 100).rounded()))%")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { Double(position) },
                                set: { position = Float($0) }
                            ),
                            in: 0...1
                        )
                        .disabled(isCleaning)
                        .opacity(isCleaning ? 0.4 : 1)
                        .accessibilityIdentifier("decks.nr.slider")
                        HStack {
                            Text("Light (\(Int(NoiseReductionMix.lightCapDB.rounded())) dB)")
                            Spacer()
                            Text("Strong (\(Int(NoiseReductionMix.strongCapDB.rounded())) dB)")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(width: 220)
                }
            }
        }
    }
}

private struct StripBypassPill: View {
    @Binding var bypass: Bool
    var onToggle: () -> Void = {}

    var body: some View {
        Button {
            onToggle()
            bypass.toggle()
        } label: {
            DSPBevelPillLabel(
                title: bypass ? "BYP" : "ON",
                lit: true,
                kind: bypass ? .red : .green,
                fontSize: 8,
                fixedSize: CGSize(width: 28, height: 26)
            )
        }
        .buttonStyle(.plain)
        .help(bypass ? "Bypassed — click to engage" : "Engaged — click to bypass")
    }
}

private struct FXRow: View {
    var title: String
    var active: Bool
    @Binding var bypass: Bool
    var onSelect: () -> Void
    var isDropTarget: Bool = false
    var reorderable: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            StripBypassPill(bypass: $bypass, onToggle: onSelect)
            FXChipButton(title: title, active: active && !bypass, bypassed: bypass, action: onSelect)
            if reorderable {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(MixerTheme.cyanDim)
                    .frame(width: 14)
                    .help("Drag to reorder DSP")
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isDropTarget ? MixerTheme.lime.opacity(0.18) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(isDropTarget ? MixerTheme.lime.opacity(0.7) : Color.clear, lineWidth: 1)
        )
    }
}

struct ChannelStripView: View {
    @Binding var channel: ChannelStripState
    var faderDb: Binding<Float>
    var autoDriven: Bool
    /// Live applied auto-mix / auto-duck gain in dB (nil when off).
    var autoGainDb: Float? = nil
    /// Show per-mono AUTO include checkbox.
    var showAutoInclude: Bool = false
    var isSelected: Bool
    var hardwareInputChannels: Int = 0
    var isRecording: Bool = false
    var canRemove: Bool = false
    var stripHasAudio: Bool = false
    var allowsLoadedRemoval: Bool = false
    var onSelect: () -> Void
    var onChange: () -> Void
    var onRemove: (() -> Void)? = nil
    var stripReorderable: Bool = false
    var isReorderDropTarget: Bool = false
    var onReorderDrop: ((Int) -> Void)? = nil
    var onReorderTargeted: ((Bool) -> Void)? = nil
    /// Lounge tightens the gaps so a full window shows the pan. Standalone leaves this off.
    var compactVertical: Bool = false
    /// Lounge mono strips only. Standalone leaves this off, so the control is not on the desk.
    var showsNoiseReduction: Bool = false
    /// 0…1 while this strip is being cleaned. Nil when idle.
    var noiseProgress: Double? = nil
    @Environment(\.kitLounge) private var kitLounge

    /// 15% narrower than the original 156pt desk.
    static let stripWidth: CGFloat = 133
    /// Nominal full-strip height from the fixed layout. The bay may grow past this;
    /// the extra goes into fader travel.
    static let stripHeight: CGFloat = 548
    /// Open slot between the last DSP chip and the fader. The link seam sits here.
    static let linkGap: CGFloat = 22
    /// Stereo beds pin their fader block to the voice strips so the faders line up.
    var alignedFaderSectionHeight: CGFloat? = nil

    @State private var dropTargetSlot: ChannelDSPSlot?
    @State private var isRenaming = false
    @State private var confirmRemove = false
    @FocusState private var nameFieldFocused: Bool

    private var loadedRemoval: Bool { allowsLoadedRemoval && stripHasAudio }
    private var fxDimmed: Bool { channel.dspBypass }
    private var canReorderDSP: Bool { !channel.isStereo && channel.dspOrder.count > 1 && !stripReorderable }
    /// Speaker and stereo strips. Double-click the name. The session stores it.
    private var canRename: Bool { true }

    private var sectionSpacing: CGFloat { compactVertical ? ChannelStripBayFloor.compactSectionGap : 8 }
    private var headerSpacing: CGFloat { compactVertical ? ChannelStripBayFloor.compactHeaderGap : 3 }
    private var fxSpacing: CGFloat { compactVertical ? ChannelStripBayFloor.compactFxGap : 5 }
    private var stripInset: CGFloat { compactVertical ? 6 : 8 }
    private var activeLinkGap: CGFloat { compactVertical ? ChannelStripBayFloor.compactLinkGap : Self.linkGap }
    private var faderFloor: CGFloat {
        compactVertical ? VerticalFader.compactMinSectionHeight : VerticalFader.minSectionHeight
    }
    private var faderTrackFloor: CGFloat {
        compactVertical ? VerticalFader.compactMinTrackHeight : VerticalFader.minTrackHeight
    }

    var body: some View {
        VStack(spacing: sectionSpacing) {
            VStack(spacing: headerSpacing) {
                HStack(alignment: .center, spacing: 4) {
                    channelNameLabel
                    Spacer(minLength: 2)
                    if showsNoiseReduction, channel.isStereo == false {
                        NoiseReductionStripControl(
                            enabled: Binding(
                                get: { channel.noiseReductionEnabled },
                                set: {
                                    channel.noiseReductionEnabled = $0
                                    onChange()
                                }
                            ),
                            position: Binding(
                                get: { channel.noiseReductionPosition },
                                set: {
                                    channel.noiseReductionPosition = min(1, max(0, $0))
                                    onChange()
                                }
                            ),
                            progress: noiseProgress,
                            onInteract: { selectFromPointer(.control) }
                        )
                    }
                }
                Text(channel.fileURL?.lastPathComponent ?? "— empty —")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(MixerTheme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { selectFromPointer(.background) }
                if !channel.isStereo {
                    inputRow
                }
                if stripReorderable {
                    Text("DRAG TO REORDER")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.4)
                        .foregroundStyle(MixerTheme.bgBottom)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(MixerTheme.lime)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { selectFromPointer(.background) }
                        .help("Drag this strip onto another strip to change order")
                }
            }

            if !channel.isStereo {
                // Global DSP bypass — speaker channels only
                HStack(spacing: 4) {
                    StripBypassPill(bypass: $channel.dspBypass, onToggle: { selectFromPointer(.control) })
                    Text("DSP")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(channel.dspBypass ? MixerTheme.textSecondary : MixerTheme.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background { StripRecessedPlate(active: false, bypassed: channel.dspBypass) }
                        .opacity(channel.dspBypass ? 0.55 : 1)
                        .contentShape(Rectangle())
                        .onTapGesture { selectFromPointer(.background) }
                }
                .help("Bypass all EQ / FX on this channel (fader & pan still active)")
            }

            // FX chips — drag to reorder this channel’s DSP chain
            VStack(spacing: fxSpacing) {
                ForEach(channel.dspOrder) { slot in
                    FXRow(
                        title: slot.title,
                        active: isSlotActive(slot),
                        bypass: bypassBinding(for: slot),
                        onSelect: { selectFromPointer(.control) },
                        isDropTarget: dropTargetSlot == slot,
                        reorderable: canReorderDSP
                    )
                    .draggable(slot.rawValue) {
                        Text(slot.title)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(MixerTheme.lime)
                            .foregroundStyle(MixerTheme.bgBottom)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard canReorderDSP,
                              let raw = items.first,
                              let moved = ChannelDSPSlot(rawValue: raw) else { return false }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            channel.moveDSP(from: moved, to: slot)
                        }
                        dropTargetSlot = nil
                        return true
                    } isTargeted: { targeted in
                        guard canReorderDSP else { return }
                        dropTargetSlot = targeted ? slot : (dropTargetSlot == slot ? nil : dropTargetSlot)
                    }
                }
                if canReorderDSP {
                    Text("DRAG TO REORDER")
                        .font(.system(size: 7, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(MixerTheme.cyanDim)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { selectFromPointer(.background) }
                }
            }
            .opacity(fxDimmed ? 0.4 : 1)
            .allowsHitTesting(!fxDimmed)

            if channel.isStereo {
                Spacer(minLength: 0)
            } else {
                Color.clear
                    .frame(height: activeLinkGap)
                    .contentShape(Rectangle())
                    .onTapGesture { selectFromPointer(.background) }
                    .background {
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: StripLinkGapKey.self,
                                value: geo.frame(in: .named("stripCluster")).midY
                            )
                        }
                    }
            }

            if showAutoInclude, !channel.isStereo {
                Toggle(isOn: Binding(
                    get: { channel.includeInAutoMix },
                    set: {
                        selectFromPointer(.control)
                        channel.includeInAutoMix = $0
                        onChange()
                    }
                )) {
                    Text("AUTO")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(channel.includeInAutoMix ? MixerTheme.lime : MixerTheme.cyanDim)
                }
                .toggleStyle(.checkbox)
                .help("Include this mono in Auto Mix / Auto Duck. Unchecked = bypass (unity).")
            }

            faderSection
                .help(autoDriven
                      ? "Fader sets baseline weighting while Auto Mix / Auto Duck is on. Live ride is the readout under the fader."
                      : "Channel level")

            HStack(spacing: 6) {
                stripBevelButton(
                    title: channel.mute ? "MUTED" : "MUTE",
                    lit: channel.mute,
                    kind: .mute,
                    help: "Mutes the whole strip. Linked monos share mute. To punch a cough, select this strip and Shift-drag on the waveform."
                ) {
                    selectFromPointer(.control)
                    channel.mute.toggle()
                    onChange()
                }
                stripBevelButton(
                    title: channel.solo ? "SOLO●" : "SOLO",
                    lit: channel.solo,
                    kind: .solo,
                    help: "Hear this strip alone. Turn SOLO on more than one to hear those together. MUTE still silences a strip."
                ) {
                    selectFromPointer(.control)
                    channel.solo.toggle()
                    onChange()
                }
            }

            CenterOutPanSlider(
                pan: Binding(
                    get: { channel.pan },
                    set: {
                        channel.pan = $0
                        onChange()
                    }
                ),
                trackHeight: compactVertical ? 14 : 16,
                onEdit: { selectFromPointer(.control) }
            )

            if canRemove {
                Button(LoungeFace.buttonTitle("REMOVE", lounge: kitLounge)) {
                    selectFromPointer(.control)
                    confirmRemove = true
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(MixerTheme.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(MixerTheme.panelRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(MixerTheme.danger.opacity(0.55), lineWidth: 1)
                    )
                    .help(loadedRemoval
                        ? "Removes this track. Asks first."
                        : "This strip has no audio. Remove it if you added it by mistake.")
                    .disabled(isRecording)
                    .confirmationDialog(
                        loadedRemoval ? "Delete \(channel.name)?" : "Remove \(channel.name)?",
                        isPresented: $confirmRemove,
                        titleVisibility: .visible
                    ) {
                        Button(loadedRemoval ? "Delete Track" : "Remove Track", role: .destructive) { onRemove?() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(loadedRemoval
                            ? "This removes the track and its audio from TheDecks. Your original file stays in TheValet. This can't be undone."
                            : "Only empty speaker strips can be removed. This cannot be undone.")
                    }
            }
        }
        .padding(stripInset)
        .frame(width: Self.stripWidth, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.12, green: 0.15, blue: 0.18),
                            Color(red: 0.065, green: 0.085, blue: 0.105)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.40), radius: 2.5, y: 1)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(height: 1)
                .padding(.horizontal, 14)
                .padding(.top, 1)
                .allowsHitTesting(false)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(stripOutlineColor, lineWidth: stripOutlineWidth)
                .shadow(color: stripOutlineGlow, radius: (isReorderDropTarget || isSelected) ? 6 : 0)
                .allowsHitTesting(false)
        )
        .background {
            StripHitMarker(identifier: "decks.strip.hit")
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded { selectFromPointer(.background) }
        )
        .modifier(
            StripReorderDrag(
                enabled: stripReorderable,
                channelID: channel.id,
                onDrop: { moved in
                    onReorderDrop?(moved)
                    return true
                },
                onTargeted: { targeted in
                    onReorderTargeted?(targeted)
                }
            )
        )
        .onChange(of: channel) { _, _ in onChange() }
        .onAppear { DeckClickSample.arm() }
    }

    private func selectFromPointer(_ hit: DeckStripSelection.Hit) {
        DeckStripSelection.apply(hit) { onSelect() }
    }

    /// Travel plus the fixed readout and caption. Grows and shrinks with the bay.
    /// The dB law uses this slot’s height, so +0 stays at the same fraction of the throw.
    private var faderSection: some View {
        let autoExtra: CGFloat = (autoDriven && autoGainDb != nil) ? 14 : 0
        return Group {
            if let pinned = alignedFaderSectionHeight {
                faderColumn(sectionHeight: max(faderFloor, pinned), autoExtra: autoExtra)
                    .frame(height: max(faderFloor, pinned), alignment: .top)
            } else {
                GeometryReader { geo in
                    faderColumn(sectionHeight: geo.size.height, autoExtra: autoExtra)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                        .preference(key: StripFaderSectionKey.self, value: geo.size.height)
                }
                .frame(minHeight: faderFloor + autoExtra, maxHeight: .infinity)
            }
        }
    }

    private func faderColumn(sectionHeight: CGFloat, autoExtra: CGFloat) -> some View {
        let track = max(
            faderTrackFloor,
            sectionHeight - VerticalFader.columnChrome - autoExtra
        )
        return VStack(spacing: 2) {
            HStack(alignment: .top, spacing: MeterDbScaleMarks.columnGap) {
                LevelMeter(level: channel.prePeak, label: "IN", barHeight: track, stripChrome: true)
                    .onTapGesture { selectFromPointer(.background) }
                MeterDbScale(barHeight: track)
                VerticalFader(
                    valueDb: faderDb,
                    autoDriven: false,
                    trackHeight: track,
                    stripChrome: true,
                    onEdit: { selectFromPointer(.faderDrag) }
                )
                MeterDbScale(barHeight: track)
                LevelMeter(level: channel.postPeak, label: "OUT", barHeight: track, stripChrome: true)
                    .onTapGesture { selectFromPointer(.background) }
            }
            if autoDriven, let g = autoGainDb {
                Text(String(format: "%+.1f", g))
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(MixerTheme.lime.opacity(0.9))
                    .frame(height: 12)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { selectFromPointer(.background) }
                    .help("Applied auto-mix / auto-duck gain (dB). Fader = baseline weighting.")
            }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 4) {
            recordEnableButton
            Text("IN")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(MixerTheme.cyanDim)
                .contentShape(Rectangle())
                .onTapGesture { selectFromPointer(.background) }
            inputPicker
                .frame(maxWidth: .infinity)
                .disabled(isRecording || hardwareInputChannels <= 0)
                .help("Which input on the interface this strip records. — means do not record this strip. R turns recording off without clearing this input. Monitor on the interface, not through TheDecks.")
            if isRecording, channel.recordsNextTake {
                Text("REC")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(MixerTheme.bgBottom)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(MixerTheme.danger))
            }
        }
    }

    /// R beside IN. Red records the next take. Dim leaves the input assigned and skips the take.
    private var recordEnableButton: some View {
        let on = channel.recordEnabled
        return Button {
            let next = ChannelStripState.recordEnabledAfterClick(
                current: channel.recordEnabled,
                isRecording: isRecording
            )
            guard next != channel.recordEnabled else { return }
            selectFromPointer(.control)
            channel.recordEnabled = next
        } label: {
            Text("R")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(on ? MixerTheme.bgBottom : MixerTheme.cyanDim)
                .frame(width: 15, height: 14)
                .background {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(on ? MixerTheme.danger : Color.white.opacity(0.07))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(on ? Color.white.opacity(0.28) : Color.white.opacity(0.14), lineWidth: 0.7)
                }
        }
        .buttonStyle(.plain)
        .disabled(isRecording)
        .help(recordEnableHelp(on: on))
        .accessibilityLabel("Record")
        .accessibilityValue(on ? "On" : "Off")
    }

    private func recordEnableHelp(on: Bool) -> String {
        if isRecording {
            return "Recording. Stop the take before changing which channels record."
        }
        if on {
            return "Records this channel on the next take. Click to turn it off. The input stays assigned."
        }
        return "This channel will not record. The input stays assigned. Click to record it again."
    }

    /// Same choices as the old menu picker. The closed control is a recessed field.
    private var inputPicker: some View {
        let current = channel.inputChannel
        return Menu {
            Button {
                selectFromPointer(.control)
                channel.inputChannel = nil
            } label: {
                if current == nil {
                    Label("—", systemImage: "checkmark")
                } else {
                    Text("—")
                }
            }
            if hardwareInputChannels > 0 {
                ForEach(1...hardwareInputChannels, id: \.self) { n in
                    Button {
                        selectFromPointer(.control)
                        channel.inputChannel = MixerHardwareInput.channelIndex(forInputNumber: n)
                    } label: {
                        if current == n - 1 {
                            Label("\(n)", systemImage: "checkmark")
                        } else {
                            Text("\(n)")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(current.map { "\($0 + 1)" } ?? "—")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(MixerTheme.cyan)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(MixerTheme.cyanDim)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.035), Color(white: 0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.7)
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.black.opacity(0.45))
                    .frame(height: 1)
                    .padding(.horizontal, 4)
                    .allowsHitTesting(false)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
    }

    @ViewBuilder
    private var channelNameLabel: some View {
        if canRename && isRenaming {
            TextField("Name", text: $channel.name)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.lime)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(MixerTheme.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(MixerTheme.lime.opacity(0.7), lineWidth: 1)
                )
                .focused($nameFieldFocused)
                .onSubmit { commitRename() }
                .onChange(of: nameFieldFocused) { _, focused in
                    if !focused { commitRename() }
                }
        } else {
            Text(channel.name)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(isSelected ? MixerTheme.lime : MixerTheme.cyan)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .help(canRename ? "Double-click to rename (used for bounce filenames)" : channel.name)
                .onTapGesture(count: 2) { beginStripRename() }
                .simultaneousGesture(TapGesture().onEnded {
                    // The count-2 tap above is dropped when this click selects the strip.
                    // The second mouse-down still arrives here, with AppKit’s click count.
                    if StripNamePointer.shouldRename(
                        clickCount: DeckClickSample.sample().clickCount,
                        canRename: canRename
                    ) {
                        beginStripRename()
                    }
                    selectFromPointer(.background)
                })
        }
    }

    private func beginStripRename() {
        guard canRename else { return }
        isRenaming = true
        DispatchQueue.main.async { nameFieldFocused = true }
    }

    private func commitRename() {
        channel.commitDisplayName()
        isRenaming = false
        nameFieldFocused = false
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private var stripOutlineColor: Color {
        if isReorderDropTarget { return MixerTheme.lime }
        if isSelected { return MixerTheme.lime.opacity(0.72) }
        return Color.white.opacity(0.07)
    }

    private var stripOutlineWidth: CGFloat {
        if isReorderDropTarget { return 2.5 }
        if isSelected { return 1.35 }
        return 1
    }

    private var stripOutlineGlow: Color {
        if isReorderDropTarget { return MixerTheme.lime.opacity(0.50) }
        if isSelected { return MixerTheme.lime.opacity(0.28) }
        return .clear
    }

    /// MUTE / SOLO. Same font and vertical padding as the old rectangles, drawn as a bevelled pill.
    private func stripBevelButton(
        title: String,
        lit: Bool,
        kind: DSPBevelKind,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let plate = lit ? kind : DSPBevelKind.off
        return Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, compactVertical ? 5 : 6)
                .foregroundStyle(plate.text)
                .background { DSPBevelPlate(lit: lit, kind: kind) }
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func isSlotActive(_ slot: ChannelDSPSlot) -> Bool {
        switch slot {
        case .eq:
            return channel.eq.gains.contains { abs($0) > 0.05 } || channel.para.isActive || channel.eq.hpfIsActive
        case .deess:
            // Engaged and actually able to reduce. 0 dB THRESH is the top of the knob, so it
            // must not light the chip. `ChannelDeEsser.isActive` stays “not bypassed”.
            return !channel.deess.bypass && channel.deess.thresholdDb < -0.05
        case .deVerb:
            return channel.voice.deVerb > 0.02
        case .wetter:
            return channel.voice.wetter > 0.02
        case .leveler:
            return channel.voice.levelerDriveDb > 0.2 || channel.voice.levelerLimiterDb < -0.2
        }
    }

    private func bypassBinding(for slot: ChannelDSPSlot) -> Binding<Bool> {
        switch slot {
        case .eq:
            return $channel.eq.bypass
        case .deess:
            return $channel.deess.bypass
        case .deVerb:
            return $channel.voice.deVerbBypass
        case .wetter:
            return $channel.voice.wetterBypass
        case .leveler:
            return $channel.voice.levelerBypass
        }
    }
}

/// Compact transport chrome so time, −, +, RESET, and ALL TRACKS fit the narrower waveform.
private struct WaveformTransportButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .foregroundStyle(configuration.isPressed ? MixerTheme.lime : MixerTheme.cyan)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(MixerTheme.panelRaised))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(MixerTheme.cyan.opacity(0.45), lineWidth: 1)
            )
    }
}

struct TimelineWaveformView: View {
    var peaks: [Float]
    var playhead: Double
    var channelName: String
    var currentTime: String
    var duration: String
    var muteSpans: [(Double, Double)] = []
    /// Frames per peak bin. 0 means equal slices of the timeline (coarse live-recording peaks).
    var peakBinFrames: Int = 0
    var frameCount: Int = 0
    var onSeek: (Double) -> Void
    var onPaintMute: (Double, Double) -> Void = { _, _ in }
    var onClearMute: (Double, Double) -> Void = { _, _ in }
    var onShowAllTracks: (() -> Void)? = nil

    @State private var zoom: Double = 1
    @State private var start: Double = 0
    @Environment(\.kitLounge) private var kitLounge
    @State private var dragKind: WaveDragKind?
    @State private var dragStart: Double?
    @State private var dragCurrent: Double?

    private enum WaveDragKind {
        case seek, mute, clear
    }

    private var window: Double { WaveformLayout.window(zoom: zoom) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WAVEFORM · \(channelName)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(MixerTheme.cyanDim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                Text("Shift-drag: mute  ·  Option-drag: unmute")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(MixerTheme.cyanDim.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                Text("\(currentTime)  /  \(duration)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(MixerTheme.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(zoom <= 1.01 ? "1×" : String(format: "%.0f×", zoom))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(MixerTheme.cyanDim)
                    .lineLimit(1)
                Button("−") { nudgeZoom(0.5) }
                    .buttonStyle(WaveformTransportButtonStyle())
                    .disabled(zoom <= 1.01)
                    .help("Zoom out")
                Button("+") { nudgeZoom(2) }
                    .buttonStyle(WaveformTransportButtonStyle())
                    .disabled(zoom >= 31.9)
                    .help("Zoom in")
                Button(LoungeFace.buttonTitle("RESET", lounge: kitLounge)) { zoom = 1; start = 0 }
                    .buttonStyle(WaveformTransportButtonStyle())
                    .disabled(zoom <= 1.01)
                    .help("Show the whole file")
                if let onShowAllTracks {
                    Button(LoungeFace.buttonTitle("ALL TRACKS", lounge: kitLounge)) { onShowAllTracks() }
                        .buttonStyle(WaveformTransportButtonStyle())
                        .help("Stack every strip’s waveform in one box. Extra lanes scroll; Mixer stays on screen. Click a lane to zoom in.")
                }
            }

            GeometryReader { geo in
                let w = geo.size.width
                let playheadX = WaveformLayout.pixelX(
                    normalized: playhead,
                    start: start,
                    window: window,
                    width: Double(w)
                )
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(MixerTheme.panelRaised)

                    Canvas { context, size in
                        let bars = WaveformDrawing.columnBars(
                            peaks: peaks,
                            binFrames: peakBinFrames,
                            frameCount: frameCount,
                            start: start,
                            window: window,
                            width: Double(size.width)
                        )
                        let mid = size.height / 2
                        for bar in bars {
                            let amp = CGFloat(bar.peak) * (size.height * 0.42)
                            let x0 = CGFloat(bar.x0)
                            let width = max(1, CGFloat(bar.x1 - bar.x0))
                            let rect = CGRect(x: x0, y: mid - amp, width: width, height: max(1, amp * 2))
                            context.fill(Path(rect), with: .color(MixerTheme.cyan.opacity(0.75)))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    ForEach(Array(muteSpans.enumerated()), id: \.offset) { _, span in
                        muteOverlay(span: span, width: w, color: MixerTheme.danger.opacity(0.32))
                    }

                    if let kind = dragKind, kind != .seek, let a = dragStart, let b = dragCurrent {
                        muteOverlay(
                            span: (min(a, b), max(a, b)),
                            width: w,
                            color: kind == .mute ? MixerTheme.danger.opacity(0.45) : MixerTheme.lime.opacity(0.35)
                        )
                    }

                    if playheadX >= 0, playheadX <= Double(w) {
                        Rectangle()
                            .fill(MixerTheme.lime)
                            .frame(width: 2)
                            .shadow(color: MixerTheme.lime.opacity(0.7), radius: 4)
                            .offset(x: CGFloat(playheadX))
                    }

                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let t = xToNormalized(value.location.x, width: w)
                                    if dragKind == nil {
                                        let flags = NSEvent.modifierFlags
                                        if flags.contains(.shift) {
                                            dragKind = .mute
                                        } else if flags.contains(.option) {
                                            dragKind = .clear
                                        } else {
                                            dragKind = .seek
                                        }
                                        dragStart = t
                                    }
                                    dragCurrent = t
                                    if dragKind == .seek {
                                        onSeek(t)
                                    }
                                }
                                .onEnded { value in
                                    let t = xToNormalized(value.location.x, width: w)
                                    let a = dragStart ?? t
                                    let b = t
                                    let kind = dragKind
                                    dragKind = nil
                                    dragStart = nil
                                    dragCurrent = nil
                                    let minNorm = (3.0 / max(Double(w), 1)) * window
                                    if kind == .mute, abs(b - a) >= minNorm {
                                        onPaintMute(a, b)
                                    } else if kind == .clear, abs(b - a) >= minNorm {
                                        onClearMute(a, b)
                                    } else {
                                        onSeek(b)
                                    }
                                }
                        )
                        .overlay {
                            WaveformPointerZoom { event in
                                handlePointerScroll(event, width: w)
                            }
                        }
                }
            }
            .frame(height: 88)
            .help(DeckStatusCopy.waveformHelp)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(MixerTheme.cyan.opacity(0.35), lineWidth: 1)
            )
            .onChange(of: playhead) { _, p in
                keepPlayheadVisible(p)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .mixerPanel()
    }

    @ViewBuilder
    private func muteOverlay(span: (Double, Double), width w: CGFloat, color: Color) -> some View {
        let left = WaveformLayout.pixelX(normalized: span.0, start: start, window: window, width: Double(w))
        let right = WaveformLayout.pixelX(normalized: span.1, start: start, window: window, width: Double(w))
        let lo = max(0.0, min(Double(w), left))
        let hi = max(0.0, min(Double(w), right))
        if hi > lo {
            Rectangle()
                .fill(color)
                .frame(width: max(1, CGFloat(hi - lo)))
                .frame(maxHeight: .infinity)
                .offset(x: CGFloat(lo))
                .allowsHitTesting(false)
        }
    }

    private func xToNormalized(_ x: CGFloat, width w: CGFloat) -> Double {
        WaveformLayout.normalizedTime(pixelX: Double(x), start: start, window: window, width: Double(w))
    }

    private func nudgeZoom(_ factor: Double) {
        zoomAroundPlayhead(zoom * factor)
    }

    private func zoomAroundPlayhead(_ newZoom: Double) {
        zoomAroundAnchor(newZoom, anchor: playhead, fractionInWindow: 0.5)
    }

    private func zoomAroundAnchor(_ newZoom: Double, anchor: Double, fractionInWindow: Double) {
        let z = min(32, max(1, newZoom))
        let nextWindow = WaveformLayout.window(zoom: z)
        start = WaveformLayout.start(playhead: anchor, window: nextWindow, playheadFraction: fractionInWindow)
        zoom = z
    }

    /// Returns true when the gesture was used (zoom or pan) so the parent mixer scroll does not also move.
    private func handlePointerScroll(_ event: NSEvent, width: CGFloat) -> Bool {
        if event.type == .scrollWheel,
           abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            return panVisible(deltaX: event.scrollingDeltaX, width: width, precise: event.hasPreciseScrollingDeltas)
        }
        handlePointerZoom(event, width: width)
        return true
    }

    private func panVisible(deltaX: CGFloat, width: CGFloat, precise: Bool) -> Bool {
        guard zoom > 1.001, width > 1 else { return false }
        var dx = deltaX
        if !precise {
            dx *= 8
        }
        // scrollingDeltaX already follows the Mac “natural scroll” preference:
        // swipe right moves the wave with your fingers (earlier audio).
        let next = start - (Double(dx) / Double(width)) * window
        start = WaveformLayout.clampedStart(next, window: window)
        return true
    }

    private func handlePointerZoom(_ event: NSEvent, width: CGFloat) {
        let tVis = pointerFraction(width: width)
        let anchor = start + tVis * window
        let factor: Double
        if event.type == .magnify {
            factor = max(0.5, 1 + Double(event.magnification) * 1.35)
        } else {
            let dy = Double(event.scrollingDeltaY)
            let unit = event.hasPreciseScrollingDeltas ? dy / 90.0 : dy * 0.18
            factor = pow(2.0, unit)
        }
        zoomAroundAnchor(zoom * factor, anchor: anchor, fractionInWindow: tVis)
    }

    private func pointerFraction(width: CGFloat) -> Double {
        let x = WaveformPointerZoom.lastLocalX ?? (width / 2)
        return max(0, min(1, Double(x / max(width, 1))))
    }

    private func keepPlayheadVisible(_ p: Double) {
        start = WaveformLayout.startKeepingPlayheadVisible(playhead: p, start: start, window: window)
    }
}

/// Stacked waveforms for every loaded strip. Visual overview — click a lane to zoom in on that channel.
struct OverviewWaveformView: View {
    var lanes: [MixerWaveformLane]
    var playhead: Double
    var currentTime: String
    var duration: String
    var onSeek: (Double) -> Void
    var onFocusLane: (Int) -> Void
    var onShowOne: () -> Void
    /// Lounge fills the height it is given and scrolls extra lanes. Standalone leaves this off.
    var locksToParent: Bool = false
    @Environment(\.kitLounge) private var kitLounge

    @State private var draggingLane: Int?
    @State private var didSeek = false

    private let nameWidth: CGFloat = 78
    private let laneHeight: CGFloat = DeckWaveformColumn.overviewLane
    private let laneGap: CGFloat = DeckWaveformColumn.overviewLaneGap
    /// Extra lanes scroll inside this box so Mixer stays on screen.
    private let maxStackHeight: CGFloat = 220

    private var stackHeight: CGFloat {
        let n = max(1, lanes.count)
        return CGFloat(n) * laneHeight + CGFloat(max(0, n - 1)) * laneGap
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WAVEFORM · ALL TRACKS")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(MixerTheme.cyanDim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                Text("\(currentTime)  /  \(duration)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(MixerTheme.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Button(LoungeFace.buttonTitle("ONE TRACK", lounge: kitLounge)) { onShowOne() }
                    .buttonStyle(WaveformTransportButtonStyle())
                    .help("Back to one channel’s waveform")
            }
            if kitLounge == false {
                Text("Click a lane to zoom in · drag to seek · extra tracks scroll in this box")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(MixerTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            if locksToParent {
                GeometryReader { geo in
                    let overflows = stackHeight > geo.size.height + 1
                    ScrollView(.vertical) {
                        laneStack
                    }
                    .scrollIndicators(overflows ? .visible : .automatic, axes: .vertical)
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                GeometryReader { geo in
                    ScrollView(.vertical, showsIndicators: stackHeight > geo.size.height + 1) {
                        laneStack
                    }
                }
                .frame(maxHeight: min(stackHeight, maxStackHeight))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .mixerPanel()
    }

    private var laneStack: some View {
        VStack(spacing: laneGap) {
            ForEach(lanes) { lane in
                laneRow(lane)
            }
        }
    }

    private func laneRow(_ lane: MixerWaveformLane) -> some View {
        HStack(spacing: 8) {
            Text(lane.name)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(MixerTheme.cyan)
                .lineLimit(1)
                .frame(width: nameWidth, alignment: .leading)
                .help("Click to zoom in on \(lane.name)")
                .onTapGesture { onFocusLane(lane.id) }

            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(MixerTheme.panelRaised)
                    WaveformPeaksCanvas(peaks: lane.peaks)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    ForEach(Array(lane.muteSpans.enumerated()), id: \.offset) { _, span in
                        overviewMute(span: span, width: w)
                    }
                    if playhead >= 0, playhead <= 1 {
                        Rectangle()
                            .fill(MixerTheme.lime)
                            .frame(width: 2)
                            .shadow(color: MixerTheme.lime.opacity(0.7), radius: 3)
                            .offset(x: CGFloat(playhead) * max(w - 2, 1))
                    }
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if draggingLane == nil {
                                        draggingLane = lane.id
                                        didSeek = false
                                    }
                                    guard draggingLane == lane.id else { return }
                                    if abs(value.translation.width) >= 4 {
                                        didSeek = true
                                        onSeek(xToNormalized(value.location.x, width: w))
                                    }
                                }
                                .onEnded { value in
                                    guard draggingLane == lane.id else { return }
                                    let seeked = didSeek
                                    draggingLane = nil
                                    didSeek = false
                                    if seeked {
                                        onSeek(xToNormalized(value.location.x, width: w))
                                    } else {
                                        onFocusLane(lane.id)
                                    }
                                }
                        )
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(MixerTheme.cyan.opacity(0.35), lineWidth: 1)
                )
            }
            .frame(height: laneHeight)
        }
        .frame(height: laneHeight)
    }

    @ViewBuilder
    private func overviewMute(span: (Double, Double), width w: CGFloat) -> some View {
        let lo = max(0.0, min(1.0, span.0))
        let hi = max(0.0, min(1.0, span.1))
        if hi > lo {
            Rectangle()
                .fill(MixerTheme.danger.opacity(0.32))
                .frame(width: max(1, CGFloat(hi - lo) * w))
                .frame(maxHeight: .infinity)
                .offset(x: CGFloat(lo) * w)
                .allowsHitTesting(false)
        }
    }

    private func xToNormalized(_ x: CGFloat, width w: CGFloat) -> Double {
        max(0, min(1, x / max(w, 1)))
    }
}

private struct WaveformPeaksCanvas: View {
    var peaks: [Float]

    var body: some View {
        Canvas { context, size in
            let display = peaks
            let count = max(display.count, 1)
            let mid = size.height / 2
            for (i, peak) in display.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(count)
                let amp = CGFloat(peak) * (size.height * 0.42)
                var path = Path()
                path.move(to: CGPoint(x: x, y: mid - amp))
                path.addLine(to: CGPoint(x: x, y: mid + amp))
                context.stroke(
                    path,
                    with: .color(MixerTheme.cyan.opacity(0.75)),
                    lineWidth: max(1, size.width / CGFloat(count))
                )
            }
        }
    }
}

/// Trackpad pinch / scroll zoom and sideways pan, without stealing click-drag seek.
private struct WaveformPointerZoom: NSViewRepresentable {
    static var lastLocalX: CGFloat?

    /// Return true to consume the event (zoom or pan). False leaves it for the rest of Mixer.
    var onEvent: (NSEvent) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let v = MonitorView()
        v.onEvent = onEvent
        return v
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.onEvent = onEvent
    }

    final class MonitorView: NSView {
        var onEvent: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                install()
            } else {
                remove()
            }
        }

        private func install() {
            remove()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
                guard let self, self.window != nil else { return event }
                let loc = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(loc) else { return event }
                WaveformPointerZoom.lastLocalX = loc.x
                if self.onEvent?(event) == true {
                    return nil
                }
                return event
            }
        }

        private func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        deinit { remove() }
    }
}
