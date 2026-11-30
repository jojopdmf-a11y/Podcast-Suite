import CoreGraphics

/// Places a home-card screenshot so the whole picture stays visible.
/// The rect keeps the picture's own width-to-height ratio and sits in the middle of the box.
public enum CardScreenshotFit {
    public static func fittedRect(image: CGSize, in box: CGSize) -> CGRect {
        guard image.width > 1, image.height > 1, box.width > 1, box.height > 1 else {
            return .zero
        }
        let scale = min(box.width / image.width, box.height / image.height)
        let width = image.width * scale
        let height = image.height * scale
        return CGRect(
            x: (box.width - width) / 2,
            y: (box.height - height) / 2,
            width: width,
            height: height
        )
    }
}
