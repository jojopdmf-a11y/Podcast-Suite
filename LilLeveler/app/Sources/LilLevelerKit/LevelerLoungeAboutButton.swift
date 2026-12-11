import SwiftUI

/// ABOUT for the Lounge room bar. Opens the same panel as the standalone header.
public struct LevelerLoungeAboutButton: View {
    @ObservedObject private var session: LevelerSession

    public init(session: LevelerSession) {
        self.session = session
    }

    public var body: some View {
        Button("ABOUT") { session.requestLoungeAbout() }
            .buttonStyle(LevelerGhostButtonStyle())
            .accessibilityIdentifier("leveler.about")
            .controlSize(.small)
    }
}
