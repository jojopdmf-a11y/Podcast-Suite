import SwiftUI

/// YOUR MAC and SETTINGS. The standalone header and the Lounge room bar use this same pair.
struct StripperHeaderTools: View {
    var onMac: () -> Void
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onMac) {
                Label("YOUR MAC", systemImage: "laptopcomputer")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(StripperGhostButtonStyle())
            .help("This Mac’s chip, RAM, and a scaled wait estimate")
            .accessibilityIdentifier("stripper.mac")
            Button(action: onSettings) {
                Label("SETTINGS", systemImage: "gearshape.fill")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(StripperGhostButtonStyle())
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
            onSettings: { model.requestSettings() }
        )
    }
}
