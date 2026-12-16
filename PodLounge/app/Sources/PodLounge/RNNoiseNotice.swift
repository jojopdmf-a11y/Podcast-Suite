import AppKit
import Foundation

/// Shown with the other third-party notices. The license text is RNNoise's COPYING.
public enum RNNoiseNotice {
    public static let summary = """
    RNNoise 0.2 reduces noise on mono voice tracks in TheDecks.

    Copyright (c) 2007–2017, 2024 Jean-Marc Valin, and contributors including Mozilla, the Xiph.Org Foundation, and Amazon.

    License: BSD 3-Clause. The full text ships with this app as RNNoise-COPYING.txt.

    RNNoise is compiled into this app. It does not use the network and it does not download a model.
    """

    public static func licenseFileURL() -> URL? {
        if let bundled = Bundle.main.url(forResource: "RNNoise-COPYING", withExtension: "txt") {
            return bundled
        }
        var url = URL(fileURLWithPath: #filePath)
        // RNNoiseNotice.swift → PodLounge → Sources → app → PodLounge → repo
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        let copying = url.appendingPathComponent("ThirdParty/rnnoise/COPYING")
        if FileManager.default.fileExists(atPath: copying.path) {
            return copying
        }
        return nil
    }

    public static func openCopying() {
        guard let url = licenseFileURL() else { return }
        NSWorkspace.shared.open(url)
    }
}
