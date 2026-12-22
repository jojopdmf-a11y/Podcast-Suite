import Foundation
import Testing
@testable import PodProducerKit

private func privateMeterDefaults() -> (suite: String, defaults: UserDefaults) {
    let suite = "podproducer.meter-mode-test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (suite, defaults)
}

private func deleteMeterDefaults(_ suite: String, _ defaults: UserDefaults) {
    defaults.removePersistentDomain(forName: suite)
    defaults.synchronize()
    let plist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/\(suite).plist")
    try? FileManager.default.removeItem(at: plist)
}

@Test func masterCompressorMeterDefaultsToGainReduction() {
    let (suite, defaults) = privateMeterDefaults()
    defer { deleteMeterDefaults(suite, defaults) }
    #expect(MasterCompressorMeterMode.defaultMode == MasterCompressorMeterMode.gr)
    #expect(MasterCompressorMeterMode.read(from: defaults) == 0)
    #expect(defaults.object(forKey: MasterCompressorMeterMode.defaultsKey) == nil)
}

@Test func masterCompressorMeterKeepsOutAndInAfterAChange() {
    let (suite, defaults) = privateMeterDefaults()
    defer { deleteMeterDefaults(suite, defaults) }

    MasterCompressorMeterMode.apply(MasterCompressorMeterMode.out, to: defaults)
    #expect(MasterCompressorMeterMode.read(from: defaults) == 1)
    #expect(defaults.integer(forKey: MasterCompressorMeterMode.defaultsKey) == 1)

    MasterCompressorMeterMode.apply(MasterCompressorMeterMode.inn, to: defaults)
    #expect(MasterCompressorMeterMode.read(from: defaults) == 2)
    #expect(defaults.integer(forKey: MasterCompressorMeterMode.defaultsKey) == 2)

    MasterCompressorMeterMode.apply(MasterCompressorMeterMode.gr, to: defaults)
    #expect(MasterCompressorMeterMode.read(from: defaults) == 0)
    #expect(defaults.integer(forKey: MasterCompressorMeterMode.defaultsKey) == 0)
}

@Test func readingTheMeterDefaultDoesNotCreateTheKey() {
    let (suite, defaults) = privateMeterDefaults()
    defer { deleteMeterDefaults(suite, defaults) }
    #expect(MasterCompressorMeterMode.read(from: defaults) == MasterCompressorMeterMode.gr)
    MasterCompressorMeterMode.apply(MasterCompressorMeterMode.gr, to: defaults)
    #expect(defaults.object(forKey: MasterCompressorMeterMode.defaultsKey) == nil)
}

@Test func unknownMeterValuesReturnToGainReduction() {
    let (suite, defaults) = privateMeterDefaults()
    defer { deleteMeterDefaults(suite, defaults) }
    defaults.set(9, forKey: MasterCompressorMeterMode.defaultsKey)
    #expect(MasterCompressorMeterMode.read(from: defaults) == MasterCompressorMeterMode.gr)
}
