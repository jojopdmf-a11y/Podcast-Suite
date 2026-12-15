import Testing
@testable import PodProducerKit

@Test func loungeButtonTitleChangesCaseAndKeepsTheWords() {
    #expect(LoungeFace.buttonTitle("SHOW IN FINDER") == "Show in Finder")
    #expect(LoungeFace.buttonTitle("ADD SELECTED") == "Add Selected")
    #expect(LoungeFace.buttonTitle("STOP REC") == "Stop Rec")
    #expect(LoungeFace.buttonTitle("RECORD") == "Record")
    #expect(LoungeFace.buttonTitle("STANDBY") == "Standby")
    #expect(LoungeFace.buttonTitle("NEW TRACK") == "New Track")
    #expect(LoungeFace.buttonTitle("CHOOSE FILES…") == "Choose Files…")
    #expect(LoungeFace.buttonTitle("EXPORT TO THEVALET") == "Export to TheValet")
    #expect(LoungeFace.buttonTitle("Open Settings") == "Open Settings")
    #expect(LoungeFace.buttonTitle("RECORD", lounge: false) == "RECORD")
}

@Test func loungeButtonStyleDefaultsOff() {
    #expect(LoungeFace.buttonCornerRadius == 8)
    #expect(LoungeFace.panelCornerRadius == 14)
    #expect(KitLoungeKey.defaultValue == false)
    #expect(MixerPrimaryButtonStyle().lounge == false)
    #expect(MixerPrimaryButtonStyle().compact == false)
    #expect(MixerGhostButtonStyle().lounge == false)
    #expect(MixerGhostButtonStyle().engaged == false)
    #expect(MixerRecordButtonStyle().lounge == false)
    #expect(MixerStandbyButtonStyle(engaged: false).lounge == false)
}
