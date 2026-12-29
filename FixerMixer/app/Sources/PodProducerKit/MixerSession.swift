import AppKit
import AVFoundation
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum GraphicEQBand: Int, CaseIterable, Identifiable {
    case b31, b63, b125, b250, b500, b1k, b2k, b4k, b8k, b16k
    var id: Int { rawValue }
    var hz: Double {
        switch self {
        case .b31: return 31.5
        case .b63: return 63
        case .b125: return 125
        case .b250: return 250
        case .b500: return 500
        case .b1k: return 1000
        case .b2k: return 2000
        case .b4k: return 4000
        case .b8k: return 8000
        case .b16k: return 16000
        }
    }
    var shortLabel: String {
        switch self {
        case .b31: return "31"
        case .b63: return "63"
        case .b125: return "125"
        case .b250: return "250"
        case .b500: return "500"
        case .b1k: return "1k"
        case .b2k: return "2k"
        case .b4k: return "4k"
        case .b8k: return "8k"
        case .b16k: return "16k"
        }
    }
}

struct ChannelEQ: Equatable, Codable {
    var gains: [Float] = Array(repeating: 0, count: GraphicEQBand.allCases.count)
    var bypass: Bool = false
    /// High-pass cutoff in Hz. `0` (or below `HighPass24DSP.minHz`) = off. Graphic bands are untouched.
    var hpfHz: Float = 0

    subscript(band: GraphicEQBand) -> Float {
        get { gains[band.rawValue] }
        set { gains[band.rawValue] = max(-16, min(16, newValue)) }
    }

    var hpfIsActive: Bool { hpfHz >= HighPass24DSP.minHz }

    mutating func clampHPF() {
        if hpfHz <= 0 {
            hpfHz = 0
            return
        }
        hpfHz = min(HighPass24DSP.maxHz, max(HighPass24DSP.minHz, hpfHz))
    }
}

/// How fast bandwidth collapses as |gain| grows. Notch is the most surgical.
enum ParaEQWidth: String, CaseIterable, Identifiable, Hashable, Codable {
    case notch
    case narrow
    case wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notch: return "NOTCH"
        case .narrow: return "NARROW"
        case .wide: return "WIDE"
        }
    }

    /// Octave bandwidth at this gain. Shrinks as you boost or cut.
    func bandwidthOctaves(gainDb: Float) -> Float {
        let g = abs(gainDb)
        let bw0: Float
        let k: Float
        switch self {
        case .notch:
            bw0 = 0.38
            k = 0.30
        case .narrow:
            bw0 = 0.90
            k = 0.14
        case .wide:
            bw0 = 1.70
            k = 0.055
        }
        return bw0 / (1 + k * g)
    }

    func q(gainDb: Float) -> Float {
        let bw = Double(max(0.02, bandwidthOctaves(gainDb: gainDb)))
        let q = 1.0 / (2.0 * sinh(log(2.0) / 2.0 * bw))
        return Float(min(40, max(0.3, q)))
    }
}

/// Para / notch relative to the 10-band graphic inside the EQ slot.
enum ParaEQPlacement: String, CaseIterable, Identifiable, Hashable, Codable {
    case pre
    case post

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pre: return "PRE"
        case .post: return "POST"
        }
    }

    var help: String {
        switch self {
        case .pre: return "Para / notch runs before the 10-band graphic"
        case .post: return "Para / notch runs after the 10-band graphic"
        }
    }
}

/// Single speaker-only parametric band. Music / master never get one.
struct ChannelParaEQ: Equatable, Codable {
    static let minHz: Float = 40
    static let maxHz: Float = 12_000
    static let minGainDb: Float = -18
    static let maxGainDb: Float = 18

    var freqHz: Float = 1_000
    var gainDb: Float = 0
    var width: ParaEQWidth = .narrow
    var bypass: Bool = false
    /// Default POST matches older mixes where para always followed the graphic.
    var placement: ParaEQPlacement = .post

    var isActive: Bool { abs(gainDb) > 0.05 }

    mutating func clamp() {
        freqHz = min(Self.maxHz, max(Self.minHz, freqHz))
        gainDb = min(Self.maxGainDb, max(Self.minGainDb, gainDb))
    }
}

/// Speaker-only dynamic de-esser. Its own reorderable strip slot (`.deess`).
struct ChannelDeEsser: Equatable, Codable {
    static let minHz: Float = 1_000
    static let maxHz: Float = 12_000
    static let minThresholdDb: Float = -60
    static let maxThresholdDb: Float = 0

    var freqHz: Float = 6_000
    var width: ParaEQWidth = .narrow
    /// New strips start at 0 dB (top of the knob, no reduction). Mix files that omit the key
    /// still load −24; see `MixerMixFile`.
    var thresholdDb: Float = 0
    /// Default bypassed so older projects and new strips stay quiet until engaged.
    var bypass: Bool = true

    var isActive: Bool { !bypass }

    mutating func clamp() {
        freqHz = min(Self.maxHz, max(Self.minHz, freqHz))
        thresholdDb = min(Self.maxThresholdDb, max(Self.minThresholdDb, thresholdDb))
    }
}

enum WetterRoom: String, CaseIterable, Identifiable, Hashable, Codable {
    case drumRoom
    case studio
    case stage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drumRoom: return "DRUM"
        case .studio: return "STUDIO"
        case .stage: return "STAGE"
        }
    }

    var help: String {
        switch self {
        case .drumRoom: return "Drum room — bright, short punch"
        case .studio: return "Studio — tight treated-booth air"
        case .stage: return "Stage — small live floor, not a hall"
        }
    }
}

struct VoiceFX: Equatable, Codable {
    var deVerb: Float = 0
    var deVerbBypass: Bool = false
    var wetter: Float = 0
    var wetterBypass: Bool = false
    var wetterRoom: WetterRoom = .drumRoom
    /// Upward compression, 0…+24 dB. Old mixes stored 0…1 in `levelerDrive` and map onto this.
    var levelerDriveDb: Float = 0
    /// Downward comp/limiter threshold, 0…−24 dB. 0 = safety ceiling only.
    var levelerLimiterDb: Float = 0
    /// Gentle gate under the DRIVE boost. Default on.
    var levelerGate: Bool = true
    var levelerBypass: Bool = false
    /// Decoded so older mix files still load. Not shown and not applied.
    var levelerTargetDb: Float = -6

    mutating func clampLeveler() {
        levelerDriveDb = min(24, max(0, levelerDriveDb))
        levelerLimiterDb = min(0, max(-24, levelerLimiterDb))
    }
}

/// Per-channel DSP chain order (independent per strip).
enum ChannelDSPSlot: String, CaseIterable, Codable, Identifiable, Hashable {
    case eq
    case deess
    case deVerb
    case wetter
    case leveler

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eq: return "EQ"
        case .deess: return "DE-ESS"
        case .deVerb: return "DE-VERB"
        case .wetter: return "AMBIENCE"
        case .leveler: return "LEVELER"
        }
    }

    var panelTitle: String {
        switch self {
        case .eq: return "EQ 2520"
        case .deess: return "DE-ESS"
        case .deVerb: return "DE-VERB"
        case .wetter: return "AMBIENCE"
        case .leveler: return "LEVELER"
        }
    }

    var panelSubtitle: String {
        switch self {
        case .eq: return "10-band graphic · ±16 dB · 0.5 dB detents"
        case .deess: return "Dynamic sibilance · Freq · Width · Threshold"
        case .deVerb: return "Dry room / ambience"
        case .wetter: return "Small spaces for dry voices"
        case .leveler: return "Drive up · limit down"
        }
    }

    static let voiceDefault: [ChannelDSPSlot] = [.eq, .deess, .deVerb, .wetter, .leveler]
    static let musicDefault: [ChannelDSPSlot] = [.eq]

    /// Old slot orders have no `.deess`. Insert it immediately after EQ so the chain matches
    /// the previous “de-ess runs with the EQ” sound. Orders that already contain it are unchanged.
    static func insertingDeEss(into order: [ChannelDSPSlot]) -> [ChannelDSPSlot] {
        if order.contains(.deess) { return order }
        var next = order
        if let eqIndex = next.firstIndex(of: .eq) {
            next.insert(.deess, at: eqIndex + 1)
        } else {
            next.insert(.deess, at: 0)
        }
        return next
    }
}

/// One recorded span on a channel. `fileURL` is the take file; `assetID` is its Valet asset once adopted.
struct ChannelTimelineTake: Equatable {
    var assetID: String?
    var fileURL: URL?
    var startFrame: Int
}

struct ChannelStripState: Identifiable, Equatable {
    var id: Int
    var name: String
    var isStereo: Bool
    /// Original Stripper speaker index (1-based), for bounce filenames.
    var speakerNumber: Int? = nil
    var fileURL: URL?
    /// Depot asset id when this strip was loaded from a Pod Lounge project.
    var depotAssetID: String? = nil
    /// Ordered takes. Nil means an older single file at frame 0 (`fileURL` / `depotAssetID`).
    var timelineTakes: [ChannelTimelineTake]? = nil
    var mute: Bool = false
    var solo: Bool = false
    /// Bypass all DSP (EQ + voice FX); fader/pan/mute still apply.
    var dspBypass: Bool = false
    var faderDb: Float = 0
    /// Legacy mix-file field. Live baseline is always `faderDb`; kept for load migration only.
    var autoBiasDb: Float = 0
    /// When true, this mono participates in Auto Mix / Auto Duck. Stereo beds ignore this.
    var includeInAutoMix: Bool = true
    var pan: Float = 0
    /// Trim before DSP (−18…+36 dB). Linked monos share this with other DSP.
    var inputGainDb: Float = 0
    var eq = ChannelEQ()
    var para = ChannelParaEQ()
    var deess = ChannelDeEsser()
    /// De-ess LISTEN. Monitoring only: not saved, not recorded, not exported. Cleared on session load.
    var deessListen: Bool = false
    var voice = VoiceFX()
    /// Signal flow order for this channel’s processors.
    var dspOrder: [ChannelDSPSlot] = ChannelDSPSlot.voiceDefault
    var prePeak: Float = 0
    var postPeak: Float = 0
    /// Live Leveler downward gain reduction (dB ≥ 0).
    var levelerGRDb: Float = 0
    /// Live Leveler upward boost (dB ≥ 0).
    var levelerBoostDb: Float = 0
    /// Live De-ess gain reduction (dB ≥ 0).
    var deessGRDb: Float = 0
    /// Hardware input channel (0-based). Nil means no input, so this strip does not record.
    var inputChannel: Int? = nil
    /// R on the strip. Off skips the next take and does not clear `inputChannel`.
    /// New tracks start with Rec off. Older mixes that omit the key still load as on.
    var recordEnabled: Bool = false
    /// Painted silence ranges. The show does not get shorter.
    var muteSpans: [MuteSpan] = []
    /// Other mono strip id when DSP + fader + mute are linked. Stereo beds never use this.
    var linkedPeerID: Int? = nil
    /// Lounge noise reduction. Off until the user turns it on. Stereo beds ignore it.
    var noiseReductionEnabled: Bool = false
    /// Strength slider, 0 = Light … 1 = Strong. Middle is the default.
    var noiseReductionPosition: Float = 0.5

    static let musicID = 1000
    static let masterID = 2000
    static let minInputGainDb: Float = -18
    static let maxInputGainDb: Float = 36

