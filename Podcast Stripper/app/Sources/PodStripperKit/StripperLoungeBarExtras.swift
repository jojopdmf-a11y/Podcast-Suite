import SwiftUI

/// YOUR MAC and SETTINGS. The standalone header and the Lounge room bar use this same pair.
struct StripperHeaderTools: View {
    var onMac: () -> Void
    var onSettings: () -> Void
    var lounge: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onMac) {
                Label(LoungeFace.buttonTitle("YOUR MAC", lounge: lounge), systemImage: "laptopcomputer")
                    .font(.system(size: lounge ? LoungeFace.buttonFontSize : 11, weight: lounge ? .semibold : .bold, design: lounge ? .default : .rounded))
                    .tracking(lounge ? 0 : 0.8)
                    .padding(.horizontal, lounge ? 0 : 14)
                    .padding(.vertical, lounge ? 0 : 8)
            }
            .buttonStyle(StripperGhostButtonStyle(lounge: lounge))
            .help("This Mac’s chip, RAM, and a scaled wait estimate")
            .accessibilityIdentifier("stripper.mac")
            Button(action: onSettings) {
                Label(LoungeFace.buttonTitle("SETTINGS", lounge: lounge), systemImage: "gearshape.fill")
                    .font(.system(size: lounge ? LoungeFace.buttonFontSize : 11, weight: lounge ? .semibold : .bold, design: lounge ? .default : .rounded))
                    .tracking(lounge ? 0 : 0.8)
                    .padding(.horizontal, lounge ? 0 : 14)
                    .padding(.vertical, lounge ? 0 : 8)
            }
            .buttonStyle(StripperGhostButtonStyle(lounge: lounge))
            .accessibilityIdentifier("stripper.settings")
        }
    }
}

/// Room-bar slot for the Lounge. Opens the same sheets as the standalone header.
public struct StripperLoungeBarExtras: View {
    @ObservedObject private var model: StripperLoungeModel

    public init(model: StripperLoungeModel) {
        self.model = model
    }

    public var body: some View {
        StripperHeaderTools(
            onMac: { model.requestMacNeeds() },
            onSettings: { model.requestSettings() },
            lounge: true
        )
    }
}
