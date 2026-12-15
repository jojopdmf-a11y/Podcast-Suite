import SwiftUI

/// One source for the Lounge button and panel metrics.
enum LoungeFace {
    static let buttonCornerRadius: CGFloat = 8
    static let buttonHorizontalPadding: CGFloat = 14
    static let buttonVerticalPadding: CGFloat = 7
    static let buttonFontSize: CGFloat = 13
    static let panelCornerRadius: CGFloat = 14

    static func buttonTitle(_ raw: String, lounge: Bool) -> String {
        lounge ? buttonTitle(raw) : raw
    }

    /// Title Case for an uppercase button label. Mixed-case labels are left as written.
    static func buttonTitle(_ raw: String) -> String {
        if raw.contains(where: \.isLowercase) { return raw }
        let words = raw.split(separator: " ", omittingEmptySubsequences: false)
        return words.enumerated().map { index, word in
            titleWord(String(word), isEdge: index == 0 || index == words.count - 1)
        }.joined(separator: " ")
    }

    private static let smallWords: Set<String> = [
        "a", "an", "the", "and", "but", "or", "nor", "for", "in", "of", "on", "to", "at", "by", "as", "into", "vs",
    ]
    private static let keepUpper: Set<String> = [
        "lgpl", "lame", "mp3", "m4a", "wav", "aiff", "aac", "caf", "flac", "lufs", "dsp", "eq", "fx", "sfx", "gb", "hz",
    ]
    private static let brands: [String: String] = [
        "thevalet": "TheValet",
        "thestrip": "TheStrip",
        "thedecks": "TheDecks",
        "theroof": "TheRoof",
        "thecut": "TheCut",
    ]

    private static func titleWord(_ token: String, isEdge: Bool) -> String {
        let (core, suffix) = splitSuffix(token)
        if core.isEmpty { return token }
        if core.contains("-") {
            let parts = core.split(separator: "-", omittingEmptySubsequences: false)
            let joined = parts.enumerated().map { index, part in
                titlePiece(String(part), isEdge: isEdge && (index == 0 || index == parts.count - 1))
            }.joined(separator: "-")
            return joined + suffix
        }
        return titlePiece(core, isEdge: isEdge) + suffix
    }

    private static func splitSuffix(_ token: String) -> (String, String) {
        if token.hasSuffix("…") {
            return (String(token.dropLast()), "…")
        }
        if token.hasSuffix("...") {
            return (String(token.dropLast(3)), "...")
        }
        return (token, "")
    }

    private static func titlePiece(_ piece: String, isEdge: Bool) -> String {
        let key = piece.lowercased()
        if let brand = brands[key] { return brand }
        if keepUpper.contains(key) { return piece.uppercased() }
        if isEdge == false, smallWords.contains(key) { return key }
        guard let first = key.first else { return piece }
        return first.uppercased() + key.dropFirst()
    }
}
