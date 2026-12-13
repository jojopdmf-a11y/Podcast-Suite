import AppKit
import SwiftUI

/// Lounge-only. Standalone keeps the empty-state drop zone and does not use this.
public enum LevelerFinderDropPolicy {
    public static func isActive(mode: LevelerHostMode, hasHandler: Bool) -> Bool {
        mode == .lounge && hasHandler
    }
}

/// Finder files dropped on TheRoof. Clicks pass through unless a file drag is active.
struct LevelerFinderDropCatcher: NSViewRepresentable {
    var enabled: Bool
    var onHover: (Bool) -> Void
    var onDrop: ([URL]) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> LevelerFinderDropAnchor {
        let view = LevelerFinderDropAnchor()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: LevelerFinderDropAnchor, context: Context) {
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
        let dropView = LevelerFinderDropView()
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
            let frame = anchor.convert(anchor.bounds, to: content)
            guard frame.width > 1, frame.height > 1 else {
                dropView.isHidden = true
                return
            }
            dropView.isHidden = false
            dropView.frame = frame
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

final class LevelerFinderDropAnchor: NSView {
    var coordinator: LevelerFinderDropCatcher.Coordinator?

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

final class LevelerFinderDropView: NSView {
    var acceptsDrops = true
    var onHover: (Bool) -> Void = { _ in }
    var onDrop: ([URL]) -> Bool = { _ in false }
    private var hovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard acceptsDrops, bounds.contains(local) else { return nil }
        guard Self.fileURLs(from: NSPasteboard(name: .drag)).isEmpty == false else { return nil }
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
        let urls = Self.audioURLs(from: sender.draggingPasteboard)
        guard urls.isEmpty == false else { return false }
        return onDrop(urls)
    }

    private func accept(_ sender: NSDraggingInfo) -> Bool {
        guard acceptsDrops else { return false }
        return Self.audioURLs(from: sender.draggingPasteboard).isEmpty == false
    }

    private func setHovering(_ hovering: Bool) {
        guard hovering != self.hovering else { return }
        self.hovering = hovering
        onHover(hovering)
    }

    private static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], urls.isEmpty == false {
            return urls
        }
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pasteboard.propertyList(forType: legacy) as? [String] {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        return []
    }

    private static func audioURLs(from pasteboard: NSPasteboard) -> [URL] {
        fileURLs(from: pasteboard).filter { url in
            AudioFileIO.importExtensions.contains(url.pathExtension.lowercased())
        }
    }
}