    static func == (lhs: ChannelStripState, rhs: ChannelStripState) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.isStereo == rhs.isStereo
            && lhs.speakerNumber == rhs.speakerNumber
            && lhs.fileURL == rhs.fileURL
            && lhs.depotAssetID == rhs.depotAssetID
            && lhs.timelineTakes == rhs.timelineTakes
            && lhs.mute == rhs.mute
            && lhs.solo == rhs.solo
            && lhs.dspBypass == rhs.dspBypass
            && lhs.faderDb == rhs.faderDb
            && lhs.autoBiasDb == rhs.autoBiasDb
            && lhs.includeInAutoMix == rhs.includeInAutoMix
            && lhs.pan == rhs.pan
            && lhs.inputGainDb == rhs.inputGainDb
            && lhs.eq == rhs.eq
            && lhs.para == rhs.para
            && lhs.deess == rhs.deess
            && lhs.deessListen == rhs.deessListen
            && lhs.voice == rhs.voice
            && lhs.dspOrder == rhs.dspOrder
            && lhs.inputChannel == rhs.inputChannel
            && lhs.recordEnabled == rhs.recordEnabled
            && lhs.muteSpans == rhs.muteSpans
            && lhs.linkedPeerID == rhs.linkedPeerID
            && lhs.noiseReductionEnabled == rhs.noiseReductionEnabled
            && lhs.noiseReductionPosition == rhs.noiseReductionPosition
    }

    mutating func clampInputGain() {
        inputGainDb = min(Self.maxInputGainDb, max(Self.minInputGainDb, inputGainDb))
    }

    static func voice(slot: Int, speakerNumber: Int, name: String? = nil) -> ChannelStripState {
        ChannelStripState(
            id: slot,
            name: name ?? "SPK \(speakerNumber)",
            isStereo: false,
            speakerNumber: speakerNumber,
            dspOrder: ChannelDSPSlot.voiceDefault
        )
    }

    static func music() -> ChannelStripState {
        stereo(slot: 0)
    }

    static func stereo(slot: Int, name: String? = nil) -> ChannelStripState {
        ChannelStripState(
            id: musicID + slot,
            name: name ?? (slot == 0 ? "MUSIC" : "SFX"),
            isStereo: true,
            dspOrder: ChannelDSPSlot.musicDefault
        )
    }

    mutating func moveDSP(from fromID: ChannelDSPSlot, to toID: ChannelDSPSlot) {
        guard let from = dspOrder.firstIndex(of: fromID),
              let to = dspOrder.firstIndex(of: toID),
              from != to else { return }
        dspOrder.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    }

    /// Filesystem-safe base for bounce stems (`{base}_fixed.wav`).
    var bounceStemBaseName: String {
        let cleaned = Self.sanitizeFilenameComponent(name)
        if cleaned.isEmpty {
            if let speakerNumber { return "Speaker_\(speakerNumber)" }
            return isStereo ? "Music_and_SFX" : "Speaker"
        }
        return cleaned
    }

    /// Blank names fall back to the strip's original label. Speakers keep `SPK n`.
    mutating func commitDisplayName() {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            name = cleaned
            return
        }
        if let speakerNumber {
            name = "SPK \(speakerNumber)"
        } else if isStereo {
            name = id == Self.musicID ? "MUSIC" : "SFX"
        } else {
            name = cleaned
        }
    }

    /// Records on the next take only when R is on and an input is assigned.
    var recordsNextTake: Bool {
        isStereo == false && recordEnabled && inputChannel != nil
    }

    /// Recording locks R. Off leaves the assigned input where it is.
    static func recordEnabledAfterClick(current: Bool, isRecording: Bool) -> Bool {
        isRecording ? current : !current
    }

    static let recordEnableOffStatus = "Turn R on for a channel with an input, then Record."

    static func sanitizeFilenameComponent(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.'()[]"))
        let mapped = String(trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : Character("_") })
        var s = mapped
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "._ "))
        if s.count > 48 { s = String(s.prefix(48)) }
        return s
    }
}

@MainActor
final class MixerSession: ObservableObject {
    @Published var voices: [ChannelStripState] = []
    @Published var stereos: [ChannelStripState] = []
    var hasMusic: Bool { !stereos.isEmpty }
    @Published var masterDb: Float = 0
    @Published var masterPeakL: Float = 0
    @Published var masterPeakR: Float = 0
    @Published var masterComp = MasterCompressorState()
    @Published var masterCompInL: Float = 0
    @Published var masterCompInR: Float = 0
    @Published var masterCompOutL: Float = 0
    @Published var masterCompOutR: Float = 0
    @Published var masterCompGRDb: Float = 0
    @Published var autoMixMode: AutoMixMode = .off
    /// Convenience for older call sites / mix-file compat.
    var autoBalanceEnabled: Bool {
        get { autoMixMode.isActive }
        set { autoMixMode = newValue ? (autoMixMode.isActive ? autoMixMode : .mix) : .off }
    }
    /// Legacy shared Mix TARGET (no longer in UI). Kept so older mix files still decode.
    @Published var autoBalanceTargetDb: Float = -18
    /// Auto Duck max pull-back in dB (0 = no attenuation …). Default mild.
    @Published var autoDuckMaxAttenuationDb: Float = 9
    /// Live auto-mix / auto-duck gains in dB (one per voice). Additive while active; fader stays on baseline.
    @Published var autoGainDb: [Float] = []
    @Published var rtaBins: [Float] = Array(repeating: 0, count: RTAAnalyzer.displayBins)
    @Published var status: String = "Drop audio, a TheStrip folder, or use New Track to record from your interface."
    /// Session clipboard for channel DSP Copy / Paste. Nil until Copy.
    @Published var copiedChannelDSP: ChannelDSPPreset?
    /// Named presets from `channelDSPPresetStore`, alphabetical.
    @Published var savedChannelDSPPresets: [ChannelDSPPreset] = []
    let channelDSPPresetStore: ChannelDSPPresetStore

    init(presetDirectory: URL? = nil) {
        channelDSPPresetStore = ChannelDSPPresetStore(
            directory: presetDirectory ?? ChannelDSPPresetStore.defaultDirectory
        )
        savedChannelDSPPresets = channelDSPPresetStore.list()
    }
    @Published var isPlaying = false
    @Published var isRecording = false {
        didSet {
            if isRecording != oldValue {
                onRecordingFlagChanged?(isRecording)
            }
        }
    }
    /// Discontinuities counted while recording (skips, ring overflows, render lock misses).
    @Published var recordDropouts: Int = 0
    /// Live input metering without writing takes (Record Standby).
    @Published var isRecordStandby = false
    @Published var isBouncing = false
    /// Determinate 0…1 while import/export is busy. Nil when idle.
    @Published var busyProgress: Double? = nil
    @Published var busyProgressLabel: String? = nil
    @Published var inputDevices: [MixerInputDevice] = []
    @Published var selectedInputUID: String?
    @Published var sourceFolder: URL?
    /// Last mix JSON the user saved or opened, used as the Save panel default.
    @Published private(set) var lastMixURL: URL?
    /// Lounge points this at the project recovery folder. Standalone leaves it nil
    /// and still creates a session folder on the Desktop.
    var recordDirectoryOverride: URL?
    /// Lounge sets this so adding audio or a new session cannot end a take.
    var protectTakeUntilStop = false
    /// Lounge imports the bounce itself and does not open Finder.
    var suppressExportReveal = false
    /// Lounge can delete any selected track. Standalone still removes only an empty speaker strip.
    var allowRemovingTracksWithAudio = false
    /// Lounge can hide the DSP column. Standalone always shows it. Hiding does not change the sound.
    var allowHidingDSP = false
    /// Lounge export starts with only the Complete 2-mix checked and writes into TheValet.
    var exportIntoValet = false
    /// Lounge engages De-Ess on a new speaker strip. Standalone leaves the bypass default.
    var deEssEngagedOnNewStrips = false
    /// Lounge keeps All Tracks about as tall as one waveform so the strips stay on screen.
    var capAllTracksWaveform = false
    /// Lounge draws Add Selected in TheValet instead of on this desk.
    var addSelectedLivesInValet = false
    /// Lounge hides the Remove button on each strip. Remove Track in the top bar stays.
    /// Standalone leaves this off, so each strip keeps its button.
    var hideStripRemoveButton = false
    /// Lounge tightens strip spacing so a full window reaches the pan without scrolling.
    /// Standalone leaves this off.
    var compactLoungeStrips = false
    /// 0…1 while a mono strip is being cleaned. Missing means idle.
    @Published var noiseReductionProgress: [Int: Double] = [:]
    /// Lounge sets this so an export waits until cleaning finishes.
    var prepareForExport: (@MainActor (_ report: @escaping @MainActor (Double, String) -> Void) async throws -> Void)?
    /// Fires after a strip leaves the session so the Lounge can save TheDecks.
    var onStructureChanged: (() -> Void)?
    /// Name in the microphone-denied status. Standalone is TheDecks. Lounge sets its own.
    var permissionAppName = "TheDecks"
    /// Suite name in that same sentence. Standalone stays ClubPod. Lounge passes its own.
    var permissionSuiteName = "ClubPod"
    var microphoneAccess = MicrophoneAccess.live
    /// True while the denied-mic status should offer the Settings button.
    @Published var microphoneSettingsVisible = false
    var onRecordingFlagChanged: ((Bool) -> Void)?
    var onStopRecord: (() -> Void)?
    var onWorkingTakesWritten: (([URL]) -> Void)?
    var onBounceFinished: ((URL) -> Void)?
    var onParametersSynced: (() -> Void)?
    /// Lounge timeline play is about to start. Standalone play does not call this.
    var onLoungePlaybackWillStart: (() -> Void)?
    private var assetIDsByPath: [String: String] = [:]
    /// Strip labels supplied with a depot import. Cleared when the import finishes.
    private var stripNamesByPath: [String: String] = [:]
    @Published var sampleRate: Double = 44100
    @Published var frameCount: Int = 0
    /// Voice slot id, stereo bed id (`musicID + slot`), or master.
    @Published var selectedChannelID: Int = 0
    @Published var playheadFrame: Int = 0
    /// Frame Lounge Stop returns to. Recorded when timeline playback starts. Standalone play ignores it.
    private var loungePlayStartFrame: Int = 0
    @Published var waveformPeaks: [Float] = []
    /// Fine peaks for the single-track view. Empty while the selected strip is live-recording.
    @Published var waveformDetailPeaks: [Float] = []
    @Published var waveformDetailBinFrames: Int = 0
    private var waveformDetailGeneration: Int = -1
    private var waveformDetailChannelID: Int = .min
    /// Left-to-right strip order (channel ids). Audio routing stays put.
    @Published var channelOrder: [Int] = []

