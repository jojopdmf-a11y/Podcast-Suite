import CoreGraphics
import Testing
@testable import PodLoungeCore

@Test func cardArtFitsWholePictureInWideAndNarrowCards() {
    let decks = CGSize(width: 1500, height: 953)
    let strip = CGSize(width: 1500, height: 961)

    // TheValet hidden: the card area is wide and short.
    let wide = CGSize(width: 700, height: 240)
    let wideFit = CardScreenshotFit.fittedRect(image: decks, in: wide)
    expectWholePicture(wideFit, image: decks, in: wide)

    // TheValet open: the card area is narrow.
    let narrow = CGSize(width: 280, height: 360)
    let narrowFit = CardScreenshotFit.fittedRect(image: decks, in: narrow)
    expectWholePicture(narrowFit, image: decks, in: narrow)

    let stripFit = CardScreenshotFit.fittedRect(image: strip, in: narrow)
    expectWholePicture(stripFit, image: strip, in: narrow)
    #expect(abs(stripFit.width / stripFit.height - strip.width / strip.height) < 0.001)

    let matchingHeight = CGFloat(300) * (953 as CGFloat) / 1500
    let matching = CardScreenshotFit.fittedRect(image: decks, in: CGSize(width: 300, height: matchingHeight))
    #expect(abs(matching.width - 300) < 0.5)
    #expect(abs(matching.minX) < 0.5)
    #expect(abs(matching.minY) < 0.5)

    #expect(CardScreenshotFit.fittedRect(image: .zero, in: wide) == .zero)
    #expect(CardScreenshotFit.fittedRect(image: decks, in: .zero) == .zero)
}

private func expectWholePicture(_ fit: CGRect, image: CGSize, in box: CGSize) {
    #expect(fit.width > 1)
    #expect(fit.height > 1)
    #expect(fit.minX >= -0.01)
    #expect(fit.minY >= -0.01)
    #expect(fit.maxX <= box.width + 0.01)
    #expect(fit.maxY <= box.height + 0.01)
    let aspect = image.width / image.height
    #expect(abs(fit.width / fit.height - aspect) < 0.001)
    let touchesWidth = abs(fit.width - box.width) < 0.5
    let touchesHeight = abs(fit.height - box.height) < 0.5
    #expect(touchesWidth || touchesHeight)
}
