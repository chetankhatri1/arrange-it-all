# Reliable Placing and Restoring Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Windows end up exactly where a drop or a saved layout puts them, and the app says so when one doesn't.

**Architecture:** Decisions live in `ArrangeCore` as pure state machines fed with what the app sees; the app target reads and moves windows through Accessibility and does what they say. Placing becomes asynchronous: send a frame, watch it, react.

**Tech Stack:** Swift 6, AppKit, Accessibility, Swift Testing, XcodeGen.

**Spec:** `docs/superpowers/specs/2027-01-01-reliable-placing-and-joined-windows-design.md` (phase 1)

## Global Constraints

- Needs a Mac with Xcode. Start from `all-desktops` (49af840), which holds the code; `main` has only documents.
- macOS 14 or later. Nothing is ever closed or quit.
- `saved-layouts.json` stays at schema version 1: new fields are optional, and old files read unchanged.
- Coordinates are global top-left points. "In place" means every edge within 2 pt.
- A snap settles within about 200 ms for an app that obeys at once; ten windows of running apps in about 1 s.
- One unresponsive window never holds up the others.
- All 114 existing core tests keep passing. Core: `make test`. App: `make build`.

## Review Focus

1. The user grabs a window while it's still being placed: placing stops, and the window isn't pulled away (Task 2, step 4).
2. Terminal resizes in whole character rows, so never matches exactly: it's fitted once and counts as placed (Task 1, `aWindowWithItsOwnSizeStepsIsFittedOnce`).
3. A window closes while being placed: it's reported, and the rest carry on (Task 1, `aWindowThatCannotBeReadFails`).
4. An app reopens fewer windows than the layout has: the restore goes on after 2 s without a new one (Task 5).
5. A layout saved before this version: restores as today, in no particular front-to-back order (Task 6).

---

### Task 1: Decide when a window has settled

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Placement.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/PlacementTests.swift`

**Interfaces:**
- Consumes: `fittedFrame(actualSize:in:within:)`
- Produces:
  - `enum PlacementResult: Equatable, Sendable { case exact, fitted, failed }`
  - `enum PlacementStep: Equatable, Sendable { case wait, send(CGRect), done(PlacementResult) }`
  - `struct Placement: Sendable { init(target: CGRect, bounds: CGRect); mutating func observe(_ frame: CGRect?, at seconds: Double) -> PlacementStep }`

The caller sends `target` once, then calls `observe` with the time since. Rules, in order:

1. In place on two observations running → `.done(.exact)`.
2. Unreadable on three observations running → `.done(.failed)`.
3. Past 1.5 s → `.done(.failed)`, or `.done(.fitted)` if the frame is the fitted one.
4. Frame unchanged for 0.15 s but not in place → first time, `.send(target)`; second time, `.send(fittedFrame(...))` from the settled size; after that, `.done(.fitted)` if in place at the fitted frame, else `.done(.failed)`. Each send restarts the 0.15 s.
5. A size still equal to the one first observed after both sends counts as `.fitted` only if the window is at the fitted origin.
6. Otherwise `.wait`.

- [ ] **Step 1: Write the failing tests**

```swift
private let screen = CGRect(x: 0, y: 0, width: 3840, height: 2050)
private let box = CGRect(x: 1280, y: 0, width: 1280, height: 1025)
private let old = CGRect(x: 100, y: 100, width: 800, height: 600)

/// Feeds frames 0.05 s apart; returns every step that isn't `.wait`.
private func run(_ frames: [CGRect?]) -> [PlacementStep] {
    var placement = Placement(target: box, bounds: screen)
    var steps: [PlacementStep] = []
    for (i, frame) in frames.enumerated() {
        let step = placement.observe(frame, at: Double(i) * 0.05)
        if step != .wait { steps.append(step) }
        if case .done = step { break }
    }
    return steps
}

