import Testing
@testable import LilLevelerKit

@Test func finderDropOnTheRoofIsLoungeOnly() {
    #expect(LevelerFinderDropPolicy.isActive(mode: .application, hasHandler: true) == false)
    #expect(LevelerFinderDropPolicy.isActive(mode: .application, hasHandler: false) == false)
    #expect(LevelerFinderDropPolicy.isActive(mode: .lounge, hasHandler: false) == false)
    #expect(LevelerFinderDropPolicy.isActive(mode: .lounge, hasHandler: true))
    #expect(AudioFileIO.importExtensions.contains("wav"))
    #expect(AudioFileIO.importExtensions.contains("txt") == false)
}
