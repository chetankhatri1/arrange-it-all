import Testing
import ArrangeCore

/// Feeds the events to a fresh sweep and returns its steps, one per event.
private func run(_ events: [SweepEvent]) -> [SweepStep] {
    var sweep = DesktopSweep()
    return events.map { sweep.next($0) }
}

@Test func homeThreeOfFour() {   // the owner's 43": main desktop is the third of four
    #expect(run([.start, .moved, .moved, .edge, .visited, .moved, .visited, .moved, .visited, .moved, .visited, .edge, .moved]) == [
        .press(.left), .press(.left), .press(.left), .visit(position: 1),
        .press(.right), .visit(position: 2), .press(.right), .visit(position: 3), .press(.right), .visit(position: 4),
        .press(.right), .press(.left), .finished(count: 4, home: 3),
    ])
}

@Test func oneDesktop() {   // the docked laptop: both keys change nothing
    #expect(run([.start, .edge, .visited, .edge]) == [.press(.left), .visit(position: 1), .press(.right), .finished(count: 1, home: 1)])
}

@Test func homeFirstOfTwo() {
    #expect(run([.start, .edge, .visited, .moved, .visited, .edge, .moved]) == [
        .press(.left), .visit(position: 1), .press(.right), .visit(position: 2), .press(.right), .press(.left),
        .finished(count: 2, home: 1),
    ])
}

@Test func anEdgeOnTheWayBackLosesTrack() {
    let steps = run([.start, .moved, .moved, .edge, .visited, .moved, .visited, .moved, .visited, .moved, .visited, .edge, .edge])
    #expect(steps.last == .stopped(.lostTrack))
}

@Test func seventeenDesktopsIsTooMany() {
    // Sixteen moves to the left means at least 17 desktops.
    let left = run([.start] + Array(repeating: .moved, count: 16))
    #expect(left.dropLast().allSatisfy { $0 == .press(.left) })
    #expect(left.last == .stopped(.tooManyDesktops))

    // The same going right: a 17th desktop is never visited.
    let right = run([.start, .edge, .visited] + Array(repeating: [SweepEvent.moved, .visited], count: 15).flatMap { $0 } + [.moved])
    #expect(right.last == .stopped(.tooManyDesktops))
    #expect(!right.contains(.visit(position: 17)))
}

@Test func aStoppedOrFinishedSweepStaysThatWay() {
    var sweep = DesktopSweep()
    for event in [SweepEvent.start, .edge, .visited, .edge] { _ = sweep.next(event) }
    #expect(sweep.next(.moved) == .finished(count: 1, home: 1))
}

@Test func aSwitchThatDidNotSettleStillCountsAsAStep() {   // review #1: else the screen is left a desktop away
    var offset = SweepOffset()
    offset.record(.moved, key: .right)
    offset.record(.stopped(.didNotLand), key: .right)
    #expect(offset.steps == 2)
    #expect(offset.known)
}

@Test func onlyMovesAndUnsettledSwitchesCount() {
    var offset = SweepOffset()
    for result in [PressResult.edge, .stopped(.userTookOver), .stopped(.lostTrack), .stopped(.unexpectedDesktopChange)] {
        offset.record(result, key: .left)
    }
    #expect(offset.steps == 0)
    offset.record(.jumped, key: .left)
    #expect(!offset.known)
}
