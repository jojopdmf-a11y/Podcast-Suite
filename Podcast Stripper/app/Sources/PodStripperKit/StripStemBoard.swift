import AVFoundation
import SwiftUI

enum StripStemLayout {
    /// Thin source strip. The lanes share whatever height the drop zone was given.
    static let sourceRowHeight: CGFloat = 22
    /// A lane stays at least this tall. The panel's minimum is built from it.
    static let minimumLaneHeight: CGFloat = 28
    /// Vertical padding around the board inside the drop zone.
    static let verticalInset: CGFloat = 12

    /// Shortest lounge panel that can show a thin source row and one readable lane per stem.
    static func minimumPanelHeight(laneCount: Int) -> CGFloat {
        let count = CGFloat(max(laneCount, 1))
        return verticalInset + sourceRowHeight + count * minimumLaneHeight
    }

    /// Source stays thin. Lanes split the rest evenly and the pieces add up to `innerHeight`.
    static func rowHeights(innerHeight: CGFloat, laneCount: Int, showsSource: Bool) -> (source: CGFloat, lane: CGFloat) {
        let inner = max(0, innerHeight)
        guard laneCount > 0 else { return (inner, 0) }
        let source = showsSource ? min(sourceRowHeight, inner) : 0
        let lane = (inner - source) / CGFloat(laneCount)
        return (source, lane)
    }
}

enum StripPlayhead {
    static func fraction(time: Double, duration: Double) -> Double {
        guard duration > 0, time.isFinite else { return 0 }
        return min(1, max(0, time / duration))
    }

    static func time(atX x: CGFloat, waveformOrigin: CGFloat, waveformWidth: CGFloat, duration: Double) -> Double? {
        guard duration > 0, waveformWidth > 1, x.isFinite else { return nil }
        let fraction = min(1, max(0, (x - waveformOrigin) / waveformWidth))
        return Double(fraction) * duration
    }
}

struct StripWaveformPeaks: Equatable, Sendable {
    var duration: Double
    var peaks: [Float]
}

enum StripWaveformPeaksLoader {
    /// Reads the file in chunks and keeps one peak per bucket. Safe to call off the main thread.
    static func load(url: URL, buckets: Int = 400) -> StripWaveformPeaks {
        guard let file = try? AVAudioFile(forReading: url) else {
            return StripWaveformPeaks(duration: 0, peaks: [])
        }
        let total = Int(file.length)
        let rate = file.processingFormat.sampleRate
        guard total > 0, rate > 0 else {
            return StripWaveformPeaks(duration: 0, peaks: [])
        }
        let framesPer = max(1, total / max(1, buckets))
        let count = (total + framesPer - 1) / framesPer
        var peaks = [Float](repeating: 0, count: count)
        let chunk = AVAudioFrameCount(16_384)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else {
            return StripWaveformPeaks(duration: Double(total) / rate, peaks: peaks)
        }
        let channels = Int(file.processingFormat.channelCount)
        var frameIndex = 0
        while file.framePosition < file.length {
            buffer.frameLength = 0
            let want = AVAudioFrameCount(min(Int(chunk), Int(file.length - file.framePosition)))
            do {
                try file.read(into: buffer, frameCount: want)
            } catch {
                break
            }
            let frames = Int(buffer.frameLength)
            if let floats = buffer.floatChannelData {
                for frame in 0 ..< frames {
                    var peak: Float = 0
                    for channel in 0 ..< channels {
                        peak = max(peak, abs(floats[channel][frame]))
                    }
                    let bucket = min(count - 1, (frameIndex + frame) / framesPer)
                    if peak > peaks[bucket] {
                        peaks[bucket] = peak
                    }
                }
            }
            frameIndex += frames
        }
        let loudest = peaks.max() ?? 0
        if loudest > 0.000_1 {
            for index in peaks.indices {
                peaks[index] /= loudest
            }
        }
        return StripWaveformPeaks(duration: Double(total) / rate, peaks: peaks)
    }
}

final class StripWaveformCache: @unchecked Sendable {
    static let shared = StripWaveformCache()
    private let lock = NSLock()
    private var values: [String: StripWaveformPeaks] = [:]

    func peaks(for url: URL) -> StripWaveformPeaks {
        let key = Self.cacheKey(url)
        lock.lock()
        if let cached = values[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let loaded = StripWaveformPeaksLoader.load(url: url)
        lock.lock()
        values[key] = loaded
        lock.unlock()
        return loaded
    }

    private static func cacheKey(_ url: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize ?? 0
        let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(path)|\(size)|\(modified)"
    }
}

struct StripStemLane: Identifiable, Equatable {
    var id: String
    var url: URL
    var name: String
    var role: String
}

/// Source strip plus one equal-height lane per stem. Lounge only.
struct StripStemBoard: View {
    var sourceURL: URL?
    var sourceTitle: String
    var lanes: [StripStemLane]
    var playhead: Double
    var epoch: Int
    var isPreviewing: (URL) -> Bool
    var onToggle: (URL) -> Void
    var onSeek: (Double) -> Void

    @State private var loaded: [String: StripWaveformPeaks] = [:]

    private let buttonWidth: CGFloat = 22
    private let nameWidth: CGFloat = 96
    private let lengthWidth: CGFloat = 40

