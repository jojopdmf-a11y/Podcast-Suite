import AppKit
import PodLoungeCore
import SwiftUI

/// Modal card for leaving TheStrip with tracks that are not in TheValet yet.
/// Runs modally so Back to Lounge, switching rooms, Save As, window close, and quit can all wait on it.
enum StripperLeavePrompt {
    @MainActor
    static func ask(sourceName: String, trackCount: Int) -> StripperLeaveChoice {
        let gate = LeaveGate()
        let host = NSHostingController(
            rootView: StripperLeaveDialog(sourceName: sourceName, trackCount: trackCount, choose: gate.finish)
        )
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.borderless]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.level = .modalPanel
        host.view.frame.size = NSSize(width: 480, height: 180)
        window.setContentSize(NSSize(width: 480, height: 180))
        if let parent = NSApp.keyWindow {
            let frame = parent.frame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.midY - size.height / 2
            ))
        } else {
            window.center()
        }
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let choice: StripperLeaveChoice?
            if event.keyCode == 53 {
                choice = .cancel
            } else if event.keyCode == 36 || event.keyCode == 76 {
                choice = .addThenLeave
            } else {
                choice = nil
            }
            guard let choice else { return event }
            // Local monitors run on the thread that installed them, which is the main thread here.
            MainActor.assumeIsolated {
                gate.finish(choice)
            }
            return nil
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: window)
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        window.orderOut(nil)
        return gate.choice
    }
}

@MainActor
private final class LeaveGate {
    var choice: StripperLeaveChoice = .cancel
    private var done = false

    func finish(_ choice: StripperLeaveChoice) {
        guard done == false else { return }
        done = true
        self.choice = choice
        NSApp.stopModal()
    }
}

private struct StripperLeaveDialog: View {
    var sourceName: String
    var trackCount: Int
    var choose: (StripperLeaveChoice) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LoungeTheme.cyan)
                    .frame(width: 36, height: 36)
                Text("P")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color(red: 0.03, green: 0.08, blue: 0.10))
                    .frame(width: 36, height: 36)
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(LoungeTheme.amber)
                    .offset(x: 8, y: -4)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(StripperLeaveCopy.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LoungeTheme.text)
                Text(StripperLeaveCopy.message(sourceName: sourceName, trackCount: trackCount))
                    .font(.system(size: 13))
                    .foregroundStyle(LoungeTheme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button("Leave Without Adding") { choose(.leaveWithoutAdding) }
                        .buttonStyle(LoungeButtonStyle())
                        .accessibilityIdentifier("stripper.leave.discard")
                    Button("Cancel") { choose(.cancel) }
                        .buttonStyle(LoungeButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("stripper.leave.cancel")
                    Button("Add to TheValet") { choose(.addThenLeave) }
                        .buttonStyle(LoungeButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("stripper.leave.add")
                }
            }
        }
        .padding(16)
        .frame(width: 460)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LoungeTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(LoungeTheme.cyan.opacity(0.35), lineWidth: 1)
        )
    }
}
