import SwiftUI

/// Lounge face metrics. Standalone styles stay on their own numbers while `lounge` is false.
enum LoungeFace {
    static let buttonCornerRadius: CGFloat = 8
    static let buttonHorizontalPadding: CGFloat = 14
    static let buttonVerticalPadding: CGFloat = 7
    static let buttonFontSize: CGFloat = 13
    static let panelCornerRadius: CGFloat = 14

    /// Same fill and accent as the Lounge panel.
    static let panelFill = Color(red: 0.055, green: 0.095, blue: 0.125)
    static let accent = Color(red: 0.18, green: 0.90, blue: 0.93)
    static var panelStroke: Color { accent.opacity(0.55) }
    static var selectionStroke: Color { accent.opacity(0.7) }
    static var selectionFill: Color { accent.opacity(0.12) }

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

struct KitLoungeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var kitLounge: Bool {
        get { self[KitLoungeKey.self] }
        set { self[KitLoungeKey.self] = newValue }
    }
}

/// TheCut's thin progress capsule: 72 by 3 points, plus the percent.
struct LoungeThinBar: View {
    var fraction: Double
    var percent: String
    var label: Color

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(LoungeFace.accent.opacity(0.18))
                .frame(width: 72, height: 3)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LoungeFace.accent)
                        .frame(width: max(3, 72 * CGFloat(min(1, max(0, fraction)))))
                }
            Text(percent)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(label)
                .monospacedDigit()
        }
    }
}