    var body: some View {
        let urls = loadURLs
        GeometryReader { geo in
            let rows = StripStemLayout.rowHeights(
                innerHeight: geo.size.height,
                laneCount: lanes.count,
                showsSource: sourceURL != nil
            )
            let sourceHeight = rows.source
            let laneHeight = rows.lane
            let timeline = timelineDuration
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    if let sourceURL {
                        playButton(
                            url: sourceURL,
                            color: StripperTheme.textSecondary,
                            height: sourceHeight,
                            identifier: "stripper.preview.source"
                        )
                    }
                    ForEach(Array(lanes.enumerated()), id: \.element.id) { index, lane in
                        playButton(
                            url: lane.url,
                            color: Self.color(role: lane.role, index: index),
                            height: laneHeight,
                            identifier: "stripper.preview.lane.\(index)"
                        )
                    }
                }
                .frame(width: buttonWidth)

                GeometryReader { waveGeo in
                    let nameAndWave = max(1, waveGeo.size.width - lengthWidth - 6)
                    let waveWidth = max(1, nameAndWave - nameWidth - 6)
                    let waveOrigin = nameWidth + 6
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            if sourceURL != nil {
                                labelRow(
                                    name: sourceTitle,
                                    peaks: loaded[sourceURL?.path ?? ""]?.peaks ?? [],
                                    color: StripperTheme.textSecondary.opacity(0.55),
                                    faded: true,
                                    height: sourceHeight,
                                    clock: Self.clock(loaded[sourceURL?.path ?? ""]?.duration ?? 0),
                                    nameIdentifier: "stripper.input"
                                )
                            }
                            ForEach(Array(lanes.enumerated()), id: \.element.id) { index, lane in
                                labelRow(
                                    name: lane.name,
                                    peaks: loaded[lane.url.path]?.peaks ?? [],
                                    color: Self.color(role: lane.role, index: index),
                                    faded: false,
                                    height: laneHeight,
                                    clock: Self.clock(loaded[lane.url.path]?.duration ?? 0),
                                    nameIdentifier: nil
                                )
                            }
                        }
                        Rectangle()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 1.5, height: waveGeo.size.height)
                            .offset(x: waveOrigin + waveWidth * StripPlayhead.fraction(time: playhead, duration: timeline))
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard let time = StripPlayhead.time(
                                    atX: value.location.x,
                                    waveformOrigin: waveOrigin,
                                    waveformWidth: waveWidth,
                                    duration: timeline
                                ) else { return }
                                onSeek(time)
                            }
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stripper.waveforms")
        .task(id: urls.map(\.path).joined(separator: "\n")) {
            let pending = urls
            let fresh = await Task.detached(priority: .userInitiated) {
                pending.map { url in
                    (url.path, StripWaveformCache.shared.peaks(for: url))
                }
            }.value
            var next: [String: StripWaveformPeaks] = [:]
            for (path, peaks) in fresh {
                next[path] = peaks
            }
            loaded = next
        }
    }

    private var loadURLs: [URL] {
        var urls: [URL] = []
        if let sourceURL { urls.append(sourceURL) }
        urls.append(contentsOf: lanes.map(\.url))
        return urls
    }

    private var timelineDuration: Double {
        if let sourceURL, let duration = loaded[sourceURL.path]?.duration, duration > 0 {
            return duration
        }
        return loaded.values.map(\.duration).max() ?? 0
    }

    private func playButton(url: URL, color: Color, height: CGFloat, identifier: String) -> some View {
        let playing = epoch >= 0 && isPreviewing(url)
        return Button {
            onToggle(url)
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(color)
                .frame(width: buttonWidth, height: min(buttonWidth, height))
        }
        .buttonStyle(.plain)
        .frame(height: height)
        .help(playing ? "Pause" : "Play this file")
        .accessibilityLabel(playing ? "Pause" : "Play")
        .accessibilityIdentifier(identifier)
    }

    private func labelRow(
        name: String,
        peaks: [Float],
        color: Color,
        faded: Bool,
        height: CGFloat,
        clock: String,
        nameIdentifier: String?
    ) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: faded ? 10 : 11, weight: .semibold, design: .rounded))
                .foregroundStyle(faded ? StripperTheme.textSecondary : StripperTheme.textPrimary)
                .lineLimit(1)
                .frame(width: nameWidth, alignment: .leading)
                .modifier(OptionalAccessibilityID(identifier: nameIdentifier))
            StripWaveformShape(peaks: peaks)
                .fill(color.opacity(faded ? 0.45 : 0.9))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 1)
            Text(clock)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(StripperTheme.textSecondary)
                .frame(width: lengthWidth, alignment: .trailing)
        }
        .frame(height: height)
    }

    static func color(role: String, index: Int) -> Color {
        let lower = role.lowercased()
        if lower.contains("music") || lower.contains("sfx") {
            return StripperTheme.lime
        }
        let speakers = [
            Color(red: 0.35, green: 0.78, blue: 0.95),
            Color(red: 0.45, green: 0.55, blue: 0.98),
            Color(red: 0.72, green: 0.48, blue: 0.95),
            Color(red: 0.95, green: 0.55, blue: 0.40),
        ]
        return speakers[index % speakers.count]
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        let total = Int(seconds.rounded(.down))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct OptionalAccessibilityID: ViewModifier {
    var identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

private struct StripWaveformShape: Shape {
    var peaks: [Float]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard peaks.isEmpty == false, rect.width > 1, rect.height > 1 else { return path }
        let mid = rect.midY
        let bar = max(1, rect.width / CGFloat(peaks.count))
        for (index, peak) in peaks.enumerated() {
            let height = max(1, CGFloat(peak) * rect.height * 0.92)
            let x = rect.minX + CGFloat(index) * bar
            path.addRect(CGRect(x: x, y: mid - height / 2, width: max(1, bar - 0.4), height: height))
        }
        return path
    }
}
