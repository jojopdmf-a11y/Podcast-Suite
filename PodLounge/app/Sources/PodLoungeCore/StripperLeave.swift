import Foundation

/// What the user picked when leaving TheStrip with tracks that are not in TheValet yet.
public enum StripperLeaveChoice: Equatable, Sendable {
    case addThenLeave
    case leaveWithoutAdding
    case cancel
}

public enum StripperLeaveCopy {
    public static let title = "Add the new tracks to TheValet?"

    /// `<name>` is the source file name. `trackCount` is how many new tracks the split made.
    public static func message(sourceName: String, trackCount: Int) -> String {
        let trimmed = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "the file" : trimmed
        return "You split \(name) into \(trackCount) tracks but haven't added them. If you leave now, they'll be lost."
    }

    public static func shouldPrompt(inStripper: Bool, trackCount: Int) -> Bool {
        inStripper && trackCount > 0
    }
}
