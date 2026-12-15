import Testing
@testable import PodLounge

@Test func loungeButtonTitleChangesCaseAndKeepsTheWords() {
    #expect(LoungeFace.buttonTitle("SHOW IN FINDER") == "Show in Finder")
    #expect(LoungeFace.buttonTitle("SPLIT INTO TRACKS") == "Split into Tracks")
    #expect(LoungeFace.buttonTitle("ADD SELECTED") == "Add Selected")
    #expect(LoungeFace.buttonTitle("EXPORT TO THEVALET") == "Export to TheValet")
    #expect(LoungeFace.buttonTitle("Add Marker") == "Add Marker")
    #expect(LoungeFace.buttonTitle("SAVE AS") == "Save As")
    #expect(LoungeFace.buttonTitle("PLAY", lounge: false) == "PLAY")
}

@Test func loungeCornerRadiusIsTheSingleSource() {
    #expect(LoungeFace.buttonCornerRadius == 8)
    #expect(LoungeFace.buttonHorizontalPadding == 14)
    #expect(LoungeFace.buttonVerticalPadding == 7)
    #expect(LoungeFace.buttonFontSize == 13)
    #expect(LoungeFace.panelCornerRadius == 14)
}
