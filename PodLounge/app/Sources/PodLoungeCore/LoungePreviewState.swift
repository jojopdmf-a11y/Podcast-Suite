import Foundation

/// One preview at a time. Starting a new key replaces the old one. Stop clears it.
public struct LoungePreviewState: Equatable, Sendable {
    public private(set) var key: String?

    public init() {}

    public mutating func start(_ key: String) {
        self.key = key
    }

    public mutating func stop() {
        key = nil
    }

    public func isPlaying(_ key: String) -> Bool {
        self.key == key
    }

    /// Back to Lounge, switching rooms, starting a split, or closing the naming panel.
    public mutating func stopForRoomChange() {
        stop()
    }
}
