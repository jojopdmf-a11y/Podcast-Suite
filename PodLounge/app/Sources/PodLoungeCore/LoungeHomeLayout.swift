import CoreGraphics
import Foundation

/// Four equal home-card cells. Order is TheStrip, TheDecks, TheCut, TheRoof.
///
/// The cells fill `size`. When a cell would be smaller than the floor,
/// `needsScroll` is true and the cells keep that floor so a short window
/// can scroll instead of crushing the cards.
public struct LoungeHomeLayout: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public var x: CGFloat
        public var y: CGFloat
        public var width: CGFloat
        public var height: CGFloat

        public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public static let contentPadding: CGFloat = 12
    /// Kept so older layout math still compiles. The home heading is gone, so this band is 0 and the cards use that height.
    public static let headingBand: CGFloat = 0
    public static let gridSpacing: CGFloat = 10
    public static let minimumCellWidth: CGFloat = 140
    public static let minimumCellHeight: CGFloat = 112

    public var cells: [Cell]
    public var needsScroll: Bool

    public var contentWidth: CGFloat {
        let edge = cells.map { $0.x + $0.width }.max() ?? 0
        return edge + Self.contentPadding
    }

    public var contentHeight: CGFloat {
        let edge = cells.map { $0.y + $0.height }.max() ?? 0
        return edge + Self.contentPadding
    }

    public init(cells: [Cell], needsScroll: Bool) {
        self.cells = cells
        self.needsScroll = needsScroll
    }

    /// Top-left, top-right, bottom-left, bottom-right.
    public static func fitting(_ size: CGSize) -> LoungeHomeLayout {
        let pad = contentPadding
        let gap = gridSpacing
        let innerWidth = max(0, size.width - pad * 2)
        let innerHeight = max(0, size.height - pad * 2 - headingBand)
        var cellWidth = max(0, (innerWidth - gap) / 2)
        var cellHeight = max(0, (innerHeight - gap) / 2)
        let needsScroll = cellWidth + 0.5 < minimumCellWidth || cellHeight + 0.5 < minimumCellHeight
        if needsScroll {
            cellWidth = max(cellWidth, minimumCellWidth)
            cellHeight = max(cellHeight, minimumCellHeight)
        }
        let originX = pad
        let originY = pad + headingBand
        let cells = [
            Cell(x: originX, y: originY, width: cellWidth, height: cellHeight),
            Cell(x: originX + cellWidth + gap, y: originY, width: cellWidth, height: cellHeight),
            Cell(x: originX, y: originY + cellHeight + gap, width: cellWidth, height: cellHeight),
            Cell(x: originX + cellWidth + gap, y: originY + cellHeight + gap, width: cellWidth, height: cellHeight),
        ]
        return LoungeHomeLayout(cells: cells, needsScroll: needsScroll)
    }

    /// Card under a point on the home board. Later cells win if two ever overlap.
    /// A click belongs to that cell only — a picture must not extend the hit shape.
    public func roomIndex(at point: CGPoint) -> Int? {
        for index in cells.indices.reversed() {
            let cell = cells[index]
            let rect = CGRect(x: cell.x, y: cell.y, width: cell.width, height: cell.height)
            if rect.contains(point) { return index }
        }
        return nil
    }
}