@Test func anObedientWindowIsDoneOnTheSecondLook() {
    #expect(run([box, box]) == [.done(.exact)])
}
@Test func aLateResizeIsWaitedForNotCorrected() {   // the bug: moved to (1520, 212) from the old size
    let moved = CGRect(origin: box.origin, size: old.size)
    #expect(run([moved, moved, box, box]) == [.done(.exact)])
}
@Test func aFrameThatDidNotTakeIsSentAgain() {
    #expect(run(Array(repeating: old, count: 4) + [box, box]) == [.send(box), .done(.exact)])
}
@Test func aWindowWithItsOwnSizeStepsIsFittedOnce() {   // Terminal
    let near = CGRect(x: 1280, y: 0, width: 1275, height: 1012)
    let fitted = fittedFrame(actualSize: near.size, in: box, within: screen)
    #expect(run(Array(repeating: near, count: 8) + Array(repeating: fitted, count: 8))
            == [.send(box), .send(fitted), .done(.fitted)])
}
@Test func aWindowThatNeverMovesFails() {
    #expect(run(Array(repeating: old, count: 40)).last == .done(.failed))
}
@Test func aWindowThatCannotBeReadFails() {
    #expect(run([nil, nil, nil]) == [.done(.failed)])
}
@Test func aWindowThatKeepsMovingStopsAtTheTimeLimit() {
    #expect(run((0..<40).map { old.offsetBy(dx: CGFloat($0) * 10, dy: 0) }) == [.done(.failed)])
}
```

- [ ] **Step 2: Run `make test`.** Expected: fails to compile, `cannot find 'Placement' in scope`.
- [ ] **Step 3: Implement `Placement`** to the rules above.
- [ ] **Step 4: Run `make test`.** Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): decide when a placed window has settled`

### Task 2: Place windows with it

**Files:**
- Modify: `App/Sources/Windows/WindowMover.swift`, `App/Sources/Drag/DragCoordinator.swift`, `App/Sources/MenuBar/StatusItemController.swift` (`debugSnap`)

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `struct PlacementRequest { let window: AXWindow; let target: CGRect; let bounds: CGRect }`
  - `WindowMover.place(_ requests: [PlacementRequest]) async -> [PlacementResult]`, results in request order, `@MainActor`. Replaces `move`.

- [ ] **Step 1: Implement `place`.** Send every window size, position, size, as `move` does today; then every 50 ms give each unfinished window's frame to its `Placement` and do what it says. Turn `AXEnhancedUserInterface` off once per app before the first send, and back on only when that app's last window is done, or on cancellation. On cancellation, stop sending; unfinished windows return `.failed`.
- [ ] **Step 2: Keep one slow app from blocking the rest.** Set `AXUIElementSetMessagingTimeout` to 0.25 s on each window element while placing, and to 0 (the default) afterwards.
- [ ] **Step 3: Use it for drops and `debugSnap`.** Delete `move`.
- [ ] **Step 4: Let go when the user grabs.** `DragCoordinator` keeps its placing `Task` and cancels it on `.down` and in `reset()`.
- [ ] **Step 5: Verify.** `make build`, expected clean. Then, with `ARRANGE_IT_ALL_DRAG_TEST`, drop Chrome, VS Code, Slack, Terminal and System Settings into 6-grid boxes 1 and 6 on each screen. Expected in `debug/dragtest.log`: the first three within 2 pt of the box; the other two inside or against it and fully on screen. Run the same drops on 49af840 first and record both results in the pull request: this is the first time the fault is reproduced.
- [ ] **Step 6: Commit** `fix: wait for a window to settle before correcting it`

### Task 3: Report windows that didn't land

**Files:**
- Modify: `RestorePlan.swift`, `AllDesktopsOutcome.swift`, `AllDesktopsProgress.swift` (core); `App/Sources/SavedLayouts/LayoutRestorer.swift`
- Test: `RestorePlanTests.swift`, `AllDesktopsProgressTests.swift`, `AllDesktopsOutcomeTests.swift`

