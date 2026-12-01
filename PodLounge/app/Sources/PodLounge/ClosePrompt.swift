import AppKit
import PodLoungeCore
import SwiftUI

/// Save / Don't Save / Cancel. Save is the default. Cancel is Escape.
enum UnsavedCloseAlert {
    @MainActor
    static func ask(_ policy: UnsavedClosePolicy) -> UnsavedChoice {
        let alert = NSAlert()
        alert.messageText = policy.title
        if policy.message.isEmpty == false {
            alert.informativeText = policy.message
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        if alert.buttons.count > 2 {
            alert.buttons[2].keyEquivalent = "\u{1b}"
        }
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .dontSave
        default: return .cancel
        }
    }
}

/// Red close button. Forwards every other window event to SwiftUI's delegate.
struct WindowCloseCatcher: NSViewRepresentable {
    var allowClose: () -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(allowClose: allowClose)
    }

    func makeNSView(context: Context) -> NSView {
        let view = CloseCatcherView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.allowClose = allowClose
        (nsView as? CloseCatcherView)?.coordinator = context.coordinator
        context.coordinator.install(on: nsView)
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        var allowClose: () -> Bool
        nonisolated(unsafe) weak var forward: NSWindowDelegate?

        init(allowClose: @escaping () -> Bool) {
            self.allowClose = allowClose
        }

        func install(on view: NSView) {
            guard let window = view.window else { return }
            if window.delegate !== self {
                if window.delegate !== forward {
                    forward = window.delegate
                }
                window.delegate = self
            }
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            allowClose()
        }

        nonisolated override func responds(to aSelector: Selector!) -> Bool {
            if aSelector == #selector(NSWindowDelegate.windowShouldClose(_:)) { return true }
            if let forward, forward.responds(to: aSelector) { return true }
            return super.responds(to: aSelector)
        }

        nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
            if let forward, forward.responds(to: aSelector) { return forward }
            return super.forwardingTarget(for: aSelector)
        }
    }
}

private final class CloseCatcherView: NSView {
    weak var coordinator: WindowCloseCatcher.Coordinator?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.install(on: self)
    }
}
