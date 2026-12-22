import Foundation

/// Live wet blend for TheDecks noise reduction.
/// The cleaned samples are made in PodParlor. Standalone PodProducer never shows the control.
public enum NoiseReductionMix {
    /// Left end of the strength slider. About 6.02 dB of maximum reduction.
    public static let lightCapDB: Float = 6.0206
    /// Middle of the slider, and the default. 20 dB.
    public static let middleCapDB: Float = 20
    /// Right end. About 30.46 dB. Wet never reaches 1.
    public static let strongCapDB: Float = 30.4576
    /// How long the strip takes to ease from the original onto a newly cleaned copy.
    public static let crossfadeSeconds: Double = 0.015

    /// Slider position `p` in 0…1, evenly spaced in decibels of maximum reduction.
    public static func capDB(position: Float) -> Float {
        let p = min(1, max(0, position))
        if p <= 0.5 {
            let t = p / 0.5
            return lightCapDB + (middleCapDB - lightCapDB) * t
        }
        let t = (p - 0.5) / 0.5
        return middleCapDB + (strongCapDB - middleCapDB) * t
    }

    /// Strength shown in the popover. Same curve as `capDB`.
    public static func displayDB(position: Float) -> Float {
        capDB(position: position)
    }

    /// Live readout such as `"20 dB"`. Rounded to the nearest whole decibel.
    public static func formattedStrengthDB(position: Float) -> String {
        "\(Int(displayDB(position: position).rounded())) dB"
    }

    /// Wet amount `w` for `output = (1−w)·original + w·cleaned`. Always below 1.
    public static func wet(position: Float) -> Float {
        let cap = capDB(position: position)
        let w = 1 - pow(10, -cap / 20)
        if w.isNaN || w < 0 { return 0 }
        return min(w, 0.999999)
    }

    /// `fade` is 0 while the strip is still on the original and 1 after the crossfade.
    /// Export uses 1. Turning the switch off does not call this with a stale fade;
    /// the caller passes the original through unchanged.
    public static func sample(original: Float, cleaned: Float, wet: Float, fade: Float) -> Float {
        let w = min(max(wet, 0), 0.999999)
        let mixed = (1 - w) * original + w * cleaned
        let amount = min(max(fade, 0), 1)
        return (1 - amount) * original + amount * mixed
    }
}