**Interfaces:**
- Consumes: `WindowMover.place`.
- Produces:
  - `SkipReason.didNotMove(Int)`, worded `"<App>: 1 window didn't move into place"` / `"<App>: 2 windows didn't move into place"`
  - `PlannedMove.savedIndex: Int` (new, after `liveID`)
  - `RestorePlan.reporting(failed: Set<Int>, layout: SavedLayout) -> RestorePlan`: takes the failed saved indices out of `moves` and adds one `.didNotMove` per app, in layout order
  - `AllDesktopsProgress.record(_ visit: DesktopVisitPlan, failed: Set<Int> = [])` and `didNotMove: Set<Int>`; a failed window is in neither `placed` nor `elsewhere`
  - `LayoutRestorer.perform` returns the failed saved indices

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aWindowThatDidNotMoveIsReportedNotCounted() {
    let live = [LiveWindow(id: 1, bundleID: "com.google.Chrome", title: "Inbox", indexInApp: 0, isMinimized: false),
                LiveWindow(id: 2, bundleID: "com.microsoft.VSCode", title: "arrange-it-all", indexInApp: 0, isMinimized: false),
                LiveWindow(id: 3, bundleID: "com.tinyspeck.slackmacgap", title: "Slack", indexInApp: 0, isMinimized: false)]
    let plan = planRestore(layout: work, screens: [laptop], apps: apps, live: live, visibleAppPIDs: [], launchFailures: [:])
        .reporting(failed: [1], layout: work)
    #expect(plan.moves.map(\.savedIndex) == [0, 2])
    #expect(restoreSummary(plan, layoutName: "Work") == "Restored Work: 2 windows, 1 skipped (Code: 1 window didn't move into place)")
}
```

  In `AllDesktopsProgressTests`, `aFailedMoveIsNotPlaced`: record a visit that placed saved indices 0 and 1 with `failed: [1]`; expect `placed == [0]`, `didNotMove == [1]`. In `AllDesktopsOutcomeTests`, `aStoppedRestoreStillNamesWindowsThatDidNotMove`: an outcome with `.didNotMove(1)` and `stopped: .userTookOver` names the app.

- [ ] **Step 2: Run `make test`.** Expected: fails to compile.
- [ ] **Step 3: Implement**, updating existing tests for `PlannedMove.savedIndex`. In `LayoutRestorer`, place all of a visit's windows in one call, after the unminimising waits. A window the layout saved minimised and that still is isn't reported when its move fails. The all-desktops skip list gets `didNotMove` counted apart from windows not found.
- [ ] **Step 4: Run `make test && make build`.** Expected: all pass, clean.
- [ ] **Step 5: Commit** `fix: a window that didn't move isn't counted as restored`

### Task 4: Know every window by its number

**Files:**
- Create: `App/Sources/Windows/WindowNumber.swift`
- Modify: `WindowLink.swift` (core), `WindowInventory.swift`, `LayoutRestorer.swift` (`gather`)
- Test: `WindowLinkTests.swift`

**Interfaces:**
- Produces:
  - `WindowNumber.of(_ element: AXUIElement) -> Int?`: `_AXUIElementGetWindow`, found with `dlsym`; nil if the symbol is missing, the call fails or the number is 0
  - `linkWindows(_:pid:onScreen:numbers: [Int?] = [])`, `numbers` in the same order as the windows

With a number: it is returned whatever the window's state, and the window is showing if minimised, or if the on-screen window with that number sits at its frame. Without one: as today, but on-screen windows whose number another window gave are not candidates.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func knownNumbersTellTwinsApart() {   // 42 is on stage, 41 a thumbnail in the strip
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 42),
                    OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 57, y: 553, width: 72, height: 136), alpha: 1, number: 41)]
    #expect(linkWindows([(frame, false), (frame, false)], pid: 7, onScreen: onScreen, numbers: [41, 42])
            == [WindowLink(isShowing: false, number: 41), WindowLink(isShowing: true, number: 42)])
}
@Test func aMinimisedWindowKeepsItsNumber() {
    #expect(linkWindows([(frame, true)], pid: 7, onScreen: [], numbers: [41]) == [WindowLink(isShowing: true, number: 41)])
}
@Test func aWindowWithoutANumberCannotTakeAnothersPlace() {
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 41)]
    #expect(linkWindows([(frame, false), (frame, false)], pid: 7, onScreen: onScreen, numbers: [nil, 41])
            == [WindowLink(isShowing: false, number: nil), WindowLink(isShowing: true, number: 41)])
}
```

