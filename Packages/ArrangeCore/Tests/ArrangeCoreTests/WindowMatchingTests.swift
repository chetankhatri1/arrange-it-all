import CoreGraphics
import Testing
import ArrangeCore

private func saved(_ app: String, _ title: String, _ index: Int, appName: String? = nil) -> SavedWindow {
    SavedWindow(bundleID: app, appName: appName ?? app, title: title, indexInApp: index, screenID: "mbp", relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false)
}
private func live(_ id: Int, _ app: String, _ title: String, _ index: Int) -> LiveWindow {
    LiveWindow(id: id, bundleID: app, title: title, indexInApp: index, isMinimized: false)
}

@Test func exactTitlesMatchFirst() {
    let result = matchWindows(saved: [saved("chrome", "Inbox", 0), saved("chrome", "Docs", 1)],
                              live: [live(10, "chrome", "Docs", 0), live(11, "chrome", "Inbox", 1)])
    #expect(result == WindowMatches(matches: [WindowMatch(savedIndex: 0, liveID: 11), WindowMatch(savedIndex: 1, liveID: 10)], unmatchedSaved: []))
}

@Test func closeTitleMatchesAfterAppSuffixAndTabChanges() {
    let result = matchWindows(saved: [saved("chrome", "Inbox (3) - Gmail - Google Chrome", 0, appName: "Google Chrome")],
                              live: [live(1, "chrome", "Calendar - Google Chrome", 0), live(2, "chrome", "Inbox (5) - Gmail - Google Chrome", 1)])
    #expect(result.matches == [WindowMatch(savedIndex: 0, liveID: 2)])
}

@Test func indexOrderMatchesWhatTitlesCannot() {
    let result = matchWindows(saved: [saved("term", "zsh", 0), saved("term", "zsh", 1), saved("term", "vim notes", 2)],
                              live: [live(1, "term", "bash", 0), live(2, "term", "python", 1)])
    #expect(result == WindowMatches(matches: [WindowMatch(savedIndex: 0, liveID: 1), WindowMatch(savedIndex: 1, liveID: 2)], unmatchedSaved: [2]))
}

@Test func otherAppsNeverMatch() {
    #expect(matchWindows(saved: [saved("a", "Notes", 0)], live: [live(1, "b", "Notes", 0)]) == WindowMatches(matches: [], unmatchedSaved: [0]))
}

@Test func extraLiveWindowsAreLeftAlone() {
    let result = matchWindows(saved: [saved("a", "One", 0)], live: [live(1, "a", "Two", 0), live(2, "a", "One", 1)])
    #expect(result == WindowMatches(matches: [WindowMatch(savedIndex: 0, liveID: 2)], unmatchedSaved: []))
}

@Test func closeTitleTieGoesToLowestIndex() {
    let result = matchWindows(saved: [saved("a", "q3 report draft", 0)],
                              live: [live(1, "a", "q3 report v2", 1), live(2, "a", "q3 report v2", 0)])
    #expect(result.matches == [WindowMatch(savedIndex: 0, liveID: 2)])
}

@Test func stackingOrderFlipMatchesByWindowNumber() {   // tabs changed in both windows, and the other one is in front now
    let saved = [SavedWindow(bundleID: "chrome", appName: "Google Chrome", title: "Gmail", indexInApp: 0, screenID: "mbp",
                             relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: 11),
                 SavedWindow(bundleID: "chrome", appName: "Google Chrome", title: "Pull request 12", indexInApp: 1, screenID: "mbp",
                             relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: 12)]
    let live = [LiveWindow(id: 1, bundleID: "chrome", title: "Docs", indexInApp: 0, isMinimized: false, windowNumber: 12),
                LiveWindow(id: 2, bundleID: "chrome", title: "YouTube", indexInApp: 1, isMinimized: false, windowNumber: 11)]
    #expect(matchWindows(saved: saved, live: live).matches == [WindowMatch(savedIndex: 0, liveID: 2), WindowMatch(savedIndex: 1, liveID: 1)])
}

@Test func aWindowKnownToBeAnotherIsNeverMatchedByTitle() {   // the saved one is parked in the strip, so its number can't be read
    let saved = [SavedWindow(bundleID: "grok", appName: "Grok Build", title: "Grok Build", indexInApp: 0, screenID: "mbp",
                             relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: 5)]
    let live = [LiveWindow(id: 1, bundleID: "grok", title: "Grok Build", indexInApp: 0, isMinimized: false, windowNumber: 7),
                LiveWindow(id: 2, bundleID: "grok", title: "Grok Build", indexInApp: 1, isMinimized: false, windowNumber: nil)]
    // Window 5 still exists (the window server lists it), so window 7 is another window.
    #expect(matchWindows(saved: saved, live: live, existingNumbers: [5: "grok", 7: "grok"]).matches == [WindowMatch(savedIndex: 0, liveID: 2)])
}

@Test func staleWindowNumbersDoNotBlockMatchingByTitle() {   // after the app restarted, every window has a new number
    let saved = [SavedWindow(bundleID: "grok", appName: "Grok Build", title: "Grok Build", indexInApp: 0, screenID: "mbp",
                             relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: 5)]
    let live = [LiveWindow(id: 1, bundleID: "grok", title: "Grok Build", indexInApp: 0, isMinimized: false, windowNumber: 7)]
    #expect(matchWindows(saved: saved, live: live, existingNumbers: [7: "grok"]).matches == [WindowMatch(savedIndex: 0, liveID: 1)])
}

@Test func aSavedNumberNowOwnedByAnotherAppRulesNothingOut() {   // numbers start again after a restart
    let saved = [SavedWindow(bundleID: "grok", appName: "Grok Build", title: "Grok Build", indexInApp: 0, screenID: "mbp",
                             relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: 5)]
    let live = [LiveWindow(id: 1, bundleID: "grok", title: "Grok Build", indexInApp: 0, isMinimized: false, windowNumber: 7)]
    #expect(matchWindows(saved: saved, live: live, existingNumbers: [5: "chrome", 7: "grok"]).matches == [WindowMatch(savedIndex: 0, liveID: 1)])
}
