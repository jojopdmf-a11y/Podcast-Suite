import Accelerate
import Foundation

/// Real-time analyzer: Hann-windowed FFT → log-spaced magnitude bins with smooth decay.
final class RTAAnalyzer: @unchecked Sendable {
    static let fftSize = 2048
    static let displayBins = 52
    /// Display floor and ceiling used by `computeBins` (`(db + 80) / 70` → 0…1).
    static let fMin = 40.0
    static let fMax = 16_000.0
    static let dbMin = -80.0
    static let dbMax = -10.0
    static var dbSpan: Double { dbMax - dbMin }
    /// ISO octave landmarks drawn on the RTA frequency scale.
    static let octaveLandmarks: [Double] = [63, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    static let defaultRangeLabel = "40 Hz  →  16 kHz"
    static let barGap = 1.2

    private var ring: [Float]
    private var writePos = 0
    private var samplesSeen = 0
    private var window: [Float]
    private var fftSetup: FFTSetup?
    private let log2n: vDSP_Length = 11
    private var display: [Float]
    private var splitReal: [Float]
    private var splitImag: [Float]
    private var magnitudes: [Float]

    init() {
        ring = Array(repeating: 0, count: Self.fftSize)
        window = Array(repeating: 0, count: Self.fftSize)
        vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        display = Array(repeating: 0, count: Self.displayBins)
        splitReal = Array(repeating: 0, count: Self.fftSize / 2)
        splitImag = Array(repeating: 0, count: Self.fftSize / 2)
        magnitudes = Array(repeating: 0, count: Self.fftSize / 2)
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func reset() {
        ring = Array(repeating: 0, count: Self.fftSize)
        writePos = 0
        samplesSeen = 0
        display = Array(repeating: 0, count: Self.displayBins)
    }

    func push(_ sample: Float) {
        ring[writePos] = sample
        writePos += 1
        if writePos >= Self.fftSize { writePos = 0 }
        samplesSeen += 1
    }

    /// Returns 0…1 display bins (log frequency). Call on the UI/meter cadence, not every sample.
    func computeBins(sampleRate: Double) -> [Float] {
        guard let fftSetup, samplesSeen >= Self.fftSize / 8 else {
            // Idle decay
            for i in display.indices { display[i] *= 0.85 }
            return display
        }

        var timeDomain = [Float](repeating: 0, count: Self.fftSize)
        let start = writePos
        for i in 0..<Self.fftSize {
            timeDomain[i] = ring[(start + i) % Self.fftSize] * window[i]
        }

        // Pack for vDSP FFT (even→real, odd→imag of split complex)
        timeDomain.withUnsafeBufferPointer { src in
            splitReal.withUnsafeMutableBufferPointer { real in
                splitImag.withUnsafeMutableBufferPointer { imag in
                    var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imag.baseAddress!)
                    src.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Self.fftSize / 2) { complex in
                        vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(Self.fftSize / 2))
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(Self.fftSize / 2))
                }
            }
        }

        // Fix DC / Nyquist packing scale a bit
        magnitudes[0] *= 0.5

        let nyquist = sampleRate * 0.5
        let fMin = Self.fMin
        let fMax = min(Self.fMax, nyquist * 0.98)
        let binHz = sampleRate / Double(Self.fftSize)

        var peaks = [Float](repeating: 0, count: Self.displayBins)
        for b in 0..<Self.displayBins {
            let t0 = Double(b) / Double(Self.displayBins)
            let t1 = Double(b + 1) / Double(Self.displayBins)
            let f0 = fMin * pow(fMax / fMin, t0)
            let f1 = fMin * pow(fMax / fMin, t1)
            let i0 = max(1, Int(f0 / binHz))
            let i1 = min(magnitudes.count - 1, max(i0 + 1, Int(f1 / binHz)))
            var peak: Float = 0
            for i in i0..<i1 {
                peak = max(peak, magnitudes[i])
            }
            // dB-ish normalize into 0…1
            let db = 20 * log10(max(peak / Float(Self.fftSize), 1e-8))
            let norm = (db - Float(Self.dbMin)) / Float(Self.dbSpan) // −80…−10 → 0…1
            peaks[b] = max(0, min(1, norm))
        }

