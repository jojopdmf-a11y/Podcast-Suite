import CoreGraphics
import Testing
@testable import PodLoungeCore

@Test func valetListSizesToItsRowsWhenTheyFitAboveSelected() {
    // Ten rows on a tall sidebar. The old "> 8" cap left a gap under the last row.
    let rows: CGFloat = 10 * 32
    let columnHeader: CGFloat = 16
    let list = columnHeader + ValetSidebarLayout.listSpacing + rows
    let layout = ValetSidebarLayout.fitting(
        availableHeight: 760,
        headerHeight: 52,
        selectedHeight: 248,
        listContentHeight: list
    )
    #expect(layout.listScrolls == false)
    #expect(abs(layout.listHeight - list) < 0.01)
    #expect(layout.listHeight < layout.remainingListHeight)
    let selectedBottom = ValetSidebarLayout.selectedBottom(
        headerHeight: 52,
        listHeight: layout.listHeight,
        selectedHeight: 248
    )
    #expect(selectedBottom <= 760 - ValetSidebarLayout.padding + 0.01)
}

@Test func valetListScrollsInTheLeftoverHeightAndKeepsSelectedOnScreen() {
    let rows: CGFloat = 10 * 32
    let columnHeader: CGFloat = 16
    let list = columnHeader + ValetSidebarLayout.listSpacing + rows
    // Short sidebar, plus TheDecks SELECTED card with ADD SELECTED.
    let available: CGFloat = 520
    let header: CGFloat = 52
    let selected: CGFloat = 286
    let layout = ValetSidebarLayout.fitting(
        availableHeight: available,
        headerHeight: header,
        selectedHeight: selected,
        listContentHeight: list
    )
    #expect(layout.listScrolls)
    #expect(abs(layout.listHeight - layout.remainingListHeight) < 0.01)
    #expect(layout.listHeight < list)
    let rowsHeight = ValetSidebarLayout.scrollingRowsHeight(
        remainingListHeight: layout.remainingListHeight,
        columnHeaderHeight: columnHeader
    )
    #expect(rowsHeight > 0)
    #expect(rowsHeight < rows)
    let selectedBottom = ValetSidebarLayout.selectedBottom(
        headerHeight: header,
        listHeight: layout.listHeight,
        selectedHeight: selected
    )
    #expect(selectedBottom <= available - ValetSidebarLayout.padding + 0.01)
}

@Test func valetSelectedStaysOnScreenWhenTheHealthWarningMakesTheCardTaller() {
    let available: CGFloat = 480
    let header: CGFloat = 88
    let selected: CGFloat = 318
    let list: CGFloat = 420
    let layout = ValetSidebarLayout.fitting(
        availableHeight: available,
        headerHeight: header,
        selectedHeight: selected,
        listContentHeight: list
    )
    #expect(layout.listScrolls)
    let selectedBottom = ValetSidebarLayout.selectedBottom(
        headerHeight: header,
        listHeight: layout.listHeight,
        selectedHeight: selected
    )
    #expect(selectedBottom <= available - ValetSidebarLayout.padding + 0.01)
    #expect(layout.remainingListHeight == ValetSidebarLayout.remainingListHeight(
        availableHeight: available,
        headerHeight: header,
        selectedHeight: selected
    ))
}

@Test func valetRemainingListHeightNeverGoesNegative() {
    #expect(ValetSidebarLayout.remainingListHeight(
        availableHeight: 40,
        headerHeight: 80,
        selectedHeight: 200
    ) == 0)
    let layout = ValetSidebarLayout.fitting(
        availableHeight: 40,
        headerHeight: 80,
        selectedHeight: 200,
        listContentHeight: 300
    )
    #expect(layout.listScrolls)
    #expect(layout.listHeight == 0)
}
