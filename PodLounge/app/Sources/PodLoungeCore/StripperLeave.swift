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

/// What one button does to the pending leave. Add continues only when the add itself succeeds.
public struct StripperLeavePlan: Equatable, Sendable {
    public var proceed: Bool
    public var addTracks: Bool
    public var discardTracks: Bool

    public init(proceed: Bool, addTracks: Bool, discardTracks: Bool) {
        self.proceed = proceed
        self.addTracks = addTracks
        self.discardTracks = discardTracks
    }
}

public enum StripperLeave {
    public static func plan(for choice: StripperLeaveChoice) -> StripperLeavePlan {
        switch choice {
        case .cancel:
            return StripperLeavePlan(proceed: false, addTracks: false, discardTracks: false)
        case .leaveWithoutAdding:
            return StripperLeavePlan(proceed: true, addTracks: false, discardTracks: true)
        case .addThenLeave:
            return StripperLeavePlan(proceed: true, addTracks: true, discardTracks: false)
        }
    }

    /// Runs the plan once. A failed add does not discard and does not continue.
    public static func apply(
        _ plan: StripperLeavePlan,
        add: () -> Bool,
        discard: () -> Void
    ) -> Bool {
        if plan.addTracks {
            return add() && plan.proceed
        }
        if plan.discardTracks {
            discard()
            return plan.proceed
        }
        return false
    }
}

/// Accepts one button. A second call is ignored so a double click cannot add and also discard.
public struct StripperLeaveTicket: Equatable, Sendable {
    public private(set) var choice: StripperLeaveChoice?
    private var accepted = false

    public init() {}

    public mutating func resolve(_ choice: StripperLeaveChoice) -> StripperLeavePlan? {
        guard accepted == false else { return nil }
        accepted = true
        self.choice = choice
        return StripperLeave.plan(for: choice)
    }
}
