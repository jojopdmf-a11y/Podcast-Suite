import SwiftUI

/// ABOUT for the Lounge room bar. Opens the same panel as the standalone header.
public struct LevelerLoungeAboutButton: View {
    @ObservedObject private var session: LevelerSession

    public init(session: LevelerSession) {
        self.session = session
    }

    public var body: some View {
        Button(LoungeFace.buttonTitle("ABOUT")) { session.requestLoungeAbout() }
            .buttonStyle(LevelerGhostButtonStyle(lounge: true))
            .accessibilityIdentifier("leveler.about")
    }
}
