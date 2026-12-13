import Testing
@testable import PodProducerKit

@Test @MainActor func spacebarWhileRecordingStopsAndStaysStopped() {
    let session = MixerSession()
    session.isRecording = true
    session.isRecordStandby = true
    session.isPlaying = true
    var reentered = false
    session.onRecordingFlagChanged = { recording in
        guard recording == false, reentered == false else { return }
        reentered = true
        session.loungeTransportSpacebar()
    }
    session.loungeTransportSpacebar()
    #expect(reentered)
    #expect(session.isRecording == false)
    #expect(session.isPlaying == false)
    #expect(session.isRecordStandby == false)
    #expect(session.status.hasPrefix("Recorded in this window"))
    #expect(session.status.hasPrefix("Playing") == false)
}

@Test @MainActor func spacebarWhileStandbyLeavesStandbyStopped() {
    let session = MixerSession()
    session.isRecordStandby = true
    session.isPlaying = true
    session.loungeTransportSpacebar()
    #expect(session.isRecording == false)
    #expect(session.isRecordStandby == false)
    #expect(session.isPlaying == false)
    #expect(session.status != "Playing…")
}

@Test @MainActor func loungePlayAsksToStopDepotPreviewAndPauseDoesNot() {
    let session = MixerSession()
    var starts = 0
    session.onLoungePlaybackWillStart = { starts += 1 }
    session.loungeTransportToggle()
    #expect(starts == 1)
    #expect(session.isPlaying == false)

    session.isPlaying = true
    session.loungeTransportToggle()
    #expect(starts == 1)
    #expect(session.isPlaying == false)
}

@Test @MainActor func loungeModelForwardsPlaybackWillStart() {
    let model = ProducerLoungeModel()
    var starts = 0
    model.onPlaybackWillStart = { starts += 1 }
    model.session.loungeTransportToggle()
    #expect(starts == 1)
}

@Test func playRecordsTheStartAndPauseKeepsThePlayhead() {
    var model = LoungeTransportModel()
    model.seek(to: 12)
    model.play()
    #expect(model.isPlaying)
    #expect(model.playhead == 12)
    #expect(model.playStartTime == 12)

    model.playhead = 20
    model.pause()
    #expect(model.isPlaying == false)
    #expect(model.playhead == 20)
    #expect(model.playStartTime == 12)
}

@Test func stopReturnsToTheStartThenToZero() {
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

@Test func stopWhilePausedReturnsToTheStartThenToZero() {
    var model = LoungeTransportModel()
    model.seek(to: 8)
    model.play()
    model.playhead = 15
    model.pause()
    model.stop()
    #expect(model.playhead == 8)
    #expect(model.isPlaying == false)
    model.stop()
    #expect(model.playhead == 0)
}

@Test func backToStartSetsZeroAndKeepsPlaying() {
    var stopped = LoungeTransportModel(playhead: 4, isPlaying: false, playStartTime: 4)
    stopped.backToStart()
    #expect(stopped.playhead == 0)
    #expect(stopped.isPlaying == false)
    #expect(stopped.playStartTime == 4)

    var playing = LoungeTransportModel()
    playing.seek(to: 5)
    playing.play()
    playing.playhead = 9
    playing.backToStart()
    #expect(playing.playhead == 0)
    #expect(playing.playStartTime == 0)
    #expect(playing.isPlaying)
}

@Test func seekWhilePlayingDoesNotChangeTheStartAndResumeRerecordsIt() {
    var model = LoungeTransportModel()
    model.seek(to: 3)
    model.play()
    model.seek(to: 11)
    #expect(model.playStartTime == 3)
    #expect(model.playhead == 11)
    #expect(model.isPlaying)

    model.pause()
    model.play()
    #expect(model.playStartTime == 11)
    #expect(model.playhead == 11)
    #expect(model.isPlaying)
}

@Test func clockFormatsMinutesHoursAndRejectsNonsense() {
    #expect(LoungeTransportClock.format(0) == "0:00")
    #expect(LoungeTransportClock.format(59) == "0:59")
    #expect(LoungeTransportClock.format(59 * 60 + 59) == "59:59")
    #expect(LoungeTransportClock.format(3600) == "1:00:00")
    #expect(LoungeTransportClock.format(3600 + 5 * 60 + 9) == "1:05:09")
    #expect(LoungeTransportClock.format(2 * 3600) == "2:00:00")
    #expect(LoungeTransportClock.format(-4) == "0:00")
    #expect(LoungeTransportClock.format(.nan) == "0:00")
    #expect(LoungeTransportClock.format(.infinity) == "0:00")
}

@Test func clockFormatsTenthsOnThePlayhead() {
    #expect(LoungeTransportClock.formatTenths(0) == "0:00.0")
    #expect(LoungeTransportClock.formatTenths(59) == "0:59.0")
    #expect(LoungeTransportClock.formatTenths(59 * 60 + 59) == "59:59.0")
    #expect(LoungeTransportClock.formatTenths(3600) == "1:00:00.0")
    #expect(LoungeTransportClock.formatTenths(3600 + 5 * 60 + 9.4) == "1:05:09.4")
    #expect(LoungeTransportClock.formatTenths(2 * 3600) == "2:00:00.0")
    #expect(LoungeTransportClock.formatTenths(-2) == "0:00.0")
    #expect(LoungeTransportClock.formatTenths(.nan) == "0:00.0")
    #expect(LoungeTransportClock.pair(current: 65.2, total: 125, tenthsOnCurrent: true) == "1:05.2 / 2:05")
    #expect(LoungeTransportClock.pair(current: 3909, total: 7200, tenthsOnCurrent: false) == "1:05:09 / 2:00:00")
}
