import Testing
import ArrangeCore

@Test func aWindowSeenOnTwoDesktopsIsSavedOnce() {   // "Assign to: All Desktops" shows it on every visit
    #expect(firstSightings([5, nil, 7, 5, nil]) == [0, 1, 2, 4])
}

@Test func aWindowSeenOnSeveralDesktopsIsKnownToBeOnEveryDesktop() {   // review #5
    #expect(seenMoreThanOnce([7, 8, 7, nil, nil, 9, 7]) == [7])
    #expect(seenMoreThanOnce([1, 2, nil]).isEmpty)
}
