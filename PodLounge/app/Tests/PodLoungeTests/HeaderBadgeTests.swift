import AppKit
import SwiftUI
import Testing
@testable import PodLounge

@Test @MainActor func headerBadgeLoadsTheIconAndStaysThirtyTwoPoints() throws {
    #expect(PodParlorBadge.side == 32)
    #expect(PodParlorBadge.resourceName == "PodParlorBadge")

    let image = try #require(PodParlorBadge.image)
    let tiff = try #require(image.tiffRepresentation)
    let source = try #require(NSBitmapImageRep(data: tiff))
    #expect(source.pixelsWide >= 512)
    #expect(source.pixelsHigh >= 512)
    // The crop is the tile. A full icon-grid PNG would still be transparent
    // a few percent in from the edge, where this tile is already solid.
    let insetX = max(2, source.pixelsWide / 50)
    let insetY = max(2, source.pixelsHigh / 50)
    #expect(alpha(source, x: 0, y: 0) < 0.2)
    #expect(alpha(source, x: source.pixelsWide / 2, y: insetY) > 0.85)
    #expect(alpha(source, x: insetX, y: source.pixelsHigh / 2) > 0.85)
    #expect(alpha(source, x: source.pixelsWide - 1 - insetX, y: source.pixelsHigh / 2) > 0.85)
    #expect(alpha(source, x: source.pixelsWide / 2, y: source.pixelsHigh - 1 - insetY) > 0.85)

    let renderer = ImageRenderer(content: PodParlorHeaderBadge())
    renderer.scale = 2
    let rendered = try #require(renderer.cgImage)
    #expect(rendered.width == 64)
    #expect(rendered.height == 64)

    let badge = NSBitmapImageRep(cgImage: rendered)
    let stats = colorStats(badge, step: 1)
    let pixels = badge.pixelsWide * badge.pixelsHigh
    #expect(stats.opaque > pixels * 8 / 10)
    #expect(stats.minX <= 2)
    #expect(stats.minY <= 2)
    #expect(stats.maxX >= badge.pixelsWide - 3)
    #expect(stats.maxY >= badge.pixelsHigh - 3)
    #expect(stats.dark > 80)
    #expect(stats.cyan > 12)
    #expect(stats.lime > 12)

    try writeBadgePreviewIfRequested()
}

/// Draws the real header brand when PODPARLOR_BADGE_PREVIEW is a file path.
/// The suite itself does not write that file.
@MainActor
private func writeBadgePreviewIfRequested() throws {
    guard let path = ProcessInfo.processInfo.environment["PODPARLOR_BADGE_PREVIEW"],
          path.isEmpty == false
    else { return }
    let brand = PodParlorHeaderBrand()
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(LoungeTheme.backgroundRaised)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    let renderer = ImageRenderer(content: brand)
    renderer.scale = 3
    renderer.isOpaque = true
    let cg = try #require(renderer.cgImage)
    let rep = NSBitmapImageRep(cgImage: cg)
    let data = try #require(rep.representation(using: .png, properties: [:]))
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try data.write(to: url)
}

private struct BadgeColorStats {
    var dark = 0
    var cyan = 0
    var lime = 0
    var opaque = 0
    var minX = Int.max
    var minY = Int.max
    var maxX = 0
    var maxY = 0
}

private func colorStats(_ rep: NSBitmapImageRep, step: Int) -> BadgeColorStats {
    var stats = BadgeColorStats()
    var y = 0
    while y < rep.pixelsHigh {
        var x = 0
        while x < rep.pixelsWide {
            if let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent >= 0.15 {
                stats.opaque += 1
                stats.minX = min(stats.minX, x)
                stats.minY = min(stats.minY, y)
                stats.maxX = max(stats.maxX, x)
                stats.maxY = max(stats.maxY, y)
                let r = color.redComponent
                let g = color.greenComponent
                let b = color.blueComponent
                if r < 0.22, g < 0.22, b < 0.22 {
                    stats.dark += 1
                } else if g > 0.45, b > 0.45, r < 0.55, (g + b) > r * 2.2 {
                    stats.cyan += 1
                } else if g > 0.45, b < 0.55, g > b + 0.15 {
                    stats.lime += 1
                }
            }
            x += step
        }
        y += step
    }
    return stats
}

private func alpha(_ rep: NSBitmapImageRep, x: Int, y: Int) -> CGFloat {
    rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.alphaComponent ?? 0
}