    let engine = MixerEngine()
    /// Guards recursive copy when a linked pair updates each other.
    private var syncingLinkedPair = false
    /// Converts `mach_absolute_time` ticks to seconds. Read on the main thread only.
    private let hostSecondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let denom = Double(max(info.denom, 1))
        return Double(info.numer) / denom / 1_000_000_000
    }()

    /// Post-gain, pre-DSP clip on this channel, held for about 2 seconds after the last clip.
    /// The render callback only stamps a host time; this is the hold.
    func inputIsClipping(channelID: Int) -> Bool {
        let slot: Int
        if let i = voices.firstIndex(where: { $0.id == channelID }) {
            slot = i
        } else if let i = stereos.firstIndex(where: { $0.id == channelID }) {
            slot = voices.count + i
        } else {
            return false
        }
        let stamp = engine.inputClipHostTicks(slot: slot)
        guard stamp != 0 else { return false }
        let now = mach_absolute_time()
        guard now >= stamp else { return false }
        return Double(now - stamp) * hostSecondsPerTick < 2
    }

    func bindEngine() {
        engine.onMeters = { [weak self] pre, post, masterL, masterR, autoDb, rta, levelerGR, levelerBoost, deessGR, compInL, compInR, compOutL, compOutR, compGR in
            Task { @MainActor in
                guard let self else { return }
                let n = self.voices.count
                for i in 0..<min(n, pre.count) {
                    self.voices[i].prePeak = pre[i]
                    self.voices[i].postPeak = post[i]
                }
                for i in 0..<min(n, levelerGR.count) {
                    self.voices[i].levelerGRDb = levelerGR[i]
                }
                for i in 0..<min(n, levelerBoost.count) {
                    self.voices[i].levelerBoostDb = levelerBoost[i]
                }
                for i in 0..<min(n, deessGR.count) {
                    self.voices[i].deessGRDb = deessGR[i]
                }
                for i in self.stereos.indices {
                    let slot = n + i
                    if slot < pre.count {
                        self.stereos[i].prePeak = pre[slot]
                        self.stereos[i].postPeak = post[slot]
                    }
                }
                self.masterPeakL = masterL
                self.masterPeakR = masterR
                if self.autoBalanceEnabled {
                    self.autoGainDb = autoDb
                }
                self.rtaBins = rta
                self.masterCompInL = compInL
                self.masterCompInR = compInR
                self.masterCompOutL = compOutL
                self.masterCompOutR = compOutR
                self.masterCompGRDb = compGR
            }
        }
        engine.onPlayhead = { [weak self] frame in
            Task { @MainActor in
                self?.playheadFrame = frame
            }
        }
        engine.onPlaybackEnded = { [weak self] in
            Task { @MainActor in
                self?.isPlaying = false
                self?.isRecording = false
                self?.isRecordStandby = false
                self?.status = "Reached end."
            }
        }
        engine.onSessionLength = { [weak self] frames in
            Task { @MainActor in
                guard let self else { return }
                self.frameCount = frames
                self.refreshWaveform()
            }
        }
        engine.onRecordDropouts = { [weak self] count in
            Task { @MainActor in
                self?.recordDropouts = count
            }
        }
    }

    var selectedInputChannelCount: Int {
        MixerInputDevices.device(uid: selectedInputUID ?? "", in: inputDevices)?.inputChannels
            ?? inputDevices.first?.inputChannels
            ?? 0
    }

    /// True after NEW SESSION, even with no strips. Launch still shows the drop splash.
    @Published private(set) var mixerOpen = false
    var hasSession: Bool { mixerOpen || !voices.isEmpty || !stereos.isEmpty }

    func refreshInputDevices() {
        inputDevices = MixerInputDevices.list()
        if selectedInputUID == nil || MixerInputDevices.device(uid: selectedInputUID ?? "", in: inputDevices) == nil {
            selectedInputUID = MixerInputDevices.defaultInputUID()
                ?? inputDevices.first?.uid
        }
        adoptInterfaceSampleRateIfEmpty()
    }

    /// New speaker strips only. A saved mix still applies its own De-Ess bypass after this.
    func applyNewSpeakerDefaults(to channel: inout ChannelStripState) {
        guard deEssEngagedOnNewStrips, channel.isStereo == false else { return }
        channel.deess.bypass = false
    }

    /// Empty mixer follows the INPUT box (Dante 96 kHz stays 96 kHz). Loaded files keep their own rate.
    func adoptInterfaceSampleRateIfEmpty() {
        guard mixerOpen, frameCount == 0, !isRecording, !isRecordStandby, !isPlaying else { return }
        let rate = MixerInputDevices.nominalSampleRate(uid: selectedInputUID, in: inputDevices) ?? 48_000
        engine.adoptSampleRate(rate)
        sampleRate = engine.sampleRate
    }

    func newRecordSession() {
        if refuseIfTakeIsProtected() { return }
        if isPlaying || isRecording || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecording = false
            isRecordStandby = false
        }
        refreshInputDevices()
        let rate = MixerInputDevices.nominalSampleRate(uid: selectedInputUID, in: inputDevices) ?? 48_000
        engine.prepareBlankSession(voiceCount: 0, sampleRate: rate)
        voices = []
        stereos = []
        mixerOpen = true
        sourceFolder = nil
        lastMixURL = nil
        sampleRate = engine.sampleRate
        frameCount = 0
        playheadFrame = 0
        loungePlayStartFrame = 0
        selectedChannelID = ChannelStripState.masterID
        autoMixMode = .off
        autoGainDb = []
        channelOrder = []
        refreshWaveform()
        syncRTASource()
        syncParamsToEngine()
        status = "Empty mixer · \(Int(sampleRate.rounded())) Hz from your interface. Drop audio or use New Track. Pick IN on a speaker, then Record. Monitor through your interface."
    }

    private func unfinishedRecordingStatus(in folder: URL) -> String? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let names = files.map(\.lastPathComponent).filter {
            $0.hasPrefix("Speaker_") && $0.hasSuffix(".recording.wav")
        }.sorted()
        guard let name = names.first else { return nil }
        return "Found an unfinished recording (\(name)) — it's playable; drag it in to use it."
    }

    private func ensureSessionFolder() {
        if let recordDirectoryOverride {
            try? FileManager.default.createDirectory(at: recordDirectoryOverride, withIntermediateDirectories: true)
            sourceFolder = recordDirectoryOverride
            return
        }
        guard sourceFolder == nil else { return }
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ", ", with: "-")
            .replacingOccurrences(of: " ", with: "-")
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop")
        let folder = desktop.appendingPathComponent("TheDecks-\(stamp)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        sourceFolder = folder
    }

    /// Lets the header INPUT button and File → Input Device… choose an interface.
    /// A closed mixer becomes an empty session and does not gain a strip. Recording refuses.
    @discardableResult
    func prepareForInputSelection() -> Bool {
        if isRecording { return false }
        if !hasSession {
            newRecordSession()
        } else {
            refreshInputDevices()
        }
        return hasSession && !isRecording
    }

    /// New Track. Opens an empty mixer when there is no session, then adds one empty speaker strip.
    func newTrack() {
        if isRecording || refuseIfTakeIsProtected() { return }
        if !hasSession {
            newRecordSession()
        }
        guard hasSession else { return }
        addBlankStrip()
    }

    func addBlankStrip() {
        if refuseIfTakeIsProtected() { return }
        guard voices.count < StripperFolderLoader.maxSpeakers else {
            status = "Mixer already has \(StripperFolderLoader.maxSpeakers) speaker strips."
            return
        }
        mixerOpen = true
        if isPlaying || isRecording || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecording = false
            isRecordStandby = false
        }
        let n = voices.count + 1
        var ch = ChannelStripState.voice(slot: voices.count, speakerNumber: n, name: "SPK \(n)")
        applyNewSpeakerDefaults(to: &ch)
        if let hw = MixerHardwareInput.hardwareChannel(inputNumber: n, channelCount: selectedInputChannelCount) {
            ch.inputChannel = hw
        }
        engine.appendSilentVoice(speakerNumber: n)
        voices.append(ch)
        syncChannelOrder()
        sampleRate = engine.sampleRate
        frameCount = engine.frameCount
        selectedChannelID = ch.id
        refreshWaveform()
        syncParamsToEngine()
        status = "Added \(ch.name). Pick IN on the strip to record it. Remove Track if you do not need it."
    }

    func canRemoveStrip(_ id: Int) -> Bool {
        guard !isRecording, id != ChannelStripState.masterID else { return false }
        if let index = voices.firstIndex(where: { $0.id == id }) {
            if allowRemovingTracksWithAudio { return true }
            if voices[index].fileURL != nil { return false }
            return !engine.voiceHasAudio(at: index)
        }
        if allowRemovingTracksWithAudio, stereos.contains(where: { $0.id == id }) {
            return true
        }
        return false
    }

    /// A loaded file, or samples already in the engine, counts as audio. An unused strip does not.
    func stripHasAudio(_ id: Int) -> Bool {
        if let index = voices.firstIndex(where: { $0.id == id }) {
            if voices[index].fileURL != nil { return true }
            return engine.voiceHasAudio(at: index)
        }
        if let index = stereos.firstIndex(where: { $0.id == id }) {
            if stereos[index].fileURL != nil { return true }
            return engine.stereoHasAudio(at: index)
        }
        return false
    }

    func removeEmptyStrip(_ id: Int) {
        guard canRemoveStrip(id) else { return }
        if isPlaying {
            engine.stop()
            isPlaying = false
        }
        if let index = stereos.firstIndex(where: { $0.id == id }) {
            removeStereoStrip(at: index)
            return
        }
        guard let index = voices.firstIndex(where: { $0.id == id }) else { return }
        let name = voices[index].name
        let removedID = voices[index].id
        if let peerID = voices[index].linkedPeerID,
           let peerIdx = voices.firstIndex(where: { $0.id == peerID }) {
            voices[peerIdx].linkedPeerID = nil
        }
        var remap: [Int: Int] = [:]
        voices.remove(at: index)
        engine.removeVoice(at: index)
        for (newIdx, _) in voices.enumerated() {
            remap[voices[newIdx].id] = newIdx
            voices[newIdx].id = newIdx
        }
        for i in voices.indices {
            if let peer = voices[i].linkedPeerID {
                voices[i].linkedPeerID = remap[peer]
            }
        }
        channelOrder = channelOrder.compactMap { existing in
            if existing == removedID { return nil }
            return remap[existing] ?? existing
        }
        syncChannelOrder()
        if selectedChannelID == removedID {
            selectedChannelID = voices.first?.id ?? stereos.first?.id ?? ChannelStripState.masterID
        } else if let mapped = remap[selectedChannelID] {
            selectedChannelID = mapped
        }
        if autoGainDb.count > voices.count {
            autoGainDb = Array(autoGainDb.prefix(voices.count))
        }
        sampleRate = engine.sampleRate
        frameCount = engine.frameCount
        refreshWaveform()
        syncRTASource()
        syncParamsToEngine()
        persistMixIfPossible()
        onStructureChanged?()
        status = "Removed \(name)."
    }

    /// Drops a music or SFX strip from the session. The file on disk stays.
    private func removeStereoStrip(at index: Int) {
        let name = stereos[index].name
        let removedID = stereos[index].id
        stereos.remove(at: index)
        engine.removeStereo(at: index)
        var remap: [Int: Int] = [:]
        for newIdx in stereos.indices {
            let newID = ChannelStripState.musicID + newIdx
            remap[stereos[newIdx].id] = newID
            stereos[newIdx].id = newID
        }
        channelOrder = channelOrder.compactMap { existing in
            if existing == removedID { return nil }
            return remap[existing] ?? existing
        }
        syncChannelOrder()
        if selectedChannelID == removedID {
            selectedChannelID = voices.first?.id ?? stereos.first?.id ?? ChannelStripState.masterID
        } else if let mapped = remap[selectedChannelID] {
            selectedChannelID = mapped
        }
        sampleRate = engine.sampleRate
        frameCount = engine.frameCount
        refreshWaveform()
        syncRTASource()
        syncParamsToEngine()
        persistMixIfPossible()
        onStructureChanged?()
        status = "Removed \(name)."
    }

    /// True when both ids are mono voices sitting next to each other in the mixer row.
    func areAdjacentMonos(_ a: Int, _ b: Int) -> Bool {
        guard a != b,
              voices.contains(where: { $0.id == a && !$0.isStereo }),
              voices.contains(where: { $0.id == b && !$0.isStereo }) else { return false }
        let order = displayChannelOrder
        guard let ia = order.firstIndex(of: a), let ib = order.firstIndex(of: b) else { return false }
        return abs(ia - ib) == 1
    }

    func isMonoLinked(_ id: Int) -> Bool {
        voices.first(where: { $0.id == id })?.linkedPeerID != nil
    }

    /// Pair two adjacent monos, or unlink if they are already a pair. Each mono links to at most one peer.
    func toggleMonoLink(between a: Int, and b: Int) {
        guard areAdjacentMonos(a, b),
              let ia = voices.firstIndex(where: { $0.id == a }),
              let ib = voices.firstIndex(where: { $0.id == b }) else { return }

        if voices[ia].linkedPeerID == b && voices[ib].linkedPeerID == a {
            voices[ia].linkedPeerID = nil
            voices[ib].linkedPeerID = nil
            persistMixIfPossible()
            status = "Unlinked \(voices[ia].name) and \(voices[ib].name)."
            return
        }

        if let peer = voices[ia].linkedPeerID, peer != b {
            status = "\(voices[ia].name) is already linked. Unlink it first."
            return
        }
        if let peer = voices[ib].linkedPeerID, peer != a {
            status = "\(voices[ib].name) is already linked. Unlink it first."
            return
        }

        copyLinkedDSPAndFader(from: voices[ia], to: &voices[ib])
        voices[ia].linkedPeerID = b
        voices[ib].linkedPeerID = a
        syncParamsToEngine()
        persistMixIfPossible()
        status = "Linked \(voices[ia].name) ↔ \(voices[ib].name) (shared DSP + fader + mute)."
    }

    /// After any edit on a mono strip, mirror DSP + fader + mute onto its linked peer.
    func syncLinkedFrom(_ id: Int) {
        guard !syncingLinkedPair,
              let idx = voices.firstIndex(where: { $0.id == id }),
              let peerID = voices[idx].linkedPeerID,
              let peerIdx = voices.firstIndex(where: { $0.id == peerID }) else { return }
        syncingLinkedPair = true
        defer { syncingLinkedPair = false }
        copyLinkedDSPAndFader(from: voices[idx], to: &voices[peerIdx])
        voices[peerIdx].linkedPeerID = id
        syncParamsToEngine()
    }

    func copySelectedChannelDSP() {
        guard let channel = selectedStripState() else { return }
        copiedChannelDSP = ChannelDSPPreset.capture(from: channel, name: channel.name)
        status = "Copied DSP from \(channel.name)"
    }

    func pasteCopiedChannelDSP() {
        guard let copied = copiedChannelDSP else { return }
        applyDSPPreset(copied, statusPrefix: "Pasted DSP to")
    }

    func applySavedChannelDSPPreset(named name: String) {
        guard let preset = savedChannelDSPPresets.first(where: { $0.name == name })
                ?? channelDSPPresetStore.list().first(where: { $0.name == name })
        else { return }
        applyDSPPreset(preset, statusPrefix: "Loaded preset “\(preset.name)” onto")
    }

    func saveSelectedChannelDSPPreset(named rawName: String) {
        guard let channel = selectedStripState() else { return }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else {
            status = "Name the preset before saving."
            return
        }
        let preset = ChannelDSPPreset.capture(from: channel, name: name)
        do {
            try channelDSPPresetStore.save(preset)
            savedChannelDSPPresets = channelDSPPresetStore.list()
            status = "Saved preset “\(name)”"
        } catch {
            status = "Could not save preset “\(name)”."
        }
    }

    func deleteChannelDSPPreset(named name: String) {
        do {
            try channelDSPPresetStore.delete(named: name)
            savedChannelDSPPresets = channelDSPPresetStore.list()
            status = "Deleted preset “\(name)”"
        } catch {
            status = "Could not delete preset “\(name)”."
        }
    }

    func reloadChannelDSPPresets() {
        savedChannelDSPPresets = channelDSPPresetStore.list()
    }

    private func applyDSPPreset(_ preset: ChannelDSPPreset, statusPrefix: String) {
        if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            preset.apply(to: &voices[idx])
            let name = voices[idx].name
            syncLinkedFrom(voices[idx].id)
            syncParamsToEngine()
            persistMixIfPossible()
            status = statusPrefix == "Pasted DSP to" ? "Pasted DSP to \(name)" : "\(statusPrefix) \(name)"
            return
        }
        if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            preset.apply(to: &stereos[idx])
            let name = stereos[idx].name
            syncParamsToEngine()
            persistMixIfPossible()
            status = statusPrefix == "Pasted DSP to" ? "Pasted DSP to \(name)" : "\(statusPrefix) \(name)"
        }
    }

    private func selectedStripState() -> ChannelStripState? {
        if let voice = voices.first(where: { $0.id == selectedChannelID }) { return voice }
        return stereos.first(where: { $0.id == selectedChannelID })
    }

    private func copyLinkedDSPAndFader(from src: ChannelStripState, to dest: inout ChannelStripState) {
        dest.dspBypass = src.dspBypass
        dest.faderDb = src.faderDb
        dest.autoBiasDb = src.autoBiasDb
        dest.includeInAutoMix = src.includeInAutoMix
        dest.mute = src.mute
        dest.inputGainDb = src.inputGainDb
        dest.eq = src.eq
        dest.para = src.para
        dest.deess = src.deess
        dest.voice = src.voice
        dest.dspOrder = src.dspOrder
    }

    /// Drop links that are no longer adjacent after reorder / id remap.
    func pruneBrokenMonoLinks() {
        let order = displayChannelOrder
        var clear = Set<Int>()
        for voice in voices {
            guard let peer = voice.linkedPeerID else { continue }
            guard let ia = order.firstIndex(of: voice.id),
                  let ib = order.firstIndex(of: peer),
                  abs(ia - ib) == 1,
                  voices.contains(where: { $0.id == peer }) else {
                clear.insert(voice.id)
                clear.insert(peer)
                continue
            }
            if let other = voices.first(where: { $0.id == peer }), other.linkedPeerID != voice.id {
                clear.insert(voice.id)
                clear.insert(peer)
            }
        }
        guard !clear.isEmpty else { return }
        for i in voices.indices where clear.contains(voices[i].id) {
            voices[i].linkedPeerID = nil
        }
    }

    func toggleRecordStandby() {
        if isRecording {
            status = "Recording — meters already show live input. Stop Rec first to leave Standby alone."
            return
        }
        if isRecordStandby {
            stopRecordStandby()
            return
        }
        refreshInputDevices()
        guard voices.contains(where: { $0.inputChannel != nil }) else {
            status = voices.isEmpty
                ? "Use New Track, pick IN 1 / IN 2, then Standby for live meters."
                : "Pick IN 1 / IN 2 on a speaker strip, then Standby for live meters."
            return
        }
        authorizeMicrophone(continueStandbyIfMicAllowed)
    }

    private func continueStandbyIfMicAllowed(_ granted: Bool) {
        guard granted else {
            microphoneSettingsVisible = true
            status = microphoneDeniedStatus()
            return
        }
        microphoneSettingsVisible = false
        if isPlaying {
            engine.stop()
            isPlaying = false
        }
        syncParamsToEngine()
        do {
            try engine.start(
                fromBeginning: false,
                recording: false,
                inputMetering: true,
                inputDeviceUID: selectedInputUID
            )
            isRecordStandby = true
            isPlaying = true
            sampleRate = engine.sampleRate
            status = "Standby · live input meters on armed strips. Record when ready. Monitor mics on your interface."
        } catch {
            status = error.localizedDescription
        }
    }

    func stopRecordStandby() {
        guard isRecordStandby, !isRecording else { return }
        engine.stop()
        isPlaying = false
        isRecordStandby = false
        playheadFrame = engine.currentFrame()
        status = "Standby off."
    }

    func toggleRecord() {
        if isRecording {
            stopRecord()
            return
        }
        refreshInputDevices()
        guard voices.contains(where: { $0.inputChannel != nil }) else {
            status = voices.isEmpty
                ? "Use New Track, pick IN 1 / IN 2, then Record. Monitor through your interface."
                : "Pick IN 1 / IN 2 on a speaker strip, then Record. Monitor through your interface."
            return
        }
        guard voices.contains(where: \.recordsNextTake) else {
            status = ChannelStripState.recordEnableOffStatus
            return
        }
        if protectTakeUntilStop && recordDirectoryOverride == nil {
            status = "Open a PodParlor project before recording."
            return
        }
        authorizeMicrophone(continueRecordIfMicAllowed)
    }

    private func continueRecordIfMicAllowed(_ granted: Bool) {
        guard granted else {
            microphoneSettingsVisible = true
            status = microphoneDeniedStatus()
            return
        }
        microphoneSettingsVisible = false
        syncParamsToEngine()
        ensureSessionFolder()
        guard let folder = sourceFolder else {
            status = "No session folder"
            return
        }
        recordDropouts = 0
        do {
            try engine.start(
                fromBeginning: false,
                recording: true,
                inputMetering: true,
                inputDeviceUID: selectedInputUID,
                recordFolder: folder
            )
            isPlaying = true
            isRecording = true
            isRecordStandby = true
            sampleRate = engine.sampleRate
            status = "Recording \(Int(sampleRate.rounded())) Hz — overwrites from the playhead on armed strips. Monitor mics on your interface, not through TheDecks."
        } catch {
            status = error.localizedDescription
        }
    }

    func stopRecord() {
        onStopRecord?()
        let keepStandby = isRecordStandby
        engine.stop()
        isPlaying = false
        isRecording = false
        frameCount = engine.frameCount
        playheadFrame = engine.currentFrame()
        engine.rebuildPeaks()
        refreshWaveform()
        if let folder = sourceFolder {
            do {
                let written = try engine.writeWorkingTakes(to: folder, channelNames: voices.map(\.name))
                noteWrittenTakes(written)
                let mixURL = MixerMixFile.sidecarURL(in: folder)
                try MixerMixFile.write(MixerMixFile.make(from: self), to: mixURL)
                lastMixURL = mixURL
                engine.deleteRecordingFiles()
                onWorkingTakesWritten?(written.values.map { $0 })
                let place = recordDirectoryOverride == nil ? folder.lastPathComponent : "TheValet"
                let dropouts = engine.recordDropoutCount
                if !engine.recordKeptFiles.isEmpty {
                    status = "Recorded to \(place) · could not load \(engine.recordKeptFiles.joined(separator: ", ")) — kept in the folder; drag it in to use it."
                } else if engine.recordWriteFailures > 0 {
                    status = "Recorded to \(place) · disk write failed during the take (disk full?) — audio may be missing; see record-log.json and your interface backup."
                } else if dropouts > 0 {
                    status = "Recorded to \(place) · \(dropouts) dropout(s) logged in record-log.json — check take vs interface backup. Tape is dry (no EQ on record)."
                } else if recordDirectoryOverride != nil {
                    status = "Recorded to TheValet. The take is a new result. Original files were left as they are."
                } else {
                    status = "Recorded to \(place). Shift-drag the waveform to mute a cough (silence — the show stays this long). Monitor mics on your interface, not through TheDecks."
                }
            } catch {
                status = "Recorded in this window. Export to keep it. Could not write takes: \(error.localizedDescription) Kept the .recording.wav files."
            }
        } else {
            let dropouts = engine.recordDropoutCount
            if dropouts > 0 {
                status = "Recorded in this window · \(dropouts) dropout(s) logged in record-log.json. Export to keep it."
            } else {
                status = "Recorded in this window. Export to keep it. Shift-drag the waveform to mute a cough."
            }
        }
        if keepStandby {
            // Return to metering-only after tape stops.
            continueStandbyIfMicAllowed(true)
            if isRecordStandby, engine.recordDropoutCount == 0, engine.recordKeptFiles.isEmpty, engine.recordWriteFailures == 0 {
                status = "Standby · live meters on. Last take saved when possible."
            }
        } else {
            isRecordStandby = false
        }
    }

    func paintMute(normalizedFrom: Double, to normalizedTo: Double) {
        guard selectedChannelID != ChannelStripState.masterID else {
            status = "Select a strip, then Shift-drag the waveform to silence that span (the show stays this long)."
            return
        }
        guard frameCount > 1 else { return }
        let a = Int((min(normalizedFrom, normalizedTo) * Double(frameCount - 1)).rounded())
        let b = Int((max(normalizedFrom, normalizedTo) * Double(frameCount - 1)).rounded())
        guard b > a else { return }
        let span = MuteSpan(startFrame: a, endFrame: b)
        if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            stereos[idx].muteSpans = MuteSpanStore.adding(span, to: stereos[idx].muteSpans)
        } else if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            voices[idx].muteSpans = MuteSpanStore.adding(span, to: voices[idx].muteSpans)
        }
        syncParamsToEngine()
        persistMixIfPossible()
        status = "Muted that span on \(selectedChannelName) (silence, same length). Option-drag to clear."
    }

    func clearMute(normalizedFrom: Double, to normalizedTo: Double) {
        guard selectedChannelID != ChannelStripState.masterID else {
            status = "Select a speaker strip, then Option-drag to clear a mute."
            return
        }
        guard frameCount > 1 else { return }
        let a = Int((min(normalizedFrom, normalizedTo) * Double(frameCount - 1)).rounded())
        let b = Int((max(normalizedFrom, normalizedTo) * Double(frameCount - 1)).rounded())
        guard b > a else { return }
        let span = MuteSpan(startFrame: a, endFrame: b)
        if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            stereos[idx].muteSpans = MuteSpanStore.removing(span, from: stereos[idx].muteSpans)
        } else if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            voices[idx].muteSpans = MuteSpanStore.removing(span, from: voices[idx].muteSpans)
        }
        syncParamsToEngine()
        persistMixIfPossible()
        status = "Unmuted that span on \(selectedChannelName)."
    }

    private func persistMixIfPossible() {
        guard let folder = sourceFolder else { return }
        let dest = lastMixURL ?? MixerMixFile.sidecarURL(in: folder)
        do {
            try MixerMixFile.write(MixerMixFile.make(from: self), to: dest)
            lastMixURL = dest
        } catch {
            // Keep the paint / record status line; UPDATE MIX still works.
        }
    }

    func setAutoBalanceEnabled(_ enabled: Bool) {
        setAutoMixMode(enabled ? .mix : .off)
    }

    /// Toggle AUTOMIX: engage if off/other, or OFF if already mix.
    func toggleAutoMix() {
        setAutoMixMode(autoMixMode == .mix ? .off : .mix)
    }

    /// Toggle AUTODUCK: engage if off/other, or OFF if already duck.
    func toggleAutoDuck() {
        setAutoMixMode(autoMixMode == .duck ? .off : .duck)
    }

    func setAutoMixMode(_ mode: AutoMixMode) {
        let wasActive = autoMixMode.isActive
        let willActive = mode.isActive
        if willActive && !wasActive {
            autoGainDb = Array(repeating: 0, count: voices.count)
            // Clear legacy bias — baseline is faderDb.
            for i in voices.indices {
                voices[i].autoBiasDb = 0
            }
        } else if !willActive && wasActive {
            // Snap back to manual baselines — do NOT bake ridden auto gain into faders.
            autoGainDb = []
            for i in voices.indices {
                voices[i].autoBiasDb = 0
            }
        }
        autoMixMode = mode
        syncParamsToEngine()
        persistMixIfPossible()
    }

    /// Fader binding: always edits baseline `faderDb`. Auto ride is additive (shown under fader).
    func voiceFaderBinding(at index: Int) -> Binding<Float> {
        Binding(
            get: {
                guard self.voices.indices.contains(index) else { return 0 }
                return self.voices[index].faderDb
            },
            set: { newValue in
                guard self.voices.indices.contains(index) else { return }
                self.voices[index].faderDb = newValue
                self.voices[index].autoBiasDb = 0
                self.syncParamsToEngine()
                self.syncLinkedFrom(self.voices[index].id)
            }
        )
    }

    /// Keep existing strip order, drop missing ids, append new strips at the end.
    func syncChannelOrder() {
        let ids = voices.map(\.id) + stereos.map(\.id)
        var next = channelOrder.filter { ids.contains($0) }
        for id in ids where !next.contains(id) {
            next.append(id)
        }
        channelOrder = next
    }

    func replaceChannelOrderFromCurrentStrips() {
        channelOrder = voices.map(\.id) + stereos.map(\.id)
    }

    func moveChannel(fromID: Int, toID: Int) {
        var order = displayChannelOrder
        guard fromID != toID,
              let from = order.firstIndex(of: fromID),
              let to = order.firstIndex(of: toID) else { return }
        order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        channelOrder = order
        pruneBrokenMonoLinks()
        persistMixIfPossible()
        let name = voices.first(where: { $0.id == fromID })?.name
            ?? stereos.first(where: { $0.id == fromID })?.name
            ?? "strip"
        status = "Moved \(name). Click REORDER again when the order looks right."
    }

    func selectChannel(_ id: Int) {
        selectedChannelID = id
        refreshWaveform()
        syncRTASource()
    }

    func syncRTASource() {
        if selectedChannelID == ChannelStripState.masterID {
            engine.setRTASource(isMusic: false, voiceIndex: 0, isMaster: true)
        } else if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            engine.setRTASource(isMusic: true, voiceIndex: idx, isMaster: false)
        } else if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            engine.setRTASource(isMusic: false, voiceIndex: idx, isMaster: false)
        }
    }

    func refreshWaveform() {
        if selectedChannelID == ChannelStripState.masterID {
            waveformPeaks = engine.waveformPeaks(channelIndex: nil, music: false, masterMix: true, binCount: 900)
        } else if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            waveformPeaks = engine.waveformPeaks(channelIndex: nil, music: true, masterMix: false, stereoIndex: idx, binCount: 900)
        } else if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            waveformPeaks = engine.waveformPeaks(channelIndex: idx, music: false, masterMix: false, binCount: 900)
        } else {
            waveformPeaks = []
        }
        refreshWaveformDetail()
    }

    /// Fine peaks for TimelineWaveformView. Reuses the cached array when the channel and cache have not changed.
    private func refreshWaveformDetail() {
        let generation = engine.waveformCacheGeneration()
        if !isRecording,
           generation == waveformDetailGeneration,
           selectedChannelID == waveformDetailChannelID,
           waveformDetailBinFrames > 0 {
            return
        }
        waveformDetailGeneration = generation
        waveformDetailChannelID = selectedChannelID
        let fine: [Float]
        if selectedChannelID == ChannelStripState.masterID {
            fine = engine.waveformFinePeaks(channelIndex: nil, music: false, masterMix: true)
        } else if let idx = stereos.firstIndex(where: { $0.id == selectedChannelID }) {
            fine = engine.waveformFinePeaks(channelIndex: nil, music: true, masterMix: false, stereoIndex: idx)
        } else if let idx = voices.firstIndex(where: { $0.id == selectedChannelID }) {
            fine = engine.waveformFinePeaks(channelIndex: idx, music: false, masterMix: false)
        } else {
            fine = []
        }
        if fine.isEmpty {
            waveformDetailPeaks = waveformPeaks
            waveformDetailBinFrames = 0
        } else {
            waveformDetailPeaks = fine
            waveformDetailBinFrames = engine.waveformFineBinFrames()
        }
    }

    func seekNormalized(_ t: Double) {
        guard frameCount > 0 else { return }
        let frame = Int((max(0, min(1, t)) * Double(frameCount - 1)).rounded())
        engine.seek(toFrame: frame)
        playheadFrame = frame
    }

    var playheadNormalized: Double {
        guard frameCount > 1 else { return 0 }
        return Double(playheadFrame) / Double(frameCount - 1)
    }

    var selectedChannelName: String {
        if selectedChannelID == ChannelStripState.masterID { return "MASTER" }
        if let s = stereos.first(where: { $0.id == selectedChannelID }) { return s.name }
        if let v = voices.first(where: { $0.id == selectedChannelID }) { return v.name }
        return "—"
    }

    var selectedMuteSpansNormalized: [(Double, Double)] {
        if let s = stereos.first(where: { $0.id == selectedChannelID }) {
            return muteSpansNormalized(s.muteSpans)
        }
        if let v = voices.first(where: { $0.id == selectedChannelID }) {
            return muteSpansNormalized(v.muteSpans)
        }
        return []
    }

    /// Left-to-right strip ids. Does not publish; safe to read in views.
    var displayChannelOrder: [Int] {
        let ids = voices.map(\.id) + stereos.map(\.id)
        var next = channelOrder.filter { ids.contains($0) }
        for id in ids where !next.contains(id) {
            next.append(id)
        }
        return next
    }

    /// Speaker strips then stereo beds, or the user's REORDER layout. Visual overview — not an editor.
    var waveformLanes: [MixerWaveformLane] {
        var lanes: [MixerWaveformLane] = []
        for id in displayChannelOrder {
            if let index = voices.firstIndex(where: { $0.id == id }) {
                let voice = voices[index]
                lanes.append(
                    MixerWaveformLane(
                        id: voice.id,
                        name: voice.name,
                        peaks: engine.waveformPeaks(channelIndex: index, music: false, masterMix: false, binCount: 900),
                        muteSpans: muteSpansNormalized(voice.muteSpans)
                    )
                )
            } else if let index = stereos.firstIndex(where: { $0.id == id }) {
                let bed = stereos[index]
                lanes.append(
                    MixerWaveformLane(
                        id: bed.id,
                        name: bed.name,
                        peaks: engine.waveformPeaks(channelIndex: nil, music: true, masterMix: false, stereoIndex: index, binCount: 900),
                        muteSpans: muteSpansNormalized(bed.muteSpans)
                    )
                )
            }
        }
        return lanes
    }

    private func muteSpansNormalized(_ spans: [MuteSpan]) -> [(Double, Double)] {
        guard frameCount > 1 else { return [] }
        let denom = Double(frameCount - 1)
        return spans.map { (Double($0.startFrame) / denom, Double($0.endFrame) / denom) }
    }

    func loadStripperFolder(_ folder: URL) {
        if refuseIfTakeIsProtected() { return }
        do {
            if isPlaying || isRecording || isRecordStandby {
                engine.stop()
                isPlaying = false
                isRecording = false
                isRecordStandby = false
            }
            let mapped = try StripperFolderLoader.load(folder: folder)
            voices = mapped.speakers.enumerated().map { slot, item in
                var ch = ChannelStripState.voice(slot: slot, speakerNumber: item.number)
                applyNewSpeakerDefaults(to: &ch)
                ch.fileURL = item.url
                return ch
            }
            stereos = mapped.music.enumerated().map { slot, url in
                var bed = ChannelStripState.stereo(slot: slot, name: MixerAudioIO.displayName(url: url))
                bed.fileURL = url
                return bed
            }
            replaceChannelOrderFromCurrentStrips()
            sourceFolder = folder
            busyProgress = 0
            busyProgressLabel = "Importing"
            status = "Importing…"
            try engine.load(
                voiceURLs: voices.map(\.fileURL),
                speakerNumbers: voices.map { $0.speakerNumber ?? ($0.id + 1) },
                stereoURLs: stereos.compactMap(\.fileURL),
                sampleRateHint: nil
            ) { fraction, label in
                Task { @MainActor in
                    self.busyProgress = fraction
                    self.busyProgressLabel = "Importing"
                    self.status = "Importing… \(label)"
                }
            }
            busyProgress = nil
            busyProgressLabel = nil
            sampleRate = engine.sampleRate
            frameCount = engine.frameCount
            playheadFrame = 0
            loungePlayStartFrame = 0
            if let first = voices.first {
                selectedChannelID = first.id
            } else if let firstBed = stereos.first {
                selectedChannelID = firstBed.id
            }
            refreshWaveform()
            syncRTASource()
            syncParamsToEngine()
            let loaded = voices.count + stereos.count
            let spkLabel = voices.isEmpty ? "no speakers" : "\(voices.count) speaker\(voices.count == 1 ? "" : "s")"
            let bedLabel = stereos.isEmpty ? "" : " + \(stereos.count) stereo"
            var line = "Loaded \(loaded) track(s) · \(spkLabel)\(bedLabel) · \(Int(sampleRate)) Hz · \(formatDuration(frames: frameCount, rate: sampleRate))"
            if mapped.skippedSpeakers > 0 {
                line += " · stopped at \(StripperFolderLoader.maxSpeakers) speaker strips"
            }
            if mapped.skippedStereo > 0 {
                line += " · stopped at \(StripperFolderLoader.maxStereo) stereo strips"
            }
            if FileManager.default.fileExists(atPath: MixerMixFile.sidecarURL(in: folder).path) {
                if restoreMixIfPresent(in: folder) {
                    line += " · mix restored"
                } else {
                    line += " · mix file found but could not be read"
                }
            } else if lastMixURL?.deletingLastPathComponent() != folder {
                lastMixURL = nil
            }
            status = line
            if let note = unfinishedRecordingStatus(in: folder) {
                status = note
            }
        } catch MixerError.noTracks {
            busyProgress = nil
            busyProgressLabel = nil
            let audio = (try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: nil
            ))?.filter {
                MixerAudioIO.isSupportedAudioURL($0) && !$0.lastPathComponent.hasPrefix(".")
            } ?? []
            if audio.isEmpty {
                status = MixerError.noTracks.localizedDescription
                return
            }
            importAudioFiles(audio.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }, append: false)
        } catch {
            busyProgress = nil
            busyProgressLabel = nil
            status = error.localizedDescription
        }
    }

    /// Dropped Finder items: mix JSON, Stripper folder, or any audio files.
    func importDroppedURLs(_ urls: [URL]) {
        let unique = Self.dedupeURLs(urls)
        guard !unique.isEmpty else { return }

        if let mix = unique.first(where: { MixerMixFile.isMixFile($0) }) {
            openMixFile(mix)
            return
        }

        let folders = unique.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
        if let folder = folders.first {
            loadStripperFolder(folder)
            return
        }

        let audio = unique.filter { MixerAudioIO.isSupportedAudioURL($0) }
        if audio.isEmpty {
            status = "Drop audio (WAV, AIFF, MP3, M4A…) or a TheStrip _speakers folder."
            return
        }
        importAudioFiles(audio, append: frameCount > 0)
    }

    func importAudioFiles(_ urls: [URL], append: Bool) {
        if refuseIfTakeIsProtected() { return }
        let incoming = Self.dedupeURLs(urls).filter {
            MixerAudioIO.isSupportedAudioURL($0) && !$0.lastPathComponent.hasPrefix(".")
        }
        guard !incoming.isEmpty else {
            status = "Those files aren’t audio Mixer can open."
            return
        }

        if isPlaying || isRecording || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecording = false
            isRecordStandby = false
        }

        var nextVoices = append ? voices : []
        var nextStereos = append ? stereos : []
        var hitCap = false
        var hitStereoCap = false

        for url in incoming {
            if nextVoices.contains(where: { $0.fileURL == url }) { continue }
            if nextStereos.contains(where: { $0.fileURL == url }) { continue }
            if nextVoices.count >= StripperFolderLoader.maxSpeakers,
               nextStereos.count >= StripperFolderLoader.maxStereo {
                hitCap = true
                hitStereoCap = true
                break
            }

            let wantsStereo = MixerAudioIO.isStereoFile(url: url)
            if wantsStereo {
                if nextStereos.count < StripperFolderLoader.maxStereo {
                    var bed = ChannelStripState.stereo(
                        slot: nextStereos.count,
                        name: pendingStripName(for: url) ?? MixerAudioIO.displayName(url: url)
                    )
                    bed.fileURL = url
                    bed.depotAssetID = assetID(for: url)
                    nextStereos.append(bed)
                } else {
                    hitStereoCap = true
                }
                continue
            }

            if nextVoices.count >= StripperFolderLoader.maxSpeakers {
                hitCap = true
                continue
            }

            let slot = nextVoices.count
            var ch = ChannelStripState.voice(
                slot: slot,
                speakerNumber: slot + 1,
                name: pendingStripName(for: url) ?? MixerAudioIO.displayName(url: url)
            )
            applyNewSpeakerDefaults(to: &ch)
            ch.fileURL = url
            ch.depotAssetID = assetID(for: url)
            nextVoices.append(ch)
        }

        guard !nextVoices.isEmpty || !nextStereos.isEmpty else {
            status = "No tracks to load."
            return
        }

        let startedVoices = append ? voices.count : 0
        let startedStereos = append ? stereos.count : 0
        if nextVoices.count == startedVoices, nextStereos.count == startedStereos {
            if hitStereoCap {
                status = "Mixer already has \(StripperFolderLoader.maxStereo) stereo strips."
            } else {
                status = hitCap
                    ? "Mixer already has \(StripperFolderLoader.maxSpeakers) speaker strips."
                    : "Those tracks are already on the mixer."
            }
            return
        }

        // Re-index ids so strips stay 0..<n after append.
        var oldVoiceIDToSlot: [Int: Int] = [:]
        for i in nextVoices.indices {
            oldVoiceIDToSlot[nextVoices[i].id] = i
        }
        for i in nextVoices.indices {
            let url = nextVoices[i].fileURL
            let name = nextVoices[i].name
            let kept = nextVoices[i]
            var ch = ChannelStripState.voice(slot: i, speakerNumber: kept.speakerNumber ?? (i + 1), name: name)
            ch.fileURL = url
            ch.depotAssetID = kept.depotAssetID
            ch.mute = kept.mute
            ch.solo = kept.solo
            ch.dspBypass = kept.dspBypass
            ch.faderDb = kept.faderDb
            ch.autoBiasDb = kept.autoBiasDb
            ch.includeInAutoMix = kept.includeInAutoMix
            ch.pan = kept.pan
            ch.inputGainDb = kept.inputGainDb
            ch.eq = kept.eq
            ch.para = kept.para
            ch.deess = kept.deess
            // A strip that was already on the desk keeps the De-Ess the user saved.
            // A strip this import just added gets the Lounge default again after the rebuild.
            if i >= startedVoices {
                applyNewSpeakerDefaults(to: &ch)
            }
            ch.voice = kept.voice
            ch.dspOrder = kept.dspOrder
            ch.inputChannel = kept.inputChannel
            ch.recordEnabled = kept.recordEnabled
            ch.muteSpans = kept.muteSpans
            ch.timelineTakes = kept.timelineTakes
            ch.noiseReductionEnabled = kept.noiseReductionEnabled
            ch.noiseReductionPosition = kept.noiseReductionPosition
            if let peer = kept.linkedPeerID {
                ch.linkedPeerID = oldVoiceIDToSlot[peer]
            }
            nextVoices[i] = ch
        }
        for i in nextStereos.indices {
            let kept = nextStereos[i]
            var bed = ChannelStripState.stereo(slot: i, name: kept.name)
            bed.fileURL = kept.fileURL
            bed.depotAssetID = kept.depotAssetID
            bed.mute = kept.mute
            bed.solo = kept.solo
            bed.dspBypass = kept.dspBypass
            bed.faderDb = kept.faderDb
            bed.pan = kept.pan
            bed.inputGainDb = kept.inputGainDb
            bed.eq = kept.eq
            bed.para = kept.para
            bed.dspOrder = kept.dspOrder
            bed.muteSpans = kept.muteSpans
            nextStereos[i] = bed
        }

        do {
            voices = nextVoices
            stereos = nextStereos
            if append {
                syncChannelOrder()
            } else {
                replaceChannelOrderFromCurrentStrips()
            }
            pruneBrokenMonoLinks()
            if recordDirectoryOverride == nil, !append || sourceFolder == nil {
                sourceFolder = incoming.first?.deletingLastPathComponent() ?? sourceFolder
            }
            busyProgress = 0
            busyProgressLabel = "Importing"
            status = "Importing…"
            let report: (Double, String) -> Void = { fraction, label in
                Task { @MainActor in
                    self.busyProgress = fraction
                    self.busyProgressLabel = "Importing"
                    self.status = "Importing… \(label)"
                }
            }
            if voices.contains(where: { $0.timelineTakes?.isEmpty == false }) {
                try engine.load(
                    voiceTakes: voices.map { Self.voiceTakeSources(for: $0) },
                    speakerNumbers: voices.map { $0.speakerNumber ?? ($0.id + 1) },
                    stereoURLs: stereos.compactMap(\.fileURL),
                    sampleRateHint: nil,
                    progress: report
                )
            } else {
                try engine.load(
                    voiceURLs: voices.map(\.fileURL),
                    speakerNumbers: voices.map { $0.speakerNumber ?? ($0.id + 1) },
                    stereoURLs: stereos.compactMap(\.fileURL),
                    sampleRateHint: nil,
                    progress: report
                )
            }
            busyProgress = nil
            busyProgressLabel = nil
            sampleRate = engine.sampleRate
            frameCount = engine.frameCount
            playheadFrame = 0
            loungePlayStartFrame = 0
            if !append {
                lastMixURL = nil
                autoMixMode = .off
                autoGainDb = []
            }
            if let first = voices.first {
                selectedChannelID = first.id
            } else if let firstBed = stereos.first {
                selectedChannelID = firstBed.id
            }
            refreshWaveform()
            syncRTASource()
            syncParamsToEngine()
            var line = "Loaded \(voices.count + stereos.count) track(s) · \(Int(sampleRate)) Hz · \(formatDuration(frames: frameCount, rate: sampleRate))"
            if hitStereoCap {
                line += " · stopped at \(StripperFolderLoader.maxStereo) stereo strips"
            }
            if hitCap {
                line += " · stopped at \(StripperFolderLoader.maxSpeakers) speaker strips"
            }
            status = line
            if let folder = sourceFolder, let note = unfinishedRecordingStatus(in: folder) {
                status = note
            }
        } catch {
            busyProgress = nil
            busyProgressLabel = nil
            status = error.localizedDescription
        }
    }

    private static func voiceTakeSources(for voice: ChannelStripState) -> [MixerEngine.VoiceTakeSource] {
        if let takes = voice.timelineTakes, takes.isEmpty == false {
            return takes.compactMap { take in
                guard let url = take.fileURL else { return nil }
                return MixerEngine.VoiceTakeSource(url: url, startFrame: max(0, take.startFrame))
            }
        }
        guard let url = voice.fileURL else { return [] }
        return [MixerEngine.VoiceTakeSource(url: url, startFrame: 0)]
    }

    private static func dedupeURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var out: [URL] = []
        for url in urls {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                out.append(url.standardizedFileURL)
            }
        }
        return out
    }

    func syncParamsToEngine() {
        engine.updateParams(
            voices: voices,
            stereos: stereos,
            masterDb: masterDb,
            autoMixMode: autoMixMode,
            autoDuckMaxAttenuationDb: autoDuckMaxAttenuationDb,
            masterComp: masterComp
        )
        onParametersSynced?()
    }

    /// Timeline playback, not Standby and not Record. The Lounge strip's play icon uses this.
    var loungeTimelinePlaying: Bool {
        isPlaying && !isRecording && !isRecordStandby
    }

    func loungeTransportSeconds(_ frames: Int) -> Double {
        guard sampleRate > 0 else { return 0 }
        return Double(max(0, frames)) / sampleRate
    }

    /// Lounge on-screen Play / Pause. Stays in place. Space uses `loungeTransportSpacebar`.
    /// Standby still only leaves Standby. Record still ends only from here when Space asks.
    func loungeTransportToggle() {
        if isRecording {
            stopRecord()
            return
        }
        if isRecordStandby {
            stopRecordStandby()
            return
        }
        if isPlaying {
            engine.stop()
            isPlaying = false
            playheadFrame = engine.currentFrame()
            status = "Paused · \(formatDuration(frames: playheadFrame, rate: sampleRate))"
            return
        }
        let origin = max(0, playheadFrame)
        syncParamsToEngine()
        onLoungePlaybackWillStart?()
        do {
            try engine.start(fromBeginning: false)
            var model = LoungeTransportModel(playhead: Double(origin), isPlaying: false, playStartTime: Double(loungePlayStartFrame))
            model.play()
            loungePlayStartFrame = Int(model.playStartTime.rounded())
            isPlaying = true
            status = "Playing…"
        } catch {
            status = error.localizedDescription
        }
    }

    /// True while Space is ending a take, so a second delivery of that same key
    /// cannot fall through and start playback.
    private var spacebarEndingTake = false

    /// Lounge Space. Recording still ends the take and leaves the transport stopped.
    /// Standby still leaves Standby. While playing, the Settings preference either
    /// returns to the start or pauses in place. The preference is read at the moment
    /// Space is pressed, and only for playback.
    func loungeTransportSpacebar() {
        if spacebarEndingTake { return }
        if isRecording {
            spacebarEndingTake = true
            defer { spacebarEndingTake = false }
            // A take is recorded with Standby still on. stopRecord() would start
            // the engine again for live meters, and the playhead is already at the
            // end of the take, so that restart (or a second Space) plays from 0:00.
            isRecordStandby = false
            stopRecord()
            if isPlaying {
                engine.stop()
                isPlaying = false
            }
            return
        }
        let behavior = LoungeSpacebarStopSetting.read()
        if isRecordStandby {
            stopRecordStandby()
            return
        }
        if isPlaying, behavior == .returnToStart {
            loungeTransportStop()
            return
        }
        loungeTransportToggle()
    }

    /// Lounge Stop. Leaves Standby. Does not end a take — STOP REC is the only way to do that.
    func loungeTransportStop() {
        guard !isRecording else { return }
        let wasTimeline = loungeTimelinePlaying
        if isRecordStandby {
            stopRecordStandby()
        }
        var frame = playheadFrame
        if wasTimeline {
            engine.stop()
            isPlaying = false
            frame = engine.currentFrame()
            playheadFrame = frame
        }
        var model = LoungeTransportModel(
            playhead: Double(frame),
            isPlaying: wasTimeline,
            playStartTime: Double(loungePlayStartFrame)
        )
        model.stop()
        loungePlayStartFrame = Int(model.playStartTime.rounded())
        parkLoungePlayhead(atFrame: Int(model.playhead.rounded()))
        status = "Stopped · \(formatDuration(frames: playheadFrame, rate: sampleRate))"
    }

    /// Lounge Back to start. Jumps to frame 0 without starting playback. A running play continues from 0.
    func loungeTransportBackToStart() {
        guard !isRecording else { return }
        let playing = loungeTimelinePlaying
        var model = LoungeTransportModel(
            playhead: Double(playheadFrame),
            isPlaying: playing,
            playStartTime: Double(loungePlayStartFrame)
        )
        model.backToStart()
        loungePlayStartFrame = Int(model.playStartTime.rounded())
        engine.seek(toFrame: 0)
        playheadFrame = 0
        if playing {
            status = "Playing…"
        }
    }

    /// Moves the engine playhead without calling `start`. Used by the Lounge strip only.
    private func parkLoungePlayhead(atFrame frame: Int) {
        let target = max(0, frame)
        engine.seek(toFrame: target)
        playheadFrame = engine.currentFrame()
        isPlaying = false
    }

    func togglePlay() {
        if isRecording {
            stopRecord()
            return
        }
        if isRecordStandby {
            stopRecordStandby()
            return
        }
        syncParamsToEngine()
        if isPlaying {
            engine.stop()
            isPlaying = false
            playheadFrame = engine.currentFrame()
            status = "Paused · \(formatDuration(frames: playheadFrame, rate: sampleRate))"
        } else {
            do {
                try engine.start(fromBeginning: false)
                isPlaying = true
                status = "Playing…"
            } catch {
                status = error.localizedDescription
            }
        }
    }

    func restartPlay() {
        if isRecording {
            stopRecord()
            return
        }
        if isRecordStandby {
            stopRecordStandby()
        }
        syncParamsToEngine()
        do {
            try engine.start(fromBeginning: true)
            playheadFrame = 0
            loungePlayStartFrame = 0
            isPlaying = true
            status = "Playing from start…"
        } catch {
            status = error.localizedDescription
        }
    }

    /// Overwrite the current mix file with no naming window.
    /// First time writes `FixerMixer.mix.json` in the `_speakers` folder.
    func updateMix() {
        guard (frameCount > 0 || hasSession), let folder = sourceFolder else {
            status = "Load tracks or start a session before saving a mix."
            return
        }
        let dest = lastMixURL ?? MixerMixFile.sidecarURL(in: folder)
        writeMix(to: dest, verb: "Updated")
    }

    /// Opens a Save panel so you pick the folder and file name for the mix JSON.
    func saveMix() {
        guard (frameCount > 0 || hasSession), let folder = sourceFolder else {
            status = "Load tracks or start a session before saving a mix."
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save Mix"
        panel.message = "Mix settings only (faders, EQ, FX). Audio stays in the WAV files."
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = lastMixURL?.lastPathComponent ?? MixerMixFile.fileName
        panel.directoryURL = lastMixURL?.deletingLastPathComponent() ?? folder
        guard panel.runModal() == .OK, var dest = panel.url else {
            status = "Save cancelled"
            return
        }
        if dest.pathExtension.lowercased() != "json" {
            dest = dest.appendingPathExtension("json")
        }
        writeMix(to: dest, verb: "Saved")
    }

    private func writeMix(to dest: URL, verb: String) {
        busyProgress = 0
        busyProgressLabel = "Saving mix"
        status = "Saving mix…"
        do {
            busyProgress = 0.4
            try MixerMixFile.write(MixerMixFile.make(from: self), to: dest)
            busyProgress = 1
            lastMixURL = dest
            status = "\(verb) mix → \(dest.lastPathComponent)"
        } catch {
            status = "Could not save mix: \(error.localizedDescription)"
        }
        busyProgress = nil
        busyProgressLabel = nil
    }

    /// Open a mix JSON. If it sits in a speakers folder, that folder loads first.
    func openMixFile(_ url: URL) {
        do {
            let doc = try MixerMixFile.read(from: url)
            lastMixURL = url
            let folder = url.deletingLastPathComponent()
            if isStripperSpeakersFolder(folder), sourceFolder != folder || frameCount == 0 {
                loadStripperFolder(folder)
                MixerMixFile.apply(doc, to: self)
                syncParamsToEngine()
                lastMixURL = url
                status = "Loaded folder and mix from \(url.lastPathComponent)"
                return
            }
            guard frameCount > 0 else {
                status = "Drop the _speakers folder first, then load this mix."
                return
            }
            MixerMixFile.apply(doc, to: self)
            syncParamsToEngine()
            status = "Mix loaded from \(url.lastPathComponent)"
        } catch {
            status = "Could not load mix: \(error.localizedDescription)"
        }
    }

    private func isStripperSpeakersFolder(_ folder: URL) -> Bool {
        (try? StripperFolderLoader.load(folder: folder)) != nil
    }

    @discardableResult
    private func restoreMixIfPresent(in folder: URL) -> Bool {
        let url = MixerMixFile.sidecarURL(in: folder)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        do {
            let doc = try MixerMixFile.read(from: url)
            MixerMixFile.apply(doc, to: self)
            syncParamsToEngine()
            lastMixURL = url
            return true
        } catch {
            return false
        }
    }

    func makeExportItems(mixOnly: Bool = false) -> [MixerExportItem] {
        var items: [MixerExportItem] = []
        for (index, voice) in voices.enumerated() {
            items.append(
                MixerExportItem(
                    id: "voice-\(voice.id)",
                    kind: .voice(index),
                    enabled: !mixOnly,
                    name: "\(voice.bounceStemBaseName)_fixed",
                    label: voice.name,
                    role: "Speaker stem"
                )
            )
        }
        for (index, bed) in stereos.enumerated() {
            items.append(
                MixerExportItem(
                    id: "stereo-\(bed.id)",
                    kind: .stereo(index),
                    enabled: !mixOnly,
                    name: "\(bed.bounceStemBaseName)_fixed",
                    label: bed.name,
                    role: index == 0 ? "Music" : "Stereo bed"
                )
            )
        }
        items.append(
            MixerExportItem(
                id: "mix",
                kind: .mix,
                enabled: true,
                name: "mix",
                label: "Complete 2-mix",
                role: "Master bus"
            )
        )
        return items
    }

    func suggestedExportFolder() -> URL {
        if let recordDirectoryOverride {
            let folder = recordDirectoryOverride.appendingPathComponent("bounce", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        if let sourceFolder {
            return sourceFolder.appendingPathComponent("FixerMixer_bounce")
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
    }

    func bounce(items: [MixerExportItem], folder: URL, sampleRate destRate: MixerBounceRate, format: MixerBounceFormat) {
        if refuseIfTakeIsProtected() { return }
        guard !isBouncing else { return }
        guard frameCount > 0 else {
            status = "Load tracks before exporting."
            return
        }
        var voiceFiles: [Int: String] = [:]
        var stereoFiles: [Int: String] = [:]
        var mixFile: String?
        for item in items where item.enabled {
            switch item.kind {
            case .voice(let index):
                voiceFiles[index] = item.name
            case .stereo(let index):
                stereoFiles[index] = item.name
            case .mix:
                mixFile = item.name
            }
        }
        let resolvedRate = destRate.resolved(native: sampleRate)
        let plan = MixerEngine.BounceWritePlan(
            voiceFiles: voiceFiles,
            stereoFiles: stereoFiles,
            mixFile: mixFile,
            sampleRate: destRate == .native ? nil : resolvedRate,
            format: format
        )
        guard !plan.isEmpty else {
            status = "Check at least one output to export."
            return
        }
        isBouncing = true
        if isPlaying || isRecording || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecording = false
            isRecordStandby = false
        }
        status = "Exporting…"
        busyProgress = 0
        busyProgressLabel = "Exporting"
        let prepare = prepareForExport
        Task { @MainActor in
            if let prepare {
                self.status = "Cleaning noise…"
                self.busyProgress = 0
                self.busyProgressLabel = "Cleaning noise"
                do {
                    try await prepare { fraction, label in
                        self.busyProgress = fraction
                        self.busyProgressLabel = label
                        self.status = label
                    }
                } catch {
                    self.isBouncing = false
                    self.busyProgress = nil
                    self.busyProgressLabel = nil
                    self.status = error.localizedDescription
                    return
                }
            }
            guard self.isBouncing else { return }
            self.status = "Exporting…"
            self.busyProgress = 0
            self.busyProgressLabel = "Exporting"
            self.syncParamsToEngine()
            self.startBounce(folder: folder, plan: plan)
        }
    }

    private func startBounce(folder: URL, plan: MixerEngine.BounceWritePlan) {
        Task.detached(priority: .userInitiated) { [engine] in
            do {
                let result = try engine.bounce(to: folder, plan: plan) { fraction in
                    Task { @MainActor in
                        self.busyProgress = fraction
                        self.busyProgressLabel = "Exporting"
                        self.status = String(format: "Exporting… %.0f%%", fraction * 100)
                    }
                }
                await MainActor.run {
                    self.isBouncing = false
                    self.busyProgress = nil
                    self.busyProgressLabel = nil
                    if self.suppressExportReveal {
                        self.status = "Exported \(result.fileCount) file\(result.fileCount == 1 ? "" : "s") into TheValet."
                        self.onBounceFinished?(result.folder)
                    } else {
                        self.status = "Exported \(result.fileCount) file\(result.fileCount == 1 ? "" : "s") → \(result.folder.lastPathComponent)"
                        NSWorkspace.shared.activateFileViewerSelecting([result.folder])
                    }
                }
            } catch {
                await MainActor.run {
                    self.isBouncing = false
                    self.busyProgress = nil
                    self.busyProgressLabel = nil
                    self.status = error.localizedDescription
                }
            }
        }
    }

    private func formatDuration(frames: Int, rate: Double) -> String {
        guard rate > 0 else { return "—" }
        let sec = Double(frames) / rate
        return String(format: "%d:%02d", Int(sec) / 60, Int(sec) % 60)
    }

    func closeMixer() {
        if isRecording { return }
        if isPlaying || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecordStandby = false
        }
        voices = []
        stereos = []
        mixerOpen = false
        if recordDirectoryOverride == nil {
            sourceFolder = nil
        }
        lastMixURL = nil
        frameCount = 0
        playheadFrame = 0
        loungePlayStartFrame = 0
        waveformPeaks = []
        waveformDetailPeaks = []
        waveformDetailBinFrames = 0
        waveformDetailGeneration = -1
        waveformDetailChannelID = .min
        channelOrder = []
        selectedChannelID = ChannelStripState.masterID
        status = "Drop audio, a TheStrip folder, or use New Track to record from your interface."
    }

    /// Writes the take that just stopped into each channel's timeline, then points the strip at that file.
    /// Channels that did not record are left alone, including their saved take list.
    /// A whole-strip save does not append a second copy of audio that is already listed.
    func noteWrittenTakes(_ written: [Int: URL]) {
        let starts = engine.writtenTakeStartFrames()
        let spans = engine.lastWriteWasSpanTakes()
        for (index, url) in written {
            guard voices.indices.contains(index) else { continue }
            if spans {
                var list = voices[index].timelineTakes ?? []
                if voices[index].timelineTakes == nil, let previous = voices[index].fileURL {
                    let previousPath = previous.standardizedFileURL.resolvingSymlinksInPath().path
                    let newPath = url.standardizedFileURL.resolvingSymlinksInPath().path
                    if previousPath != newPath {
                        list.append(
                            ChannelTimelineTake(
                                assetID: voices[index].depotAssetID,
                                fileURL: previous,
                                startFrame: 0
                            )
                        )
                    }
                }
                list.append(
                    ChannelTimelineTake(
                        assetID: nil,
                        fileURL: url,
                        startFrame: max(0, starts[index] ?? 0)
                    )
                )
                voices[index].timelineTakes = list
                voices[index].fileURL = url
            } else if voices[index].timelineTakes == nil && voices[index].fileURL == nil {
                voices[index].timelineTakes = [
                    ChannelTimelineTake(assetID: nil, fileURL: url, startFrame: 0)
                ]
                voices[index].fileURL = url
            } else if voices[index].timelineTakes == nil {
                voices[index].fileURL = url
            }
        }
    }

    /// Test seam. Saves staged takes the way Stop does, without the microphone.
    func saveWorkingTakesForTest() throws {
        guard let folder = sourceFolder else {
            throw MixerError.engine("No session folder")
        }
        let written = try engine.writeWorkingTakes(to: folder, channelNames: voices.map(\.name))
        noteWrittenTakes(written)
    }

    func producerDocument() -> ProducerSessionDocument {
        var tracks: [ProducerDepotTrack] = []
        for voice in voices {
            tracks.append(
                ProducerDepotTrack(
                    assetID: voice.depotAssetID,
                    role: "speaker",
                    speakerNumber: voice.speakerNumber,
                    name: voice.name,
                    takes: persistedTakes(for: voice)
                )
            )
        }
        for bed in stereos {
            tracks.append(
                ProducerDepotTrack(
                    assetID: bed.depotAssetID,
                    role: "stereo",
                    speakerNumber: nil,
                    name: bed.name
                )
            )
        }
        let mix: String
        if voices.isEmpty && stereos.isEmpty {
            mix = ""
        } else if let data = try? MixJSON.encoder.encode(MixerMixFile.make(from: self)) {
            mix = String(decoding: data, as: UTF8.self)
        } else {
            mix = ""
        }
        return ProducerSessionDocument(tracks: tracks, mixJSON: mix)
    }

    private func persistedTakes(for voice: ChannelStripState) -> [ProducerTakePlacement]? {
        guard let takes = voice.timelineTakes else { return nil }
        let placed = takes.compactMap { take -> ProducerTakePlacement? in
            guard let id = take.assetID, id.isEmpty == false else { return nil }
            return ProducerTakePlacement(assetID: id, startFrame: max(0, take.startFrame))
        }
        return placed.isEmpty ? nil : placed
    }

    func restoreProducerDocument(_ document: ProducerSessionDocument, urlForAssetID: (String) -> URL?) {
        if isRecording { return }
        let speakers = document.tracks.filter { $0.role == "speaker" }
        let beds = document.tracks.filter { $0.role == "stereo" }
        // Single-file depot tracks, multi-take lists, and blank speakers all keep
        // the saved speakerNumber (and track order) so mixJSON can match strips.
        restoreTimeline(speakers: speakers, beds: beds, mixJSON: document.mixJSON, urlForAssetID: urlForAssetID)
    }

    func importDepotAudio(_ items: [(url: URL, assetID: String)], append: Bool) {
        importDepotAudio(
            items.map { (url: $0.url, assetID: $0.assetID, stripName: nil as String?) },
            append: append
        )
    }

    func importDepotAudio(_ items: [(url: URL, assetID: String, stripName: String?)], append: Bool) {
        var map: [String: String] = [:]
        var names: [String: String] = [:]
        for item in items {
            let key = item.url.standardizedFileURL.resolvingSymlinksInPath().path
            map[key] = item.assetID
            if let stripName = item.stripName, stripName.isEmpty == false {
                names[key] = stripName
            }
        }
        assetIDsByPath = map
        stripNamesByPath = names
        defer {
            assetIDsByPath = [:]
            stripNamesByPath = [:]
        }
        importAudioFiles(items.map(\.url), append: append)
    }

    /// Renames a strip that still shows `previous` for this depot item.
    /// A strip with any other name was renamed in TheDecks and is left alone.
    /// Does not touch audio, EQ, or the file on disk. No-op while a take is recording.
    func applyDepotStripLabel(assetID: String, previous: String, next: String) {
        if protectTakeUntilStop, isRecording { return }
        guard previous != next else { return }
        var changed = false
        for index in voices.indices where voices[index].depotAssetID == assetID && voices[index].name == previous {
            voices[index].name = next
            changed = true
        }
        for index in stereos.indices where stereos[index].depotAssetID == assetID && stereos[index].name == previous {
            stereos[index].name = next
            changed = true
        }
        if changed {
            onParametersSynced?()
        }
    }

    func retargetTake(from oldURL: URL, to newURL: URL, assetID: String) {
        let old = oldURL.standardizedFileURL.resolvingSymlinksInPath().path
        for index in voices.indices {
            if var takes = voices[index].timelineTakes {
                var changed = false
                for takeIndex in takes.indices {
                    guard let current = takes[takeIndex].fileURL else { continue }
                    if current.standardizedFileURL.resolvingSymlinksInPath().path == old {
                        takes[takeIndex].fileURL = newURL
                        takes[takeIndex].assetID = assetID
                        changed = true
                    }
                }
                if changed {
                    voices[index].timelineTakes = takes
                }
            }
            guard let current = voices[index].fileURL else { continue }
            if current.standardizedFileURL.resolvingSymlinksInPath().path == old {
                voices[index].fileURL = newURL
                voices[index].depotAssetID = assetID
            }
        }
        onParametersSynced?()
    }

    /// Rebuilds every speaker from its saved take list. A missing file is skipped.
    /// The project still opens, and the takes that remain are spliced in list order.
    private func restoreTimeline(
        speakers: [ProducerDepotTrack],
        beds: [ProducerDepotTrack],
        mixJSON: String,
        urlForAssetID: (String) -> URL?
    ) {
        if isPlaying || isRecordStandby {
            engine.stop()
            isPlaying = false
            isRecordStandby = false
        }
        var builtVoices: [ChannelStripState] = []
        var takeFiles: [[MixerEngine.VoiceTakeSource]] = []
        for track in speakers {
            if builtVoices.count >= StripperFolderLoader.maxSpeakers { break }
            let number = track.speakerNumber ?? (builtVoices.count + 1)
            var channel = ChannelStripState.voice(
                slot: builtVoices.count,
                speakerNumber: number,
                name: track.name.isEmpty ? "SPK \(number)" : track.name
            )
            applyNewSpeakerDefaults(to: &channel)
            if let saved = track.takes, saved.isEmpty == false {
                var timeline: [ChannelTimelineTake] = []
                var files: [MixerEngine.VoiceTakeSource] = []
                for take in saved {
                    let url = urlForAssetID(take.assetID)
                    let start = max(0, take.startFrame)
                    timeline.append(ChannelTimelineTake(assetID: take.assetID, fileURL: url, startFrame: start))
                    if let url {
                        files.append(MixerEngine.VoiceTakeSource(url: url, startFrame: start))
                    }
                }
                channel.timelineTakes = timeline
                if let last = timeline.last(where: { $0.fileURL != nil }) {
                    channel.fileURL = last.fileURL
                    channel.depotAssetID = last.assetID
                } else if let first = timeline.first {
                    channel.depotAssetID = first.assetID
                }
                builtVoices.append(channel)
                takeFiles.append(files)
            } else if let id = track.assetID, let url = urlForAssetID(id) {
                channel.fileURL = url
                channel.depotAssetID = id
                channel.timelineTakes = nil
                builtVoices.append(channel)
                takeFiles.append([MixerEngine.VoiceTakeSource(url: url, startFrame: 0)])
            } else if track.assetID == nil {
                builtVoices.append(channel)
                takeFiles.append([])
            }
        }
        var builtBeds: [ChannelStripState] = []
        var bedURLs: [URL] = []
        for track in beds {
            guard builtBeds.count < StripperFolderLoader.maxStereo else { break }
            guard let id = track.assetID, let url = urlForAssetID(id) else { continue }
            var bed = ChannelStripState.stereo(
                slot: builtBeds.count,
                name: track.name.isEmpty ? nil : track.name
            )
            bed.fileURL = url
            bed.depotAssetID = id
            builtBeds.append(bed)
            bedURLs.append(url)
        }
        if builtVoices.isEmpty && builtBeds.isEmpty && mixJSON.isEmpty {
            closeMixer()
            return
        }
        do {
            try engine.load(
                voiceTakes: takeFiles,
                speakerNumbers: builtVoices.map { $0.speakerNumber ?? ($0.id + 1) },
                stereoURLs: bedURLs,
                sampleRateHint: nil
            )
            voices = builtVoices
            stereos = builtBeds
            mixerOpen = true
            lastMixURL = nil
            autoMixMode = .off
            autoGainDb = []
            replaceChannelOrderFromCurrentStrips()
            pruneBrokenMonoLinks()
            sampleRate = engine.sampleRate
            frameCount = engine.frameCount
            playheadFrame = 0
            loungePlayStartFrame = 0
            if frameCount == 0 {
                refreshInputDevices()
                adoptInterfaceSampleRateIfEmpty()
            }
            if let first = voices.first {
                selectedChannelID = first.id
            } else if let firstBed = stereos.first {
                selectedChannelID = firstBed.id
            }
            refreshWaveform()
            syncRTASource()
            syncParamsToEngine()
            applyMixJSON(mixJSON)
            status = "Loaded \(voices.count + stereos.count) track(s) · \(Int(sampleRate)) Hz · \(formatDuration(frames: frameCount, rate: sampleRate))"
        } catch {
            status = error.localizedDescription
        }
    }

    func applyMixSettings(from url: URL) {
        if refuseIfTakeIsProtected() { return }
        do {
            let doc = try MixerMixFile.read(from: url)
            MixerMixFile.apply(doc, to: self)
            syncParamsToEngine()
            status = "Mix loaded from \(url.lastPathComponent)"
        } catch {
            status = "Could not load mix: \(error.localizedDescription)"
        }
    }

    func applyMixJSON(_ json: String) {
        guard let data = json.data(using: .utf8), !json.isEmpty,
              let doc = try? JSONDecoder().decode(MixerMixFile.Document.self, from: data) else { return }
        MixerMixFile.apply(doc, to: self)
        syncParamsToEngine()
    }

    private func assetID(for url: URL) -> String? {
        assetIDsByPath[url.standardizedFileURL.resolvingSymlinksInPath().path]
    }

    private func pendingStripName(for url: URL) -> String? {
        stripNamesByPath[url.standardizedFileURL.resolvingSymlinksInPath().path]
    }

    private func refuseIfTakeIsProtected() -> Bool {
        guard protectTakeUntilStop, isRecording else { return false }
        status = "Stop the take before changing the session. Back to Lounge will not stop it."
        return true
    }

    func openMicrophoneSettings() {
        microphoneAccess.openSettings()
    }

    private func authorizeMicrophone(_ proceed: @escaping (Bool) -> Void) {
        switch MicrophoneGate.decide(
            status: microphoneAccess.status(),
            appName: permissionAppName,
            suiteName: permissionSuiteName
        ) {
        case .proceed:
            microphoneSettingsVisible = false
            proceed(true)
        case .denied(let message):
            microphoneSettingsVisible = true
            status = message
        case .request:
            microphoneAccess.requestAccess { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.microphoneSettingsVisible = false
                        proceed(true)
                    } else {
                        self.microphoneSettingsVisible = true
                        self.status = DeckStatusCopy.microphoneDenied(
                            appName: self.permissionAppName,
                            suiteName: self.permissionSuiteName
                        )
                    }
                }
            }
        }
    }

    private func microphoneDeniedStatus() -> String {
        DeckStatusCopy.microphoneDenied(appName: permissionAppName, suiteName: permissionSuiteName)
    }
}

