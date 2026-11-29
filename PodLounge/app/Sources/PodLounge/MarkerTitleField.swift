import AppKit
import SwiftUI

/// Inline marker name. Focuses itself and selects the whole title so typing replaces it.
struct MarkerTitleField: NSViewRepresentable {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> MarkerTitleNSTextField {
        let field = MarkerTitleNSTextField()
        field.isEditable = true
        field.isSelectable = true
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 10, weight: .semibold)
        field.textColor = NSColor(calibratedRed: 0.90, green: 0.96, blue: 0.97, alpha: 1)
        field.stringValue = text
        field.delegate = context.coordinator
        field.cell?.sendsActionOnEndEditing = false
        return field
    }

    func updateNSView(_ field: MarkerTitleNSTextField, context: Context) {
        context.coordinator.onSubmit = onSubmit
        if field.stringValue != text {
            field.stringValue = text
        }
        guard isFocused.wrappedValue, context.coordinator.didFocus == false else { return }
        context.coordinator.didFocus = true
        focus(field)
    }

    private func focus(_ field: NSTextField) {
        DispatchQueue.main.async {
            guard let window = field.window else {
                DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
                return
            }
            window.makeFirstResponder(field)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var onSubmit: () -> Void
        var didFocus = false

        init(text: Binding<String>, onSubmit: @escaping () -> Void) {
            self.text = text
            self.onSubmit = onSubmit
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit()
                return true
            }
            return false
        }
    }
}

final class MarkerTitleNSTextField: NSTextField {
    /// The field only exists while a marker is being named, so take focus as soon as it is on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === window else { return }
            if window.firstResponder !== self.currentEditor() {
                window.makeFirstResponder(self)
            }
            self.currentEditor()?.selectAll(nil)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            DispatchQueue.main.async { [weak self] in
                self?.currentEditor()?.selectAll(nil)
            }
        }
        return became
    }
}
