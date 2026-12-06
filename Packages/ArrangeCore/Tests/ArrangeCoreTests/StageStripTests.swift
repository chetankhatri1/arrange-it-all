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

@Test func stripEntryMatchesTitleWithoutTheAppName() {   // the strip drops " - Google Chrome"
    let entries = ["Notes", "FreeAgent : Settings", "Inbox (3) - Gm…ail.com"]
    #expect(stripEntriesToStage(entryTitles: entries, appWindowTitles: [["FreeAgent : Settings - Google Chrome"]]) == [1])
    #expect(stripEntriesToStage(entryTitles: entries, appWindowTitles: [["Inbox (3) - Gmail - me@mail.com - Google Chrome"]]) == [2])
}
