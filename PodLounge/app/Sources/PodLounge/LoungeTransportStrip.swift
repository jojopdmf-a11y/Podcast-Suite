import Foundation
import SwiftUI

// TheCut, TheDecks, and TheRoof each keep a copy of this file: same names, sizes, icons, and layout.
// One shared type is not possible. PodProducerKit and LilLevelerKit do not depend on PodLoungeCore
// (standalone apps use those kits), and PodLounge cannot add a new package. Keep the three copies in sync.

struct LoungeTransportModel: Equatable, Sendable {
    var playhead: Double
    var isPlaying: Bool
    var playStartTime: Double

    init(playhead: Double = 0, isPlaying: Bool = false, playStartTime: Double = 0) {
        self.playhead = Self.finite(playhead)
        self.isPlaying = isPlaying
        self.playStartTime = Self.finite(playStartTime)
    }

    /// Playback begins from the current playhead. The return point for Stop is recorded here.
    mutating func play() {
        guard !isPlaying else { return }
        playhead = Self.finite(playhead)
        playStartTime = playhead
        isPlaying = true
    }

    /// Audio stops. The playhead stays where it is.
    mutating func pause() {
        guard isPlaying else { return }
        playhead = Self.finite(playhead)
        isPlaying = false
    }

    mutating func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// While playing, stop and return to where this playback began.
    /// While already stopped, go there if the playhead has moved, otherwise to 0:00.
    mutating func stop() {
        playhead = Self.finite(playhead)
        playStartTime = Self.finite(playStartTime)
        if isPlaying {
            isPlaying = false
            playhead = playStartTime
            return
        }
        if playhead != playStartTime {
            playhead = playStartTime
        } else {
            playhead = 0
        }
    }

    /// Playhead jumps to 0:00. Playback continues from there, and a stopped transport stays stopped.
    mutating func backToStart() {
        if isPlaying {
            playStartTime = 0
        }
        playhead = 0
    }

    /// Moves the playhead. Does not change where Stop will return.
    mutating func seek(to time: Double) {
        playhead = Self.finite(time)
    }

    private static func finite(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return max(0, seconds)
    }
}

enum LoungeTransportClock {
    /// `m:ss` under an hour, `h:mm:ss` at and above one hour. Negative and non-finite become `0:00`.
    static func format(_ seconds: Double) -> String {
        let total = Int(finite(seconds).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// `m:ss.t` under an hour, `h:mm:ss.t` at and above one hour. Tenths stay on the playhead only.
    static func formatTenths(_ seconds: Double) -> String {
        let clamped = finite(seconds)
        let whole = Int(clamped)
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = clamped - Double(hours * 3600 + minutes * 60)
        if hours > 0 {
            return String(format: "%d:%02d:%04.1f", hours, minutes, secs)
        }
        return String(format: "%d:%04.1f", minutes, secs)
    }

    static func pair(current: Double, total: Double, tenthsOnCurrent: Bool) -> String {
        let left = tenthsOnCurrent ? formatTenths(current) : format(current)
        return "\(left) / \(format(total))"
    }

    private static func finite(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return max(0, seconds)
    }
}

/// Icon transport: back, play/pause, stop, then the boxed clock. Callers pass their own theme colors.
struct LoungeTransportStrip: View {
    var isPlaying: Bool
    var current: Double
    var total: Double
    var cyan: Color
    var text: Color
    var field: Color
    var ink: Color
    var tenthsOnCurrent: Bool = false
    var buttonsEnabled: Bool = true
    var playEnabled: Bool = true
    var playShortcut: Bool = false
    var onBack: () -> Void
    var onPlayPause: () -> Void
    var onStop: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            transportButton(
                systemName: "backward.end.fill",
                help: "Back to start",
                identifier: "transport.back",
                label: "Back to start",
                prominent: false,
                enabled: buttonsEnabled,
                shortcut: false,
                action: onBack
            )
            transportButton(
                systemName: isPlaying ? "pause.fill" : "play.fill",
                help: "Play / pause (Space)",
                identifier: "transport.play",
                label: isPlaying ? "Pause" : "Play",
                prominent: !isPlaying,
                enabled: buttonsEnabled && playEnabled,
                shortcut: playShortcut,
                action: onPlayPause
            )
            transportButton(
                systemName: "stop.fill",
                help: "Stop and return to where playback started",
                identifier: "transport.stop",
                label: "Stop",
                prominent: false,
                enabled: buttonsEnabled,
                shortcut: false,
                action: onStop
            )
            Text(clockText)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(text)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(field))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(cyan.opacity(0.35), lineWidth: 1))
                .accessibilityIdentifier("transport.clock")
                .accessibilityLabel(clockText)
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private var clockText: String {
        LoungeTransportClock.pair(current: current, total: total, tenthsOnCurrent: tenthsOnCurrent)
    }

    @ViewBuilder
    private func transportButton(
        systemName: String,
        help: String,
        identifier: String,
        label: String,
        prominent: Bool,
        enabled: Bool,
        shortcut: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 18, height: 14)
        }
        .buttonStyle(LoungeTransportButtonStyle(prominent: prominent, cyan: cyan, ink: ink))
        .disabled(!enabled)
        .help(help)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(label)
        if shortcut {
            button.keyboardShortcut(.space, modifiers: [])
        } else {
            button
        }
    }
}

private struct LoungeTransportButtonStyle: ButtonStyle {
    var prominent: Bool
    var cyan: Color
    var ink: Color

    func makeBody(configuration: Configuration) -> some View {
        LoungeTransportButtonBody(configuration: configuration, prominent: prominent, cyan: cyan, ink: ink)
    }
}

/// Same metrics as TheCut's Lounge buttons: 13 pt, 8 pt corners, filled cyan while stopped.
private struct LoungeTransportButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let cyan: Color
    let ink: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? ink : cyan)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(prominent ? cyan : Color.white.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(cyan.opacity(prominent ? 0 : 0.75), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
    }
}
