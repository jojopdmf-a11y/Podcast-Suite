import Testing
@testable import LilLevelerKit

@Test func loungeButtonTitleChangesCaseAndKeepsTheWords() {
    #expect(LoungeFace.buttonTitle("ABOUT") == "About")
    #expect(LoungeFace.buttonTitle("RE-LEVEL") == "Re-Level")
    #expect(LoungeFace.buttonTitle("SAVE PRESET") == "Save Preset")
    #expect(LoungeFace.buttonTitle("WORKING…") == "Working…")
    #expect(LoungeFace.buttonTitle("EXPORT LEVELED…") == "Export Leveled…")
    #expect(LoungeFace.buttonTitle("SHOW LGPL TEXT") == "Show LGPL Text")
    #expect(LoungeFace.buttonTitle("LAME WEBSITE") == "LAME Website")
    #expect(LoungeFace.buttonTitle("THIRD-PARTY NOTICES") == "Third-Party Notices")
    #expect(LoungeFace.buttonTitle("Export to TheValet") == "Export to TheValet")
    #expect(LoungeFace.buttonTitle("CLOSE", lounge: false) == "CLOSE")
    #expect(LoungeFace.buttonTitle("CLOSE", lounge: true) == "Close")
}

@Test func loungeButtonStyleDefaultsOff() {
    #expect(LoungeFace.buttonCornerRadius == 8)
    #expect(LoungeFace.buttonFontSize == 13)
    #expect(LoungeFace.panelCornerRadius == 14)
    #expect(KitLoungeKey.defaultValue == false)
    #expect(LevelerPrimaryButtonStyle().lounge == false)
    #expect(LevelerGhostButtonStyle().lounge == false)
}
