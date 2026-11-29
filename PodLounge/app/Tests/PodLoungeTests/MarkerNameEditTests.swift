import Foundation
import Testing
@testable import PodLoungeCore

@Test func addMarkerOpensTheNameOnThatMarker() {
    let document = TrimmerDocument.empty
    let firstID = UUID()
    let first = document.addingMarkerForEdit(at: 3, id: firstID)
    #expect(first.edit.draft == "Marker")
    #expect(first.edit.markerID == firstID)
    #expect(first.document.markers.count == 1)
    #expect(first.document.markers[0].id == firstID)
    #expect(first.document.markers[0].title == "Marker")
    #expect(abs(first.document.markers[0].time - 3) < 0.000_1)

    let secondID = UUID()
    let second = first.document.addingMarkerForEdit(at: 3, id: secondID)
    #expect(second.edit.draft == "Marker 2")
    #expect(second.edit.markerID == secondID)
    #expect(second.edit.markerID != first.edit.markerID)
    #expect(second.document.markers.count == 2)
    let added = second.document.markers.first { $0.id == secondID }
    #expect(added?.title == "Marker 2")

    let renamed = second.document.renamingMarker(
        id: secondID,
        title: TrimmerDocument.committedMarkerTitle("Intro")
    )
    #expect(renamed.markers.first { $0.id == secondID }?.title == "Intro")
    #expect(renamed.markers.first { $0.id == firstID }?.title == "Marker")

    let blank = renamed.renamingMarker(
        id: secondID,
        title: TrimmerDocument.committedMarkerTitle("   ")
    )
    #expect(blank.markers.first { $0.id == secondID }?.title == "Marker")
    #expect(TrimmerDocument.committedMarkerTitle("") == "Marker")

    let moved = blank.movingMarker(id: firstID, to: 8)
    #expect(abs((moved.markers.first { $0.id == firstID }?.time ?? -1) - 8) < 0.000_1)
    let deleted = moved.removingMarkers(ids: [firstID])
    #expect(deleted.markers.contains { $0.id == firstID } == false)
    #expect(deleted.markers.contains { $0.id == secondID })
    #expect(deleted.markers.first { $0.id == secondID }?.title == "Marker")
}
