import LilLevelerKit
import SwiftUI

enum ThirdPartyNoticesText {
    static let title = "Third-Party Notices"
    static var body: String { LAMENotice.summary + "\n\n" + RNNoiseNotice.summary }
}

extension ProjectSession {
    /// Opens the notices sheet. From the About alert, the sheet waits one turn.
    /// Presenting it in the same turn as that alert's dismissal leaves a stuck dialog.
    func presentThirdPartyNotices(afterAboutAlert: Bool = false) {
        if afterAboutAlert || showAbout {
            showAbout = false
            DispatchQueue.main.async { [weak self] in
                self?.showThirdPartyNotices = true
            }
        } else {
            showThirdPartyNotices = true
        }
    }

    /// Done, Escape, and Return. Clears the flag the sheet is bound to.
    func dismissThirdPartyNotices() {
        showThirdPartyNotices = false
    }
}

/// License text for LAME and RNNoise.
///
/// This used to be a SwiftUI alert. A macOS alert shows three buttons, and this
/// one declared four, so OK (the only close control, and the cancel button) was
/// dropped. The three that remained open a file or a website and did not close
/// the dialog. A sheet can keep those buttons and a Done button.
struct ThirdPartyNoticesSheet: View {
    @EnvironmentObject private var session: ProjectSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ThirdPartyNoticesText.title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(LoungeTheme.text)
                .accessibilityIdentifier("notices.title")

            ScrollView {
                Text(ThirdPartyNoticesText.body)
                    .font(.system(size: 13))
                    .foregroundStyle(LoungeTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)

            HStack(spacing: 8) {
                Button("Show LGPL Text") { LAMENotice.openCopying() }
                    .buttonStyle(LoungeButtonStyle())
                    .accessibilityIdentifier("notices.lgpl")
                Button("LAME Website") { LAMENotice.openWebsite() }
                    .buttonStyle(LoungeButtonStyle())
                    .accessibilityIdentifier("notices.website")
                Button("Show RNNoise License") { RNNoiseNotice.openCopying() }
                    .buttonStyle(LoungeButtonStyle())
                    .accessibilityIdentifier("notices.rnnoise")
                Spacer(minLength: 12)
                Button("Done") { session.dismissThirdPartyNotices() }
                    .buttonStyle(LoungeButtonStyle(prominent: true))
                    // Return is defaultAction. Escape is cancelAction. One button keeps
                    // the closer shortcut only, so Escape is registered again underneath.
                    .keyboardShortcut(.defaultAction)
                    .keyboardShortcut(.cancelAction)
                    .background {
                        Button("Done") { session.dismissThirdPartyNotices() }
                            .keyboardShortcut(.cancelAction)
                            .labelsHidden()
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
                    .accessibilityIdentifier("notices.done")
            }
            .layoutPriority(1)
        }
        .padding(20)
        .frame(
            minWidth: 640,
            idealWidth: 640,
            maxWidth: 720,
            minHeight: 360,
            idealHeight: 480,
            maxHeight: 560
        )
        .background(LoungeTheme.background)
        .preferredColorScheme(.dark)
        .onExitCommand { session.dismissThirdPartyNotices() }
        .accessibilityIdentifier("notices.sheet")
    }
}
