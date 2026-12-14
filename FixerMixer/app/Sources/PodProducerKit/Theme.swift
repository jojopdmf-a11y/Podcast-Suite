import SwiftUI

/// Shared suite look with PodStripper (dark panel + cyan neon).
enum MixerTheme {
    static let bgTop = Color(red: 0.06, green: 0.09, blue: 0.12)
    static let bgBottom = Color(red: 0.03, green: 0.04, blue: 0.06)
    static let panel = Color(red: 0.08, green: 0.11, blue: 0.15)
    static let panelRaised = Color(red: 0.10, green: 0.14, blue: 0.18)
    static let cyan = Color(red: 0.20, green: 0.92, blue: 0.95)
    static let cyanDim = Color(red: 0.20, green: 0.92, blue: 0.95).opacity(0.55)
    static let cyanFaint = Color(red: 0.20, green: 0.92, blue: 0.95).opacity(0.18)
    static let lime = Color(red: 0.78, green: 0.95, blue: 0.20)
    static let textPrimary = Color(red: 0.88, green: 0.94, blue: 0.96)
    static let textSecondary = Color(red: 0.55, green: 0.68, blue: 0.72)
    static let danger = Color(red: 1.0, green: 0.35, blue: 0.38)
    static let meterGreen = Color(red: 0.25, green: 0.90, blue: 0.55)
    static let meterYellow = Color(red: 0.95, green: 0.85, blue: 0.20)
    static let meterRed = Color(red: 1.0, green: 0.30, blue: 0.35)

    static var windowBackground: some View {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    func mixerPanel(cornerRadius: CGFloat = 12, glow: Bool = false) -> some View {
        modifier(MixerPanelModifier(cornerRadius: cornerRadius, glow: glow))
    }
}

private struct MixerPanelModifier: ViewModifier {
    var cornerRadius: CGFloat
    var glow: Bool
    @Environment(\.kitLounge) private var lounge

    func body(content: Content) -> some View {
        if lounge {
            content
                .background(
                    RoundedRectangle(cornerRadius: LoungeFace.panelCornerRadius, style: .continuous)
                        .fill(LoungeFace.panelFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LoungeFace.panelCornerRadius, style: .continuous)
                        .stroke(LoungeFace.panelStroke, lineWidth: 1)
                )
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(MixerTheme.panel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(MixerTheme.cyan.opacity(glow ? 0.9 : 0.35), lineWidth: 1.1)
                        .shadow(color: glow ? MixerTheme.cyan.opacity(0.4) : .clear, radius: glow ? 8 : 0)
                )
        }
    }
}

struct MixerPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var lounge: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        MixerPrimaryFace(configuration: configuration, compact: compact, forcedLounge: lounge)
    }
}

private struct MixerPrimaryFace: View {
    let configuration: ButtonStyleConfiguration
    let compact: Bool
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : (compact ? 10 : 16))
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : (compact ? 7 : 10))
            .foregroundStyle(MixerTheme.bgBottom)
            .background(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .fill(configuration.isPressed ? MixerTheme.lime : MixerTheme.cyan)
                    .shadow(color: MixerTheme.cyan.opacity(0.45), radius: configuration.isPressed ? 3 : 8)
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face
        }
    }
}

struct MixerGhostButtonStyle: ButtonStyle {
    var engaged: Bool = false
    /// Shorter face for a button that has to sit in a short panel header.
    var compact: Bool = false
    var lounge: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        MixerGhostFace(configuration: configuration, engaged: engaged, compact: compact, forcedLounge: lounge)
    }
}

private struct MixerGhostFace: View {
    let configuration: ButtonStyleConfiguration
    let engaged: Bool
    let compact: Bool
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : (compact ? 8 : 10))
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : (compact ? 3 : 7))
            .foregroundStyle((engaged || configuration.isPressed) ? MixerTheme.lime : MixerTheme.cyan)
            .background(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .fill(engaged ? MixerTheme.cyan.opacity(0.22) : MixerTheme.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .stroke(
                        engaged ? MixerTheme.lime.opacity(0.9) : MixerTheme.cyan.opacity(0.45),
                        lineWidth: engaged ? 1.4 : 1
                    )
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face
        }
    }
}

