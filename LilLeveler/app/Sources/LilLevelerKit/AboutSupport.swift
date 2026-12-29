import AppKit
import SwiftUI

/// Shared publisher identity for the CougarCalc podcast tools suite.
enum CougarCalcBrand {
    static let company = "CougarCalc"
    static let suiteName = "ClubPod"

    /// On-screen suite line. Standalone keeps `suiteName`. Lounge passes its own.
    static func partOfLine(suiteName: String = CougarCalcBrand.suiteName) -> String {
        "Part of \(suiteName)"
    }
    /// Website, privacy, and terms pages on podparlor.com.
    static let websiteURL = URL(string: "https://podparlor.com")!
    static let privacyURL = URL(string: "https://podparlor.com/privacy")!
    static let termsURL = URL(string: "https://podparlor.com/terms")!
    static let supportEmail = "hello@cougarcalc.com"
    static let copyrightYear = 2026

    static var copyrightLine: String {
        "© \(copyrightYear) \(company)"
    }

    static var supportMailto: URL {
        URL(string: "mailto:\(supportEmail)?subject=\(company)%20Support")!
    }

    /// Marketing version from Info.plist (CFBundleShortVersionString).
    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    /// Build number from Info.plist (CFBundleVersion).
    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    static var versionLabel: String {
        "Version \(shortVersion) (\(buildNumber))"
    }
}

struct AboutSupportPanel: View {
    var appName: String
    var tagline: String
    var accent: Color
    var suiteName: String = CougarCalcBrand.suiteName
    /// Title Case on the link buttons. The system bordered style stays.
    var loungeLabels: Bool = false
    var onShowNotices: () -> Void = {}

    private var badgeLetter: String {
        if appName.hasPrefix("The"), appName.count > 3 {
            let index = appName.index(appName.startIndex, offsetBy: 3)
            return String(appName[index])
        }
        return String(appName.prefix(1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accent.opacity(0.2))
                    .frame(width: 56, height: 56)
                    .overlay(
                        Text(badgeLetter)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(appName)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.88, green: 0.94, blue: 0.96))
                    Text(tagline)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color(red: 0.55, green: 0.68, blue: 0.72))
                    Text(CougarCalcBrand.versionLabel)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                }
                Spacer(minLength: 0)
            }

            Divider().overlay(accent.opacity(0.25))

            VStack(alignment: .leading, spacing: 6) {
                Text(CougarCalcBrand.partOfLine(suiteName: suiteName))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.88, green: 0.94, blue: 0.96))
                Text(CougarCalcBrand.copyrightLine)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color(red: 0.55, green: 0.68, blue: 0.72))
                Text("macOS 14+ · Offline processing · No account required")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color(red: 0.55, green: 0.68, blue: 0.72))
            }

            HStack(spacing: 10) {
                Button(LoungeFace.buttonTitle("EMAIL SUPPORT", lounge: loungeLabels)) {
                    NSWorkspace.shared.open(CougarCalcBrand.supportMailto)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)

                Button(LoungeFace.buttonTitle("WEBSITE", lounge: loungeLabels)) {
                    NSWorkspace.shared.open(CougarCalcBrand.websiteURL)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Button(LoungeFace.buttonTitle("PRIVACY", lounge: loungeLabels)) {
                    NSWorkspace.shared.open(CougarCalcBrand.privacyURL)
                }
                .buttonStyle(.bordered)

                Button(LoungeFace.buttonTitle("TERMS", lounge: loungeLabels)) {
                    NSWorkspace.shared.open(CougarCalcBrand.termsURL)
                }
                .buttonStyle(.bordered)
            }

            Button(LoungeFace.buttonTitle("THIRD-PARTY NOTICES", lounge: loungeLabels)) {
                onShowNotices()
            }
            .buttonStyle(.bordered)

            Text(CougarCalcBrand.supportEmail)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(accent.opacity(0.85))
                .textSelection(.enabled)
        }
        .padding(20)
        .frame(maxWidth: 400)
    }
}
