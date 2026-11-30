import Foundation

/// What the user picked on the save alert. Tests pass this in. The app gets it from the alert.
public enum UnsavedChoice: Equatable, Sendable {
    case save
    case dontSave
    case cancel
}

/// Whether quit, close, New, or Open should ask, and what the alert says.
public struct UnsavedClosePolicy: Equatable, Sendable {
    public var isDirty: Bool
    public var isRecording: Bool
    public var hasSavedProject: Bool
    public var projectName: String

    public init(isDirty: Bool, isRecording: Bool, hasSavedProject: Bool, projectName: String) {
        self.isDirty = isDirty
        self.isRecording = isRecording
        self.hasSavedProject = hasSavedProject
        self.projectName = projectName
    }

    /// A clean, idle project closes with no alert. A take that is still recording
    /// always asks, so quit cannot stop it without a choice.
    public var shouldPrompt: Bool { isDirty || isRecording }

    public var displayName: String {
        let trimmed = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    public var title: String {
        "Save changes to \"\(displayName)\" before closing?"
    }

    public var message: String {
        isRecording ? "A take is still recording in TheDecks." : ""
    }
}

/// What to do after the alert. `stopRecording` uses the same stop as the Stop button.
/// Cancel leaves the take running. A cancelled Save panel sets `proceed` to false.
public struct UnsavedClosePlan: Equatable, Sendable {
    public var proceed: Bool
    public var stopRecording: Bool
    public var writeChanges: Bool
    public var needsSavePanel: Bool

    public init(proceed: Bool, stopRecording: Bool, writeChanges: Bool, needsSavePanel: Bool) {
        self.proceed = proceed
        self.stopRecording = stopRecording
        self.writeChanges = writeChanges
        self.needsSavePanel = needsSavePanel
    }

    public static let aborted = UnsavedClosePlan(
        proceed: false, stopRecording: false, writeChanges: false, needsSavePanel: false
    )
    public static let straightThrough = UnsavedClosePlan(
        proceed: true, stopRecording: false, writeChanges: false, needsSavePanel: false
    )
}

public enum UnsavedClose {
    /// `choice` is ignored when the project is clean and nothing is recording.
    /// `savePanelSaved` is the Save panel. It only matters for a project that was never saved.
    public static func decide(
        policy: UnsavedClosePolicy,
        choice: UnsavedChoice,
        savePanelSaved: Bool = true
    ) -> UnsavedClosePlan {
        guard policy.shouldPrompt else { return .straightThrough }
        switch choice {
        case .cancel:
            return .aborted
        case .dontSave:
            return UnsavedClosePlan(
                proceed: true,
                stopRecording: policy.isRecording,
                writeChanges: false,
                needsSavePanel: false
            )
        case .save:
            let needsPanel = policy.hasSavedProject == false
            if needsPanel, savePanelSaved == false { return .aborted }
            return UnsavedClosePlan(
                proceed: true,
                stopRecording: policy.isRecording,
                writeChanges: true,
                needsSavePanel: needsPanel
            )
        }
    }
}
