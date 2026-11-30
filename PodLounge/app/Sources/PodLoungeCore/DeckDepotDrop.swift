import Foundation

/// Rules for dropping a Valet row onto TheDecks.
/// Same idea as Add Selected: a real asset id, and not while a take is recording.
public enum DeckDepotDrop {
    public static func canAdd(assetID: String?, isRecording: Bool) -> Bool {
        guard isRecording == false, let assetID else { return false }
        return assetID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}