- [ ] **Step 2: Run `make test`.** Expected: fails to compile, extra argument `numbers`.
- [ ] **Step 3: Implement**, and pass the numbers in `capture()` and `gather`.
- [ ] **Step 4: Verify.** `make test && make build`. Then Debug ▸ Log inventory with two maximised Chrome windows, one minimised and one in the strip. Expected: no line says `number=none`.
- [ ] **Step 5: Commit** `fix: identify minimised, parked and overlapping windows exactly`

### Task 5: Wait for all of an app's windows

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/LaunchWait.swift`
- Modify: `LayoutRestorer.swift` (`openAll`, `open`, which take the wanted count per app)
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/LaunchWaitTests.swift`

**Interfaces:**
- Produces: `struct LaunchWait: Sendable { init(wanted: Int); mutating func observe(windows: Int, at seconds: Double) -> Outcome }` with `enum Outcome: Equatable, Sendable { case wait, ready, noWindow }`

Ready when there are at least `wanted` windows and the count hasn't changed for 0.5 s; or at least one and no change for 2 s; or at 10 s with at least one. `noWindow` at 10 s with none.

- [ ] **Step 1: Write the failing tests**, observing every 0.25 s and noting the time of the first outcome that isn't `.wait`: 3 wanted, arriving at 1, 2 and 3 s → ready at 3.5; 3 wanted, one at 1 s and no more → ready at 3.0; 1 wanted, one at 1 s → ready at 1.5; none → `noWindow` at 10; one more every 1 s, 20 wanted → ready at 10.
- [ ] **Step 2: Run `make test`.** Expected: fails to compile.
- [ ] **Step 3: Implement**, and use it in `open`. `wanted` is the number of the layout's windows for that app; during an all-desktops restore, those wanted on the desktop being visited.
- [ ] **Step 4: Verify.** `make test && make build`. Then save three VS Code windows, quit VS Code and restore. Expected: all three in place, no notice.
- [ ] **Step 5: Commit** `fix: wait for all of a reopened app's windows`

### Task 6: Put the right window in front

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Stacking.swift`
- Modify: `SavedLayout.swift` (core), `SavedLayoutLibrary.swift`, `WindowInventory.swift`, `LayoutRestorer.swift`
- Test: `StackingTests.swift`, `SavedLayoutStoreTests.swift`

**Interfaces:**
- Consumes: Task 4's numbers.
- Produces:
  - `SavedWindow.stackOrder: Int?`: 0 is frontmost on its desktop; last `init` parameter, default nil; nil for minimised and parked windows. `withStaleWindowNumbersDropped` keeps it.
  - `raiseOrder(_ windows: [(liveID: Int, frame: CGRect, stackOrder: Int?)]) -> [Int]`: live IDs to raise, backmost first. Only windows with an order that overlap another such window by more than 2 pt on both axes. None overlap: empty.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func overlappingWindowsAreRaisedBackToFront() {
    let a = CGRect(x: 0, y: 0, width: 800, height: 600)
    #expect(raiseOrder([(1, a, 0), (2, a.offsetBy(dx: 100, dy: 0), 2), (3, a.offsetBy(dx: 200, dy: 0), 1)]) == [2, 3, 1])
}
@Test func windowsSideBySideAreLeftAlone() {
    let a = CGRect(x: 0, y: 0, width: 800, height: 600)
    #expect(raiseOrder([(1, a, 0), (2, a.offsetBy(dx: 799, dy: 0), 1)]) == [])
}
@Test func layoutsSavedWithoutAnOrderRaiseNothing() {
    let a = CGRect(x: 0, y: 0, width: 800, height: 600)
    #expect(raiseOrder([(1, a, nil), (2, a, nil)]) == [])
}
```

  In `SavedLayoutStoreTests`: a layout with `stackOrder: 1` round-trips, and a file without the field loads with nil.

