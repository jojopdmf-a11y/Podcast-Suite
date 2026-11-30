import Testing
@testable import PodLoungeCore

@Test func clubPodNamesKeepLoungeAsTheHub() {
    #expect(ClubPodNaming.product == "PodParlor")
    #expect(ClubPodNaming.hubScreenTitle == "Lounge")
    #expect(ClubPodNaming.hubScreenTitle != ClubPodNaming.product)

    #expect(WorkspaceID.stripper.title == "TheStrip")
    #expect(WorkspaceID.fixer.title == "TheDecks")
    #expect(WorkspaceID.trimmer.title == "TheCut")
    #expect(WorkspaceID.limiter.title == "TheRoof")

    for workspace in WorkspaceID.allCases {
        let label = ClubPodNaming.roomLabel(for: workspace)
        #expect(label.quiet == "The")
        #expect(label.joined == label.quiet + label.name)
        #expect(label.joined.contains(" ") == false)
        #expect(workspace.title == label.joined)
        #expect(workspace.title != ClubPodNaming.product)
        #expect(workspace.title != ClubPodNaming.hubScreenTitle)
        #expect(workspace.depotSide == .trailing)
    }

    #expect(WorkspaceID.stripper.depotSide == .trailing)
    #expect(WorkspaceID.fixer.depotSide == .trailing)
    #expect(WorkspaceID.limiter.depotSide == .trailing)

    #expect(WorkspaceID.stripper.screenshotResourceName == "stripper-card")
    #expect(WorkspaceID.fixer.screenshotResourceName == "fixer-card")
    #expect(WorkspaceID.trimmer.screenshotResourceName == "trimmer-card")
    #expect(WorkspaceID.limiter.screenshotResourceName == "limiter-card")
    #expect(LoungeHomeLayout.headingBand == 0)
}