        // Fast attack / slower release for a lively but readable RTA
        for i in 0..<Self.displayBins {
            if peaks[i] > display[i] {
                display[i] = display[i] * 0.35 + peaks[i] * 0.65
            } else {
                display[i] = display[i] * 0.82 + peaks[i] * 0.18
            }
        }
        return display
    }

    /// Normalized x (`0...1`) for a frequency on the 40 Hz…16 kHz log display.
    static func normalizedX(forHz hz: Double) -> Double {
        let clamped = min(fMax, max(fMin, hz))
        return log(clamped / fMin) / log(fMax / fMin)
    }

    /// Geometric center of display bin `0..<displayBins`.
    static func centerFrequency(bin: Int) -> Double {
        let index = min(displayBins - 1, max(0, bin))
        return fMin * pow(fMax / fMin, (Double(index) + 0.5) / Double(displayBins))
    }

    /// Inverse of the `computeBins` height map: 0 → −80 dB, 1 → −10 dB.
    static func db(forNormalizedHeight height: Float) -> Double {
        let clamped = min(1, max(0, Double(height)))
        return dbMin + clamped * dbSpan
    }

    static func formatHoverFrequency(_ hz: Double) -> String {
        if hz < 1_000 {
            return "\(Int(hz.rounded())) Hz"
        }
        if hz < 10_000 {
            return String(format: "%.2f kHz", hz / 1_000)
        }
        return String(format: "%.1f kHz", hz / 1_000)
    }

    static func formatHoverDecibels(normalizedHeight: Float) -> String {
        if normalizedHeight <= 0.000_1 {
            return "−∞ dB"
        }
        let rounded = Int(db(forNormalizedHeight: normalizedHeight).rounded())
        return "−\(abs(rounded)) dB"
    }

    /// Steady-width hover string: frequency plus monospaced level.
    static func hoverReadout(bin: Int, normalizedHeight: Float) -> String {
        let freq = formatHoverFrequency(centerFrequency(bin: bin))
        let level = formatHoverDecibels(normalizedHeight: normalizedHeight)
        return "\(pad(freq, width: 8))  \(pad(level, width: 6))"
    }

    static func axisLabel(forHz hz: Double) -> String {
        if hz >= 1_000 {
            let kilo = hz / 1_000
            if abs(kilo - kilo.rounded()) < 0.001 {
                return "\(Int(kilo.rounded()))k"
            }
            return String(format: "%gk", kilo)
        }
        return "\(Int(hz.rounded()))"
    }

    static func octaveTickPositions() -> [(hz: Double, label: String, x: Double)] {
        octaveLandmarks.map { hz in
            (hz: hz, label: axisLabel(forHz: hz), x: normalizedX(forHz: hz))
        }
    }

    static func barLayout(width: Double, count: Int = displayBins, gap: Double = barGap) -> RTABarLayout {
        let bins = max(count, 1)
        let safeWidth = max(width, 0)
        let barWidth = max(2.0, (safeWidth - gap * Double(bins - 1)) / Double(bins))
        // Left-align so log x = 0 is the left edge of the bar area, matching the scale.
        return RTABarLayout(barWidth: barWidth, gap: gap, originX: 0, count: bins)
    }

    static func displayBinIndex(x: Double, width: Double, count: Int = displayBins, gap: Double = barGap) -> Int {
        let layout = barLayout(width: width, count: count, gap: gap)
        return layout.binIndex(at: x)
    }

    /// Label origins that stay inside `width` and do not overlap.
    static func axisLabelPlacements(
        width: Double,
        labelWidth: Double = 16,
        minGap: Double = 3
    ) -> [RTAAxisLabelPlacement] {
        let ticks = octaveTickPositions()
        guard width > 0, !ticks.isEmpty else { return [] }

        var raw: [RTAAxisLabelPlacement] = ticks.map { tick in
            let leading = clampedLabelOrigin(tickX: tick.x * width, width: width, labelWidth: labelWidth)
            return RTAAxisLabelPlacement(hz: tick.hz, label: tick.label, leadingX: leading, width: labelWidth)
        }

        if labelsCollide(raw, minGap: minGap) {
            raw = thinnedPlacements(raw, minGap: minGap)
        }
        return raw
    }

    static func clampedLabelOrigin(tickX: Double, width: Double, labelWidth: Double) -> Double {
        let centered = tickX - labelWidth / 2
        let maxOrigin = max(0, width - labelWidth)
        return min(max(0, centered), maxOrigin)
    }

    private static func labelsCollide(_ placements: [RTAAxisLabelPlacement], minGap: Double) -> Bool {
        guard placements.count >= 2 else { return false }
        for i in 1..<placements.count {
            if placements[i].leadingX < placements[i - 1].trailingX + minGap {
                return true
            }
        }
        return false
    }

    /// Keep the edges, then as many interior octaves as fit.
    private static func thinnedPlacements(
        _ placements: [RTAAxisLabelPlacement],
        minGap: Double
    ) -> [RTAAxisLabelPlacement] {
        guard let first = placements.first, let last = placements.last, placements.count > 2 else {
            return placements
        }
        var kept: [RTAAxisLabelPlacement] = [first]
        for candidate in placements.dropFirst().dropLast() {
            if candidate.leadingX >= kept.last!.trailingX + minGap,
               last.leadingX >= candidate.trailingX + minGap {
                kept.append(candidate)
            }
        }
        if last.leadingX >= kept.last!.trailingX + minGap {
            kept.append(last)
        } else if kept.count > 1 {
            kept[kept.count - 1] = last
        } else {
            kept.append(last)
        }
        return kept
    }

    private static func pad(_ text: String, width: Int) -> String {
        if text.count >= width { return text }
        return String(repeating: " ", count: width - text.count) + text
    }
}

struct RTABarLayout: Equatable {
    var barWidth: Double
    var gap: Double
    var originX: Double
    var count: Int

    var stride: Double { barWidth + gap }

    func x(forBin index: Int) -> Double {
        originX + Double(index) * stride
    }

    func binIndex(at x: Double) -> Int {
        guard count > 0 else { return 0 }
        let local = x - originX
        if local <= 0 { return 0 }
        let raw = Int(local / max(stride, 0.000_1))
        return min(count - 1, max(0, raw))
    }
}

struct RTAAxisLabelPlacement: Equatable {
    var hz: Double
    var label: String
    var leadingX: Double
    var width: Double

    var trailingX: Double { leadingX + width }
    var centerX: Double { leadingX + width / 2 }
}
