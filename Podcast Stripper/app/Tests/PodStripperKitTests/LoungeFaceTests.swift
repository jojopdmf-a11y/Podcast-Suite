import Testing
@testable import PodStripperKit

@Test func loungeButtonTitleChangesCaseAndKeepsTheWords() {
    #expect(LoungeFace.buttonTitle("SHOW IN FINDER") == "Show in Finder")
    #expect(LoungeFace.buttonTitle("SPLIT INTO TRACKS") == "Split into Tracks")
    #expect(LoungeFace.buttonTitle("BACK TO TOP") == "Back to Top")
    #expect(LoungeFace.buttonTitle("WORKING…") == "Working…")
    #expect(LoungeFace.buttonTitle("CHOOSE…") == "Choose…")
    #expect(LoungeFace.buttonTitle("RE-LEVEL") == "Re-Level")
    #expect(LoungeFace.buttonTitle("HIDE DSP") == "Hide DSP")
    #expect(LoungeFace.buttonTitle("SHOW LGPL TEXT") == "Show LGPL Text")
    #expect(LoungeFace.buttonTitle("EXPORT TO THEVALET") == "Export to TheValet")
    #expect(LoungeFace.buttonTitle("Add to TheValet") == "Add to TheValet")
    #expect(LoungeFace.buttonTitle("THIRD-PARTY NOTICES") == "Third-Party Notices")
    #expect(LoungeFace.buttonTitle("PLAY", lounge: false) == "PLAY")
    #expect(LoungeFace.buttonTitle("PLAY", lounge: true) == "Play")
}

@Test func loungeMetricsStayTheSingleSource() {
    #expect(LoungeFace.buttonCornerRadius == 8)
    #expect(LoungeFace.buttonFontSize == 13)
    #expect(LoungeFace.buttonHorizontalPadding == 14)
    #expect(LoungeFace.buttonVerticalPadding == 7)
    #expect(LoungeFace.panelCornerRadius == 14)
    #expect(KitLoungeKey.defaultValue == false)
    #expect(StripperPrimaryButtonStyle().lounge == false)
    #expect(StripperPrimaryButtonStyle().compact == false)
    #expect(StripperGhostButtonStyle().lounge == false)
}