struct MicrophoneAccess {
    var status: () -> AVAuthorizationStatus
    var requestAccess: (@escaping (Bool) -> Void) -> Void
    var openSettings: () -> Void

    @MainActor
    static let live = MicrophoneAccess(
        status: { AVCaptureDevice.authorizationStatus(for: .audio) },
        requestAccess: { handler in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                handler(granted)
            }
        },
        openSettings: { _ = MicrophoneSettings.open() }
    )
}

enum MicrophoneSettings {
    static let paneURLs: [URL] = [
        URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Microphone"),
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"),
    ].compactMap { $0 }

    @discardableResult
    static func open(using opener: (URL) -> Bool = { NSWorkspace.shared.open($0) }) -> Bool {
        for url in paneURLs {
            if opener(url) { return true }
        }
        return false
    }
}

enum MicrophoneGate: Equatable {
    case proceed
    case request
    case denied(String)

    static func decide(status: AVAuthorizationStatus, appName: String, suiteName: String = "ClubPod") -> MicrophoneGate {
        switch status {
        case .authorized:
            return .proceed
        case .notDetermined:
            return .request
        case .denied, .restricted:
            return .denied(DeckStatusCopy.microphoneDenied(appName: appName, suiteName: suiteName))
        @unknown default:
            return .request
        }
    }
}

