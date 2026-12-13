import AppKit
import PodLoungeCore
import SwiftUI
import UniformTypeIdentifiers

enum FinderAudioDrag {
    static let legacyNames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    static let depotType = NSPasteboard.PasteboardType(UTType.podLoungeDepotAsset.identifier)

    static func isDepotDrag(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.types?.contains(depotType) == true
    }

    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], urls.isEmpty == false {
            return urls
        }
        if let paths = pasteboard.propertyList(forType: legacyNames) as? [String] {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        return []
    }

    static func audioURLs(from pasteboard: NSPasteboard) -> [URL] {
        DepotAudioFiles.audioURLs(in: fileURLs(from: pasteboard))
    }
}

/// Cyan "Drop to add" frame. Clicks pass through; only the drag highlight uses it.
struct FinderDropHighlight: View {
    var identifier: String

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(LoungeTheme.cyan.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(LoungeTheme.cyan, lineWidth: 3)
            )
            .overlay {
                Text("Drop to add")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LoungeTheme.cyan)
            }
            .padding(8)
            .allowsHitTesting(false)
            .accessibilityIdentifier(identifier)
    }
}

/// Finder audio dropped on TheValet or TheCut.
///
/// Clicks pass through. The view only takes the mouse while Finder file URLs are
/// on the drag pasteboard, and never while a Valet row is being dragged, so row
/// drags, lane clicks, and clip edits keep working.
struct FinderAudioDropCatcher: NSViewRepresentable {
    var enabled: Bool
    var onHover: (Bool) -> Void
    var onDrop: ([URL]) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> FinderDropAnchor {
        let view = FinderDropAnchor()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: FinderDropAnchor, context: Context) {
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
        let dropView = FinderAudioDropView()
        var enabled = true
        var onHover: (Bool) -> Void = { _ in }
        var onDrop: ([URL]) -> Bool = { _ in false }

        func sync(anchor: NSView) {
            dropView.onHover = { [weak self] hovering in
                self?.setHovering(hovering)
            }
            dropView.onDrop = { [weak self] urls in
                guard let self, self.enabled else { return false }
                return self.onDrop(urls)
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
            onHover(hovering && enabled)
        }

        func teardown() {
            dropView.removeFromSuperview()
            setHovering(false)
        }
    }
}

final class FinderDropAnchor: NSView {
    var coordinator: FinderAudioDropCatcher.Coordinator?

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

final class FinderAudioDropView: NSView {
    var acceptsDrops = true
    var onHover: (Bool) -> Void = { _ in }
    var onDrop: ([URL]) -> Bool = { _ in false }
    private var hovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, FinderAudioDrag.legacyNames])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard acceptsDrops, bounds.contains(local) else { return nil }
        let board = NSPasteboard(name: .drag)
        guard FinderAudioDrag.isDepotDrag(board) == false else { return nil }
        guard FinderAudioDrag.fileURLs(from: board).isEmpty == false else { return nil }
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
        let urls = FinderAudioDrag.audioURLs(from: sender.draggingPasteboard)
        guard urls.isEmpty == false else { return false }
        return onDrop(urls)
    }

    private func accept(_ sender: NSDraggingInfo) -> Bool {
        guard acceptsDrops else { return false }
        let board = sender.draggingPasteboard
        guard FinderAudioDrag.isDepotDrag(board) == false else { return false }
        return FinderAudioDrag.audioURLs(from: board).isEmpty == false
    }

    private func setHovering(_ hovering: Bool) {
        guard hovering != self.hovering else { return }
        self.hovering = hovering
        onHover(hovering)
    }
}
