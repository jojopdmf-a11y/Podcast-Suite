import Foundation

/// Named snapshot of one channel’s processing. Mix, routing, and noise reduction stay off this type.
struct ChannelDSPPreset: Codable, Equatable, Identifiable {
    var id: String { name }
    var name: String
    var inputGainDb: Float
    var dspBypass: Bool
    var eq: ChannelEQ
    var para: ChannelParaEQ
    var deess: ChannelDeEsser
    var voice: VoiceFX
    var dspOrder: [ChannelDSPSlot]

    static func capture(from channel: ChannelStripState, name: String) -> ChannelDSPPreset {
        ChannelDSPPreset(
            name: name,
            inputGainDb: channel.inputGainDb,
            dspBypass: channel.dspBypass,
            eq: channel.eq,
            para: channel.para,
            deess: channel.deess,
            voice: channel.voice,
            dspOrder: channel.dspOrder
        )
    }

    /// Applies processing only. Stereo beds keep voice-only processors and a stereo-safe order.
    func apply(to channel: inout ChannelStripState) {
        channel.inputGainDb = inputGainDb
        channel.clampInputGain()
        channel.dspBypass = dspBypass
        channel.eq = eq
        channel.para = para
        if channel.isStereo {
            channel.dspOrder = Self.stereoSafeOrder(dspOrder)
        } else {
            channel.deess = deess
            channel.voice = voice
            channel.dspOrder = dspOrder.isEmpty ? ChannelDSPSlot.voiceDefault : dspOrder
        }
    }

    static func stereoSafeOrder(_ order: [ChannelDSPSlot]) -> [ChannelDSPSlot] {
        let kept = order.filter { ChannelDSPSlot.musicDefault.contains($0) }
        return kept.isEmpty ? ChannelDSPSlot.musicDefault : kept
    }
}

/// Named JSON presets. Tests pass a temp directory and delete it afterward.
struct ChannelDSPPresetStore {
    let directory: URL

    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PodParlor/ChannelPresets", isDirectory: true)
    }

    init(directory: URL = ChannelDSPPresetStore.defaultDirectory) {
        self.directory = directory
    }

    func list() -> [ChannelDSPPreset] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        let decoder = JSONDecoder()
        var presets: [ChannelDSPPreset] = []
        for url in files where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let preset = try? decoder.decode(ChannelDSPPreset.self, from: data),
                  preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            else { continue }
            presets.append(preset)
        }
        return presets.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func save(_ preset: ChannelDSPPreset) throws {
        let trimmed = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            throw ChannelDSPPresetStoreError.emptyName
        }
        var stored = preset
        stored.name = trimmed
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(stored)
        try data.write(to: fileURL(for: trimmed), options: .atomic)
    }

    func delete(named name: String) throws {
        let url = fileURL(for: name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    func fileURL(for name: String) -> URL {
        directory.appendingPathComponent("\(Self.fileStem(for: name)).json")
    }

    static func fileStem(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.'()[]"))
        let mapped = String(trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : Character("_") })
        var stem = mapped
        while stem.contains("__") { stem = stem.replacingOccurrences(of: "__", with: "_") }
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: "._ "))
        if stem.isEmpty { stem = "Preset" }
        if stem.count > 80 { stem = String(stem.prefix(80)) }
        return stem
    }
}

enum ChannelDSPPresetStoreError: Error {
    case emptyName
}
