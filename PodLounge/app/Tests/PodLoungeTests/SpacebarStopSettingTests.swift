import Foundation
import Testing
@testable import PodLounge

private func privateSpacebarDefaults() -> (suite: String, defaults: UserDefaults) {
    let suite = "podparlor.spacebar-test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (suite, defaults)
}

private func deleteSpacebarDefaults(_ suite: String, _ defaults: UserDefaults) {
    defaults.removePersistentDomain(forName: suite)
    // Push the deletion before the process exits, or the cache writes the suite back.
    defaults.synchronize()
    let plist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/\(suite).plist")
    try? FileManager.default.removeItem(at: plist)
}

@Test func missingAndUnknownSpacebarValuesReturnToStart() {
    let (suite, defaults) = privateSpacebarDefaults()
    defer { deleteSpacebarDefaults(suite, defaults) }
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .returnToStart)
    defaults.set("sideways", forKey: LoungeSpacebarStopSetting.defaultsKey)
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .returnToStart)
}

@Test func spacebarSettingSwitchesToStayInPlaceAndBack() {
    let (suite, defaults) = privateSpacebarDefaults()
    defer { deleteSpacebarDefaults(suite, defaults) }
    LoungeSpacebarStopSetting.apply(.stayInPlace, to: defaults)
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .stayInPlace)
    #expect(defaults.string(forKey: LoungeSpacebarStopSetting.defaultsKey) == "stayInPlace")
    LoungeSpacebarStopSetting.apply(.returnToStart, to: defaults)
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .returnToStart)
    #expect(defaults.string(forKey: LoungeSpacebarStopSetting.defaultsKey) == "returnToStart")
}

@Test func settingsOpenReadsWithoutWritingAndChoosingStayWritesTheKey() {
    let (suite, defaults) = privateSpacebarDefaults()
    defer { deleteSpacebarDefaults(suite, defaults) }
    var selection = LoungeSpacebarStopSetting.read(from: defaults)
    #expect(selection == .returnToStart)
    selection = LoungeSpacebarStopSetting.read(from: defaults)
    #expect(defaults.object(forKey: LoungeSpacebarStopSetting.defaultsKey) == nil)
    let newValue = LoungeSpacebarStopBehavior.stayInPlace
    selection = newValue
    LoungeSpacebarStopSetting.apply(newValue, to: defaults)
    #expect(selection == .stayInPlace)
    #expect(defaults.string(forKey: LoungeSpacebarStopSetting.defaultsKey) == "stayInPlace")
    LoungeSpacebarStopSetting.apply(.returnToStart, to: defaults)
    #expect(selection == .stayInPlace)
    selection = .returnToStart
    #expect(defaults.string(forKey: LoungeSpacebarStopSetting.defaultsKey) == "returnToStart")
}

@Test func spacebarPreferenceKeyIsTheSharedStandardKey() {
    #expect(LoungeSpacebarStopSetting.defaultsKey == "podparlor.spacebarStopBehavior")
}

@Test func readingTheSpacebarDefaultDoesNotCreateTheKey() {
    let (suite, defaults) = privateSpacebarDefaults()
    defer { deleteSpacebarDefaults(suite, defaults) }
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .returnToStart)
    #expect(LoungeSpacebarStopSetting.read(from: defaults) == .returnToStart)
    LoungeSpacebarStopSetting.apply(.returnToStart, to: defaults)
    #expect(defaults.object(forKey: LoungeSpacebarStopSetting.defaultsKey) == nil)
}

@Test func spacebarWhilePlayingReturnsToTheStart() {
    var model = LoungeTransportModel()
    model.seek(to: 10)
    model.play()
    model.playhead = 25
    model.spacebar(stopBehavior: .returnToStart)
    #expect(model.isPlaying == false)
    #expect(model.playhead == 10)
    #expect(model.playStartTime == 10)

    model.spacebar(stopBehavior: .returnToStart)
    #expect(model.isPlaying)
    #expect(model.playhead == 10)
    #expect(model.playStartTime == 10)
}

@Test func spacebarWhilePlayingCanStayInPlace() {
    var model = LoungeTransportModel()
    model.seek(to: 10)
    model.play()
    model.playhead = 25
    model.spacebar(stopBehavior: .stayInPlace)
    #expect(model.isPlaying == false)
    #expect(model.playhead == 25)
    #expect(model.playStartTime == 10)

    model.spacebar(stopBehavior: .stayInPlace)
    #expect(model.isPlaying)
    #expect(model.playhead == 25)
    #expect(model.playStartTime == 25)
}

@Test func spacebarWhileStoppedStartsAndRecordsThePlayhead() {
    var fromReturn = LoungeTransportModel(playhead: 14, isPlaying: false, playStartTime: 4)
    fromReturn.spacebar(stopBehavior: .returnToStart)
    #expect(fromReturn.isPlaying)
    #expect(fromReturn.playhead == 14)
    #expect(fromReturn.playStartTime == 14)

    var fromStay = LoungeTransportModel(playhead: 9, isPlaying: false, playStartTime: 2)
    fromStay.spacebar(stopBehavior: .stayInPlace)
    #expect(fromStay.isPlaying)
    #expect(fromStay.playhead == 9)
    #expect(fromStay.playStartTime == 9)
}

@Test func playButtonStaysInPlaceWhateverTheSpacebarSetting() {
    var paused = LoungeTransportModel()
    paused.seek(to: 6)
    paused.play()
    paused.playhead = 18
    paused.togglePlayPause()
    #expect(paused.isPlaying == false)
    #expect(paused.playhead == 18)
    #expect(paused.playStartTime == 6)

    var resumed = paused
    resumed.togglePlayPause()
    #expect(resumed.isPlaying)
    #expect(resumed.playhead == 18)
    #expect(resumed.playStartTime == 18)

    var returned = LoungeTransportModel()
    returned.seek(to: 6)
    returned.play()
    returned.playhead = 18
    returned.spacebar(stopBehavior: .returnToStart)
    #expect(returned.isPlaying == false)
    #expect(returned.playhead == 6)

    var stayed = LoungeTransportModel()
    stayed.seek(to: 6)
    stayed.play()
    stayed.playhead = 18
    stayed.togglePlayPause()
    #expect(stayed.playhead == 18)
    #expect(stayed.isPlaying == false)
}

@Test func squareButtonStillReturnsThenGoesToZero() {
    var model = LoungeTransportModel()
    model.seek(to: 10)
    model.play()
    model.playhead = 25
    model.stop()
    #expect(model.isPlaying == false)
    #expect(model.playhead == 10)
    #expect(model.playStartTime == 10)
    model.stop()
    #expect(model.playhead == 0)
    #expect(model.isPlaying == false)
}