struct MixerRecordButtonStyle: ButtonStyle {
    var lounge: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        MixerRecordFace(configuration: configuration, forcedLounge: lounge)
    }
}

private struct MixerRecordFace: View {
    let configuration: ButtonStyleConfiguration
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : 10)
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : 7)
            .foregroundStyle(MixerTheme.bgBottom)
            .background(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .fill(configuration.isPressed ? MixerTheme.meterRed : MixerTheme.danger)
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face
        }
    }
}

struct MixerStandbyButtonStyle: ButtonStyle {
    var engaged: Bool
    var lounge: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        MixerStandbyFace(configuration: configuration, engaged: engaged, forcedLounge: lounge)
    }
}

private struct MixerStandbyFace: View {
    let configuration: ButtonStyleConfiguration
    let engaged: Bool
    let forcedLounge: Bool
    @Environment(\.kitLounge) private var kitLounge
    @Environment(\.isEnabled) private var isEnabled

    private var lounge: Bool { forcedLounge || kitLounge }

    var body: some View {
        let face = configuration.label
            .padding(.horizontal, lounge ? LoungeFace.buttonHorizontalPadding : 10)
            .padding(.vertical, lounge ? LoungeFace.buttonVerticalPadding : 7)
            .foregroundStyle(engaged ? MixerTheme.bgBottom : MixerTheme.lime)
            .background(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .fill(engaged ? MixerTheme.lime : MixerTheme.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LoungeFace.buttonCornerRadius, style: .continuous)
                    .stroke(MixerTheme.lime.opacity(engaged ? 0.95 : 0.55), lineWidth: engaged ? 1.4 : 1)
            )
        if lounge {
            face
                .font(.system(size: LoungeFace.buttonFontSize, weight: .semibold))
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
        } else {
            face
        }
    }
}

/// Shared SEL control — selected = solid lime fill, black “SEL” + black dot (Julie’s style).
/// Sized ~66% smaller than the original 11/28/54 chrome so channel names get the width.
struct SelectChannelButton: View {
    enum Chrome {
        /// Master column. Flat lime fill.
        case classic
        /// Channel strips. Bevelled pill, same slot.
        case bevel
    }

    var isSelected: Bool
    /// Master strip uses a full-width SEL; channel strips stay compact.
    var expandsHorizontally: Bool = false
    var chrome: Chrome = .classic
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            if chrome == .bevel {
                bevelLabel
            } else {
                classicLabel
            }
        }
        .buttonStyle(.plain)
    }

    private var classicLabel: some View {
        HStack(spacing: 2) {
            Text("SEL")
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .tracking(0.3)
            Circle()
                .fill(isSelected ? MixerTheme.bgBottom : Color.clear)
                .frame(width: 3, height: 3)
        }
        .foregroundStyle(isSelected ? MixerTheme.bgBottom : MixerTheme.cyan)
        .frame(maxWidth: expandsHorizontally ? .infinity : nil)
        .frame(minWidth: expandsHorizontally ? nil : 18, minHeight: 10)
        .padding(.horizontal, expandsHorizontally ? 0 : 3)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(isSelected ? MixerTheme.lime : MixerTheme.panelRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .stroke(
                    isSelected ? MixerTheme.lime : MixerTheme.cyan.opacity(0.45),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        // Invisible hit padding — keep ≥ ~22pt target without growing the chrome.
        .padding(.horizontal, expandsHorizontally ? 0 : 2)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private var bevelLabel: some View {
        let plate = isSelected ? DSPBevelKind.lime : DSPBevelKind.off
        return HStack(spacing: 2) {
            Text("SEL")
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .tracking(0.3)
            Circle()
                .fill(isSelected ? MixerTheme.bgBottom : Color.clear)
                .frame(width: 3, height: 3)
        }
        .foregroundStyle(plate.text)
        .frame(maxWidth: expandsHorizontally ? .infinity : nil)
        .frame(minWidth: expandsHorizontally ? nil : 18, minHeight: 10)
        .padding(.horizontal, expandsHorizontally ? 0 : 3)
        .padding(.vertical, 2)
        .background { DSPBevelPlate(lit: isSelected, kind: .lime) }
        .padding(.horizontal, expandsHorizontally ? 0 : 2)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}
