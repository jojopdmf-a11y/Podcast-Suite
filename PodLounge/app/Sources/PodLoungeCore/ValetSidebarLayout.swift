import CoreGraphics
import Foundation

/// TheValet sidebar: header on top, SELECTED card always fully visible,
/// and the file list either as tall as its rows or scrolling in the leftover height.
public struct ValetSidebarLayout: Equatable, Sendable {
    public static let padding: CGFloat = 16
    public static let stackSpacing: CGFloat = 12
    public static let listSpacing: CGFloat = 6

    public var remainingListHeight: CGFloat
    public var listHeight: CGFloat
    public var listScrolls: Bool

    public init(remainingListHeight: CGFloat, listHeight: CGFloat, listScrolls: Bool) {
        self.remainingListHeight = remainingListHeight
        self.listHeight = listHeight
        self.listScrolls = listScrolls
    }

    /// Space left for the file list after padding, the header, SELECTED, and the gaps around the list.
    public static func remainingListHeight(
        availableHeight: CGFloat,
        headerHeight: CGFloat,
        selectedHeight: CGFloat
    ) -> CGFloat {
        let inner = max(0, availableHeight - padding * 2)
        let reserved = max(0, headerHeight) + max(0, selectedHeight) + stackSpacing * 2
        return max(0, inner - reserved)
    }

    public static func fitting(
        availableHeight: CGFloat,
        headerHeight: CGFloat,
        selectedHeight: CGFloat,
        listContentHeight: CGFloat
    ) -> ValetSidebarLayout {
        let remaining = remainingListHeight(
            availableHeight: availableHeight,
            headerHeight: headerHeight,
            selectedHeight: selectedHeight
        )
        let content = max(0, listContentHeight)
        let scrolls = content > remaining + 0.5
        return ValetSidebarLayout(
            remainingListHeight: remaining,
            listHeight: scrolls ? remaining : content,
            listScrolls: scrolls
        )
    }

    /// Height left for the scrolling rows under the column titles.
    public static func scrollingRowsHeight(
        remainingListHeight: CGFloat,
        columnHeaderHeight: CGFloat
    ) -> CGFloat {
        max(0, remainingListHeight - max(0, columnHeaderHeight) - listSpacing)
    }

    /// Top of SELECTED plus its height, measured from the top of the sidebar.
    public static func selectedBottom(
        headerHeight: CGFloat,
        listHeight: CGFloat,
        selectedHeight: CGFloat
    ) -> CGFloat {
        padding + max(0, headerHeight) + stackSpacing + max(0, listHeight) + stackSpacing + max(0, selectedHeight)
    }
}
