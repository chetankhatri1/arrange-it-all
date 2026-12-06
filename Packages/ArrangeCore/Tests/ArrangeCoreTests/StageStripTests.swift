import Testing
import ArrangeCore

@Test func stripEntryMatchesExactOrMiddleTruncatedTitle() {
    let entries = ["Notes", "(1290) Anthropic Says You Don'…ymore (Do This Now) - YouTube", "Inbox - Gmail"]
    let apps = [["Some other window", "(1290) Anthropic Says You Don't Need It Anymore (Do This Now) - YouTube"],
                ["Notes"]]
    #expect(stripEntriesToStage(entryTitles: entries, appWindowTitles: apps) == [1, 0])
}

@Test func eachEntryIsStagedOnceAndUnmatchedAppsAreSkipped() {
    let entries = ["Work - Google Chrome"]
    let apps = [["Work - Google Chrome"], ["Work - Google Chrome"], ["Nothing like it"]]
    #expect(stripEntriesToStage(entryTitles: entries, appWindowTitles: apps) == [0])
    #expect(stripEntriesToStage(entryTitles: ["Ab…yz"], appWindowTitles: [["Abyz"]]) == [])   // too short to be that truncation
}
