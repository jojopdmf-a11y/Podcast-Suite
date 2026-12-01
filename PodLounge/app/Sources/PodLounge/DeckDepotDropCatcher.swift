import AppKit
import PodLoungeCore
import SwiftUI
import UniformTypeIdentifiers

/// Drop target for a Valet row on TheDecks.
///
/// Clicks pass through. The view only takes the mouse while a Valet row is on the
/// drag pasteboard, so Play, the faders, and the waveform still get their clicks.
struct DeckDepotDropCatcher: NSViewRepresentable {
    var enabled: Bool
    var onHover: (Bool) -> Void
    var onDrop: (String) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DeckDropAnchor {
        let view = DeckDropAnchor()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: DeckDropAnchor, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.onHover = onHover
        context.coordinator.onDrop = onDrop
        nsView.coordinator = context.coordinator
        if enabled == false {
            context.coordinator.setHovering(false)
        }
        context.coordinator.sync(anchor: nsView)
    }

    @MainActor
    final class Coordinator {
        let dropView = DeckDepotDropView()
        var enabled = true
        var onHover: (Bool) -> Void = { _ in }
        var onDrop: (String) -> Bool = { _ in false }

        func sync(anchor: NSView) {
            dropView.onHover = { [weak self] hovering in
                self?.setHovering(hovering)
            }
            dropView.onDrop = { [weak self] assetID in
                guard let self, self.enabled else { return false }
                return self.onDrop(assetID)
            }
            dropView.acceptsDrops = enabled
            guard let content = anchor.window?.contentView else { return }
            if dropView.superview !== content {
                content.addSubview(dropView, positioned: .above, relativeTo: nil)
            }
            let full = anchor.convert(anchor.bounds, to: content)
            let visible: NSRect
            if let clip = anchor.enclosingScrollView?.contentView {
                let clipRect = clip.convert(clip.bounds, to: content)
                visible = full.intersection(clipRect)
            } else {
                visible = full
            }
            guard visible.width > 1, visible.height > 1, visible.isNull == false else {
                dropView.isHidden = true
                return
            }
            dropView.isHidden = false
            dropView.frame = visible
        }

        func setHovering(_ hovering: Bool) {
            let show = hovering && enabled
            onHover(show)
        }

        func teardown() {
            dropView.removeFromSuperview()
            setHovering(false)
        }
    }
}

final class DeckDropAnchor: NSView {
    var coordinator: DeckDepotDropCatcher.Coordinator?

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        coordinator?.sync(anchor: self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            coordinator?.teardown()
        } else {
            coordinator?.sync(anchor: self)
        }
    }
}

final class DeckDepotDropView: NSView {
    var acceptsDrops = true
    var onHover: (Bool) -> Void = { _ in }
    var onDrop: (String) -> Bool = { _ in false }
    private var hovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([Self.dragType])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard acceptsDrops, bounds.contains(local), Self.depotDragIsActive else { return nil }
        return self
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accept(sender) else { return [] }
        setHovering(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accept(sender) else { return [] }
        setHovering(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setHovering(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        setHovering(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        accept(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setHovering(false)
        guard let assetID = Self.assetID(from: sender.draggingPasteboard) else { return false }
        return onDrop(assetID)
    }

    private func accept(_ sender: NSDraggingInfo) -> Bool {
        guard acceptsDrops else { return false }
        return Self.assetID(from: sender.draggingPasteboard) != nil
    }

    private func setHovering(_ hovering: Bool) {
        guard hovering != self.hovering else { return }
        self.hovering = hovering
        onHover(hovering)
    }

    private static var dragType: NSPasteboard.PasteboardType {
        NSPasteboard.PasteboardType(UTType.podLoungeDepotAsset.identifier)
    }

    static var depotDragIsActive: Bool {
        NSPasteboard(name: .drag).types?.contains(dragType) == true
    }

    static func assetID(from pasteboard: NSPasteboard) -> String? {
        LaneDropView.assetID(from: pasteboard)
    }
}