private enum MixJSON {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
}

/// One strip in the stacked ALL TRACKS waveform view.
struct MixerWaveformLane: Identifiable, Equatable {
    var id: Int
    var name: String
    var peaks: [Float]
    var muteSpans: [(Double, Double)]

    static func == (lhs: MixerWaveformLane, rhs: MixerWaveformLane) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.peaks == rhs.peaks
            && lhs.muteSpans.count == rhs.muteSpans.count
            && zip(lhs.muteSpans, rhs.muteSpans).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }
}

struct StripperSpeakerFile: Equatable {
    var number: Int
    var url: URL
}

enum StripperFolderLoader {
    static let maxSpeakers = 8
    static let maxStereo = 2

    static func load(folder: URL) throws -> (speakers: [StripperSpeakerFile], music: [URL], skippedSpeakers: Int, skippedStereo: Int) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw MixerError.notAFolder
        }
        let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "wav" }

        var byNumber: [Int: URL] = [:]
        var beds: [URL] = []
        var skippedSpeakers = 0
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent.lowercased()
            if name.contains("music") || name.contains("sfx") {
                beds.append(file)
                continue
            }
            guard name.contains("speaker") else { continue }
            let digits = name.replacingOccurrences(of: #"\D+"#, with: " ", options: .regularExpression)
            let parts = digits.split(separator: " ").compactMap { Int($0) }
            if let n = parts.last, (1...maxSpeakers).contains(n) {
                byNumber[n] = file
            } else if let n = parts.last, n > maxSpeakers {
                skippedSpeakers += 1
            }
        }
        beds.sort { a, b in
            let an = a.deletingPathExtension().lastPathComponent.lowercased()
            let bn = b.deletingPathExtension().lastPathComponent.lowercased()
            let am = an.contains("music")
            let bm = bn.contains("music")
            if am != bm { return am && !bm }
            return an.localizedStandardCompare(bn) == .orderedAscending
        }
        let skippedStereo = max(0, beds.count - maxStereo)
        beds = Array(beds.prefix(maxStereo))
        let speakers = byNumber.keys.sorted().map { StripperSpeakerFile(number: $0, url: byNumber[$0]!) }
        if speakers.isEmpty && beds.isEmpty {
            throw MixerError.noTracks
        }
        return (speakers, beds, skippedSpeakers, skippedStereo)
    }
}

enum MixerError: LocalizedError {
    case notAFolder
    case noTracks
    case loadFailed(String)
    case engine(String)
    case mixFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAFolder: return "Drop audio files, or a TheStrip _speakers folder."
        case .noTracks: return "No audio tracks found in that folder."
        case .loadFailed(let m): return "Could not load audio: \(m)"
        case .engine(let m): return m
        case .mixFailed(let m): return m
        }
    }
}
