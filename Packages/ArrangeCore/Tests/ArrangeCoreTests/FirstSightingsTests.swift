import Testing
import ArrangeCore

@Test func aWindowSeenOnTwoDesktopsIsSavedOnce() {   // "Assign to: All Desktops" shows it on every visit
    #expect(firstSightings([5, nil, 7, 5, nil]) == [0, 1, 2, 4])
}
