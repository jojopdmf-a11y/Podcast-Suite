import Testing
@testable import PodLoungeCore

private func policy(
    dirty: Bool,
    recording: Bool = false,
    saved: Bool = true,
    name: String = "PodParlor"
) -> UnsavedClosePolicy {
    UnsavedClosePolicy(
        isDirty: dirty,
        isRecording: recording,
        hasSavedProject: saved,
        projectName: name
    )
}

@Test func aCleanProjectClosesWithoutAsking() {
    let clean = policy(dirty: false)
    #expect(clean.shouldPrompt == false)
    #expect(clean.message.isEmpty)
    let ignored = UnsavedClose.decide(policy: clean, choice: .cancel)
    #expect(ignored == .straightThrough)
}

@Test func aDirtyProjectAsksByNameAndCancelStopsTheAction() {
    let dirty = policy(dirty: true)
    #expect(dirty.shouldPrompt)
    #expect(dirty.title == "Save changes to \"PodParlor\" before closing?")
    #expect(dirty.message.isEmpty)
    let plan = UnsavedClose.decide(policy: dirty, choice: .cancel)
    #expect(plan == .aborted)
    let save = UnsavedClose.decide(policy: dirty, choice: .save)
    #expect(save.proceed)
    #expect(save.writeChanges)
    #expect(save.needsSavePanel == false)
    #expect(save.stopRecording == false)
    let discard = UnsavedClose.decide(policy: dirty, choice: .dontSave)
    #expect(discard.proceed)
    #expect(discard.writeChanges == false)
    #expect(discard.stopRecording == false)
}

@Test func anUntitledSaveGoesThroughThePanelAndACancelledPanelAborts() {
    let untitled = policy(dirty: true, saved: false, name: "   ")
    #expect(untitled.displayName == "Untitled")
    #expect(untitled.title == "Save changes to \"Untitled\" before closing?")
    let cancelled = UnsavedClose.decide(policy: untitled, choice: .save, savePanelSaved: false)
    #expect(cancelled == .aborted)
    #expect(cancelled.stopRecording == false)
    let saved = UnsavedClose.decide(policy: untitled, choice: .save, savePanelSaved: true)
    #expect(saved.proceed)
    #expect(saved.needsSavePanel)
    #expect(saved.writeChanges)
}

@Test func aRecordingTakeIsNamedInTheAlertAndCancelLeavesItRunning() {
    let live = policy(dirty: false, recording: true)
    #expect(live.shouldPrompt)
    #expect(live.message == "A take is still recording in TheDecks.")
    let stay = UnsavedClose.decide(policy: live, choice: .cancel)
    #expect(stay.proceed == false)
    #expect(stay.stopRecording == false)

    let discard = UnsavedClose.decide(policy: live, choice: .dontSave)
    #expect(discard.proceed)
    #expect(discard.stopRecording)
    #expect(discard.writeChanges == false)

    let save = UnsavedClose.decide(policy: live, choice: .save)
    #expect(save.proceed)
    #expect(save.stopRecording)
    #expect(save.writeChanges)

    let untitled = policy(dirty: true, recording: true, saved: false, name: "")
    let panelCancelled = UnsavedClose.decide(policy: untitled, choice: .save, savePanelSaved: false)
    #expect(panelCancelled.proceed == false)
    #expect(panelCancelled.stopRecording == false)
}