- [ ] **Step 2: Run `make test`.** Expected: fails to compile.
- [ ] **Step 3: Implement the core, and save the order** from the position of each window's number in `WindowInventory.onScreenWindows()`, which is front to back.
- [ ] **Step 4: Measure before restoring it.** With a `StageProbe` step, try two ways on overlapping Chrome and VS Code windows, Stage Manager off and then on: `AXRaise` alone, and `AXRaise` followed by `activate()`. Record in the spike notes which puts the window above another app's, and whether either changes the stage.
- [ ] **Step 5: Restore it** after placing, with the one that works. If every way changes the stage with Stage Manager on, do it only with Stage Manager off and say so in the README.
- [ ] **Step 6: Verify.** `make test && make build`. Save Chrome in front of an overlapping VS Code, click VS Code, restore. Expected: Chrome in front.
- [ ] **Step 7: Commit** `feat: saved layouts remember which window is in front`

### Task 7: Show the strip for windows macOS tiled

**Files:**
- Modify: `DragTracker.swift` (core), `README.md` ("Dropping a window sometimes doesn't snap")
- Test: `DragTrackerTests.swift`

**Interfaces:** `DragTracker` keeps its API. A size change means a resize only if the press was within 8 pt of an edge of the window. Otherwise it's ignored, and the move is judged on origin and distance as now.

- [ ] **Step 1: Write the failing test**

```swift
@Test func aTiledWindowGettingItsOldSizeBackIsStillAMove() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: CGPoint(x: 400, y: 14), windowFrame: start))
    let untiled = CGRect(x: 150, y: 20, width: 500, height: 400)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 420, y: 34), windowFrame: untiled))
            == [.showOverlay, .updatePointer(CGPoint(x: 420, y: 34))])
}
```

- [ ] **Step 2: Run `make test`.** Expected: this test fails, with `[]`.
- [ ] **Step 3: Implement.** `resizeNeverShowsOverlay` must still pass.
- [ ] **Step 4: Verify.** `make test && make build`. Turn macOS's tiling on, tile a Finder window to the left half, then drag it into a 6-grid box. Expected: the strip appears and the window lands in the box. Update the README to match what happens.
- [ ] **Step 5: Commit** `fix: show the strip for a window macOS had tiled`

### Task 8: The four open review findings

**Files:**
- Modify: `DesktopSweep.swift`, `SavedLayout.swift` (core); `LayoutRestorer.swift`
- Test: `DesktopSweepTests.swift`, `SavedLayoutStoreTests.swift`

**Interfaces:**
- Produces: `SavedLayout.coversAllDesktops: Bool`, true if `desktops != nil` or any window has a `desktop`

- [ ] **Step 1: Write the failing tests.** `anUnexpectedSwitchDuringAPressLosesTheOffset`: after `.moved` then `.stopped(.unexpectedDesktopChange)`, `known == false`. `aLayoutOfOnlyEveryDesktopWindowsCoversAllDesktops`: windows all with nil `desktop`, `desktops` set → true; both nil → false.
- [ ] **Step 2: Run `make test`.** Expected: the first fails, the second doesn't compile.
- [ ] **Step 3: Implement both**, and use `coversAllDesktops` in `LayoutRestorer.restore`.
- [ ] **Step 4: Stop strip clicks when the user acts.** `buildStage` takes `isCancelled: @MainActor () -> Bool = { false }`, checked before each raise, activation and click and after each wait; it then returns with `pointerMoved` true. The sweep passes `{ DesktopSweeper.userTookOverDuringVisit }`.
- [ ] **Step 5: Keep going when a click revealed the next window.** After a successful Shift-click that didn't raise the app's count, give up only if the entry for that app still has the same front window; the 12-step limit still applies.
- [ ] **Step 6: Verify.** `make test && make build`. Manual tests 3, 3a and 18 in `docs/manual-tests/saved-layouts.md`, pressing Escape during a strip click in 18.
- [ ] **Step 7: Commit** `fix: the open review findings on Stage Manager and all desktops`

### Task 9: Hands-on checks

**Files:** Modify `docs/manual-tests/m1-drag-picker.md`, `docs/manual-tests/saved-layouts.md`

- [ ] **Step 1: Add checks for the owner:** grab a window the moment it's dropped; twin maximised Chrome windows after a tab switch; three VS Code windows reopened; overlapping windows; a tiled window; a 22-window all-desktops restore timed against the 14 s measured on 8 Dec.
- [ ] **Step 2: Run everything that doesn't need a person,** and tick only what was run.
- [ ] **Step 3: Commit** `docs: hands-on checks for reliable placing`
