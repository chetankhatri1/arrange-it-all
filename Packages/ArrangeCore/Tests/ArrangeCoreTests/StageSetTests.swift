import Testing
import ArrangeCore

// Strip entries: window-server numbers, front window first, and each window's owning pid.
private func entry(_ windows: (Int, Int32)...) -> StripEntry {
    StripEntry(windowIDs: windows.map(\.0), ownerPIDs: windows.map(\.1))
}

@Test func theSetHoldingTheMostSavedWindowsIsBroughtBack() {
    let entries = [entry((1, 10), (2, 10)), entry((3, 20), (4, 20), (5, 30))]
    #expect(setEntryToBringBack(entries: entries, savedNumbers: [3, 5, 1], layoutPIDs: [10, 20, 30]) == 1)
}

@Test func withoutSavedNumbersTheSetWithTheMostLayoutAppsIsBroughtBack() {
    let entries = [entry((1, 20), (2, 20)), entry((3, 20), (4, 30)), entry((5, 99))]
    #expect(setEntryToBringBack(entries: entries, savedNumbers: [], layoutPIDs: [20, 30]) == 1)
}

@Test func noSetIsBroughtBackWhenNoEntryHoldsALayoutApp() {
    #expect(setEntryToBringBack(entries: [entry((5, 99))], savedNumbers: [7], layoutPIDs: [20]) == nil)
    #expect(setEntryToBringBack(entries: [], savedNumbers: [], layoutPIDs: [20]) == nil)
}

@Test func toAddAWindowPreferTheEntryWhoseFrontWindowIsSaved() {   // Shift-click adds only the front window
    let entries = [entry((7, 10), (8, 10)), entry((9, 10))]
    #expect(entryToAdd(pid: 10, entries: entries, savedNumbers: [9]) == 1)
}

@Test func toAddAWindowAnyEntryFrontedByTheAppWillDo() {
    let entries = [entry((1, 20), (7, 10)), entry((8, 10), (2, 20))]
    #expect(entryToAdd(pid: 10, entries: entries, savedNumbers: [7]) == 1)
}

@Test func anEntryFrontedByAnotherAppIsNeverUsedToAdd() {
    #expect(entryToAdd(pid: 10, entries: [entry((1, 20), (7, 10))], savedNumbers: [7]) == nil)
    #expect(entryToAdd(pid: 10, entries: [entry()], savedNumbers: []) == nil)
}

@Test func addingOnOneDisplayIgnoresTheOtherDisplaysStrip() {   // review #3: a restore across desktops works one display at a time
    let entries = [StripEntry(windowIDs: [50], ownerPIDs: [7], displayID: "dell"),
                   StripEntry(windowIDs: [60], ownerPIDs: [7], displayID: "laptop")]
    #expect(entryToAdd(pid: 7, entries: entries, savedNumbers: [], display: "laptop") == 1)
    #expect(entryToAdd(pid: 7, entries: entries, savedNumbers: [], display: "laptop2") == nil)
    #expect(entryToAdd(pid: 7, entries: entries, savedNumbers: []) == 0)
}
