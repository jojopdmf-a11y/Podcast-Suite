import AppKit
import PodLoungeCore

/// "Add the new tracks to TheValet?"
///
/// The previous card was a borderless window started with `NSApp.runModal`. A borderless
/// window cannot become key, so the modal loop ran and none of the buttons received clicks.
/// This is the same application-modal alert the unsaved-close prompt uses, including for
/// window close and quit, where a sheet cannot be started reliably.
enum StripperLeavePrompt {
    @MainActor
    static func ask(sourceName: String, trackCount: Int) -> StripperLeaveChoice {
        choice(for: makeAlert(sourceName: sourceName, trackCount: trackCount).runModal())
    }

    @MainActor
    static func makeAlert(sourceName: String, trackCount: Int) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = StripperLeaveCopy.title
        alert.informativeText = StripperLeaveCopy.message(sourceName: sourceName, trackCount: trackCount)
        alert.alertStyle = .warning
        // Right to left: Add to TheValet (Return), Cancel (Escape), Leave Without Adding.
        alert.addButton(withTitle: "Add to TheValet")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Leave Without Adding")
        if alert.buttons.count > 2 {
            alert.buttons[1].keyEquivalent = "\u{1b}"
            alert.buttons[2].keyEquivalent = ""
            alert.buttons[0].setAccessibilityIdentifier("stripper.leave.add")
            alert.buttons[1].setAccessibilityIdentifier("stripper.leave.cancel")
            alert.buttons[2].setAccessibilityIdentifier("stripper.leave.discard")
        }
        return alert
    }

    static func choice(for response: NSApplication.ModalResponse) -> StripperLeaveChoice {
        switch response {
        case .alertFirstButtonReturn:
            return .addThenLeave
        case .alertThirdButtonReturn:
            return .leaveWithoutAdding
        default:
            return .cancel
        }
    }
}
