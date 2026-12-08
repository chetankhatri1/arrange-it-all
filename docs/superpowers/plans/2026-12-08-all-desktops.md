# All-Desktops Saved Layouts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "Save All Desktops…" records every desktop on every screen in one go. Restoring such a layout arranges every desktop and returns each screen to where the user was.

**Architecture:**
- The decisions are pure functions in `ArrangeCore`, unit-tested:
  - the stored model;
  - the sweep's state machine;
  - recognising a desktop by its windows;
  - the per-desktop restore plan;
  - the notice.
- The app does the work:
  - `DesktopSweeper` presses ⌃← / ⌃→, watches `NSWorkspace.activeSpaceDidChangeNotification`, and calls a closure on each desktop;
  - Save and Restore use it, and reuse today's capture, Stage Manager and move code on each desktop.

**Tech Stack:** Swift 6, AppKit, SwiftUI (the Save window), Swift Testing, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-08-all-desktops-design.md`, which extends §5.5 of `docs/superpowers/specs/2026-12-05-arrange-it-all-design.md`. Read both.

**Branch:** `all-desktops`, cut from `saved-layouts` (HEAD c552c20 or later). Its PR opens after `saved-layouts` merges.

## Global Constraints

Everything in the saved-layouts plan's Global Constraints still holds, except as follows:
- The owner allowed restores on their Mac for testing on 8 Dec 2026, overriding "the builder never runs a restore".
- **Keys:** the only keys the app ever posts are ⌃← and ⌃→ (key codes 123 and 124, flags `[.maskControl, .maskSecondaryFn, .maskNumericPad]`). The only clicks are Stage Manager strip entries, through `StageManager.click`.
- **No closing, quitting, private APIs or `com.apple.spaces`:** never close or quit an app; no private APIs; never read `com.apple.spaces`.
- **Return home:** after a sweep, every screen is back on the desktop it started on, and the pointer where it was. Exception: the user took over. Then nothing more is pressed and the pointer is left alone.
- **Hands-off:** the sweep stops, pressing nothing more, if:
  - the pointer isn't where the app left it (±2 pt);
  - a mouse button is down;
  - a key or mouse event happened that the app didn't post;
  - a Space change happened that the app didn't cause.
- **Timings, measured:**
  - a switch shows its windows in 0.3–0.55 s (once 1 s);
  - the notification comes at 0.6–0.85 s;
  - "moved" means a notification within 1.5 s;
  - "landed" means the screen's visible windows unchanged for 300 ms;
  - a switch that hasn't landed within 2 s stops the sweep;
  - at most 16 desktops per screen.
- **Unchanged layouts:** one-desktop layouts ("Save Layout…", and every existing file) save and restore exactly as today.
- **Test command:** `cd Packages/ArrangeCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`. **Build:** `make build` (no new warnings).

## Review Focus

1. **A window on every desktop** ("Assign to all desktops") is seen on every visit. It is saved once, on the first desktop it was seen on. Test in Task 6.
2. **Desktops rearranged since the save** (macOS reorders by recent use) are recognised by their windows and not reported as "elsewhere". Test in Task 3.
3. **Docking moves a screen's desktops to another screen.** A window saved on the laptop and found on the 43" is arranged on the 43" at the same relative place and reported once. Test in Task 3.
4. **The user takes over mid-sweep.** The notice says it stopped, and nothing is hidden. Test in Task 4.
5. **A saved desktop with windows that has gone** is reported by name. A saved desktop that was empty isn't. Test in Task 4.

---

### Task 1: Model: desktop numbers in saved layouts

**Files:**
- Modify: `Packages/ArrangeCore/Sources/ArrangeCore/SavedLayout.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/SavedLayoutStoreTests.swift`

**Interfaces:**
- Produces:
  - `SavedWindow.desktop: Int?`, a new last init parameter `desktop: Int? = nil`. It is the 1-based position from the left on the window's screen at save time.
  - `public struct SavedScreenDesktops: Codable, Equatable, Sendable { let screenID: String; let count: Int; let reached: [Int] }`.
  - `SavedLayout.desktops: [SavedScreenDesktops]?`, a new last init parameter `desktops: [SavedScreenDesktops]? = nil`. It is nil for one-desktop layouts.
  - `public struct DesktopKey: Hashable, Sendable, Comparable { let screenID: String; let number: Int }`.
  - `SavedWindow.desktopKey: DesktopKey?`.
- `withStaleWindowNumbersDropped` keeps `desktop` and `desktops`.

- [ ] **Step 1: Write the failing tests**
  - `aFileWithoutDesktopsReadsAsOneDesktopLayout`: decode the JSON of a layout written before this change (copy one window's keys from the owner's file format: no `desktop`, no `desktops`). Expect `desktops == nil` and `windows[0].desktop == nil`.
  - `desktopsRoundTrip`: a layout with `desktops: [SavedScreenDesktops(screenID: "dell", count: 4, reached: [1, 2, 3, 4])]` and a window with `desktop: 2` encodes and decodes equal.
  - `staleNumbersKeepDesktops`: `withStaleWindowNumbersDropped` on that layout keeps `desktop == 2` and `desktops`.
- [ ] **Step 2: Run the test command.** Expected: compile failure, `desktop` / `SavedScreenDesktops` missing.
- [ ] **Step 3: Implement.** Use optional stored properties, so synthesized `Codable` uses `decodeIfPresent`.
- [ ] **Step 4: Run the test command.** Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): saved layouts can record desktop numbers`.

### Task 2: The sweep's state machine

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/DesktopSweep.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/DesktopSweepTests.swift`

**Interfaces:**
- Produces:
  - `public enum SweepKey: Equatable, Sendable { case left, right }`
  - `public enum SweepEvent: Equatable, Sendable { case start, moved, edge, visited }`
  - `public enum SweepStop: Equatable, Sendable { case userTookOver, unexpectedDesktopChange, didNotLand, tooManyDesktops, lostTrack }`
  - `public enum SweepStep: Equatable, Sendable { case press(SweepKey), visit(position: Int), finished(count: Int, home: Int), stopped(SweepStop) }`
  - `public struct DesktopSweep: Sendable { public static let maxDesktops = 16; public init(); public mutating func next(_ event: SweepEvent) -> SweepStep }`
- **The algorithm, one screen:**
  1. Press left until `edge`. The number of `moved` replies is `home − 1`.
  2. Visit position 1.
  3. Then press right, and visit each new position, until `edge`. That gives `count`.
  4. Then press left `count − home` times. Each must reply `moved`; an `edge` there is `.stopped(.lostTrack)`.
  5. Then `.finished(count:home:)`.
- More than 16 desktops in either direction gives `.stopped(.tooManyDesktops)`.

- [ ] **Step 1: Write the failing tests.** Drive `next` with the events and compare the full list of steps.
  - `homeThreeOfFour`:
    - events: `start, moved, moved, edge, visited, moved, visited, moved, visited, moved, visited, edge, moved`
    - steps: `press(left), press(left), press(left), visit(1), press(right), visit(2), press(right), visit(3), press(right), visit(4), press(right), press(left), finished(count: 4, home: 3)`
  - `oneDesktop`:
    - events: `start, edge, visited, edge`
    - steps: `press(left), visit(1), press(right), finished(count: 1, home: 1)`
  - `homeFirstOfTwo`:
    - events: `start, edge, visited, moved, visited, edge, moved`
    - steps: `press(left), visit(1), press(right), visit(2), press(right), press(left), finished(count: 2, home: 1)`
  - `anEdgeOnTheWayBackLosesTrack`: home 3 of 4, but `edge` instead of the last `moved`. The last step is `.stopped(.lostTrack)`.
  - `seventeenDesktopsIsTooMany`: 17 `moved` replies to `press(left)`. The 17th step is `.stopped(.tooManyDesktops)`.
- [ ] **Step 2: Run the test command.** Expected: compile failure.
- [ ] **Step 3: Implement `DesktopSweep`.**
- [ ] **Step 4: Run the test command.** Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): the desktop sweep as a state machine`.

### Task 3: Recognising desktops and planning one desktop's restore

**Files:**
- Modify: `Packages/ArrangeCore/Sources/ArrangeCore/WindowMatching.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/DesktopVisit.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/DesktopVisitTests.swift`

**Interfaces:**
- Consumes `DesktopKey` and `SavedWindow.desktopKey` (Task 1).
- `matchWindows(saved:live:existingNumbers:considered:indexOrderOnly:)` gains two parameters:
  - `considered: Set<Int>? = nil`: the saved indices to try at all; nil means all.
  - `indexOrderOnly: Set<Int>? = nil`: the saved indices pass 3 may pair; nil means all considered, and `[]` turns pass 3 off.
  - Existing calls are unchanged.
- `public func claimDesktop(screenID: String, position: Int, strongMatches: [DesktopKey], unclaimed: Set<DesktopKey>) -> DesktopKey?`
  1. The most frequent key in `strongMatches` with `screenID == screenID` that is in `unclaimed`. Votes for other screens' desktops don't count (spec §3: "the saved desktop on the same screen"). On a tie, the key with `number == position` wins, then the lower key.
  2. Otherwise `DesktopKey(screenID, position)` if it's unclaimed.
  3. Otherwise nil.
  - Pairing by position happens at visit time, not after the sweep as the spec words it: a desktop can't be revisited without a second sweep. The cost: a desktop claimed by position early can't be claimed later by its windows. Its windows are still placed by their strong matches, just reported as elsewhere.
- `public struct DesktopVisitPlan: Equatable, Sendable { let claimed: DesktopKey?; let moves: [PlannedMove]; let placed: [Int]; let elsewhere: [Int]; let inStrip: [Int] }`. `placed`, `elsewhere` and `inStrip` are saved indices.
- `public func planDesktopVisit(layout: SavedLayout, screenID: String, position: Int, screens: [ScreenInfo], live: [LiveWindow], liveScreenIDs: [Int: String], parked: Set<Int>, alreadyPlaced: Set<Int>, unclaimed: Set<DesktopKey>, existingNumbers: [Int: String]) -> DesktopVisitPlan`
  1. **Strong matches:** `matchWindows` over the not-yet-placed saved windows with `indexOrderOnly: []`. These may come from any saved desktop or screen.
  2. **Claim:** `claimDesktop` with their `desktopKey`s.
  3. **Match:** `matchWindows` again with `indexOrderOnly` = the not-yet-placed windows whose `desktopKey == claimed`.
  4. **Moves:**
     - The frame is `restoreFrame(relative:savedScreenID:screens:)` with the saved screen ID, or with the live window's current screen ID when that screen is connected and differs.
     - Parked matches go to `inStrip`, not to `moves`.
  5. **Elsewhere:** placed windows whose `desktopKey != claimed`, or whose live screen differs from the saved screen.

- [ ] **Step 1: Write the failing tests.**
  - **Claim:**
    - `claimFollowsTheMostMatches`: votes `[dell:2, dell:2, dell:4]`, unclaimed all four, position 3 → `dell:2`.
    - `claimFallsBackToPosition`: no votes, position 1 → `dell:1`. Position claimed and no votes → nil.
  - `votesForAnotherScreenDontClaim`: votes `[mbp:1, mbp:1]` on screen `dell`, position 2 → `dell:2`.
  - Review Focus 2, `aMovedDesktopIsRecognisedByItsWindows`:
    - saved: Calendar #117 and Muse #64217 on `dell:2`;
    - live, at position 3: both windows;
    - result: `claimed == dell:2`, both placed, `elsewhere == []`.
  - `indexOrderStaysWithinTheClaimedDesktop`:
    - saved: two Chrome windows with stale numbers and changed titles, one on `dell:2` and one on `dell:3`;
    - live, on the desktop claimed as `dell:2`: one Chrome window;
    - result: it pairs with the `dell:2` saved window only.
  - Review Focus 3, `aWindowFoundOnAnotherScreenStaysThere`:
    - saved: on `mbp` (laptop, visible frame 0,39 1800×1130), relative frame (0, 0, 0.5, 1);
    - live, on `dell` (visible frame −1020,−2160 3840×2160): the same window;
    - the move's frame is `(-1020, -2160, 1920, 2160)`, and it is in `elsewhere`.
  - `parkedMatchesAreReportedNotMoved`: a strong match whose live id is in `parked` lands in `inStrip`, not in `moves`.
- [ ] **Step 2: Run the test command.** Expected: compile failure.
- [ ] **Step 3: Implement** the `matchWindows` parameters, `claimDesktop` and `planDesktopVisit`.
- [ ] **Step 4: Run the test command.** Expected: all pass, including every existing matching test.
- [ ] **Step 5: Commit** `feat(core): recognise desktops by their windows and plan each one's restore`.

### Task 4: The outcome, hiding and the notice

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/AllDesktopsOutcome.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/AllDesktopsOutcomeTests.swift`

**Interfaces:**
- `public struct AllDesktopsOutcome: Equatable, Sendable { var placed: Int; var desktops: Int; var elsewhereApps: [String]; var skipped: [SkippedApp]; var missing: [DesktopKey]; var stopped: SweepStop? }`
  - `elsewhereApps` holds one app name per window placed on another desktop or screen than when saved.
  - `desktops` counts desktops where at least one window was placed.
  - `skipped` uses the existing `SkipReason` cases. Here `.onAnotherDesktop` means "still exists, but wasn't on any desktop visited".
- `public func missingDesktops(layout: SavedLayout, claimed: Set<DesktopKey>, connected: Set<String>) -> [DesktopKey]`: saved desktops on connected screens holding at least one saved window that no visit claimed, sorted. A disconnected screen's desktops follow the missing-screen rule instead (spec §3, Reporting). Task 7 calls it only after a sweep that wasn't stopped.
- `public func appsToHideAfterSweep(visibleOnCoveredDesktops: Set<Int32>, layoutPIDs: Set<Int32>, stopped: SweepStop?) -> [Int32]`: empty if `stopped != nil`, otherwise the visible apps minus the layout apps, sorted.
- `public func allDesktopsSummary(_ outcome: AllDesktopsOutcome, layoutName: String, screenNames: [String: String]) -> String?`: nil when nothing was skipped, elsewhere, missing or stopped.
  - The sentences, in this order, joined by ". ", with no final full stop:
    - `Restored <name>: <n window(s)> on <d desktop(s)>`, followed by `, <k> skipped (<details>)` when there are non-desktop skips. The details are worded as in `restoreSummary`.
    - `<n window(s)> <wasn't/weren't> on any desktop it visited (<apps>)`
    - `<n> <was/were> on another desktop or screen than when saved (<apps>), and <was/were> arranged where <it is/they are>`. The apps are deduplicated, in order.
    - `Desktop <k> of <screen name> isn't there any more`, once per missing desktop.
    - `Stopped because the mouse or keyboard was used, so some desktops weren't arranged` for `.userTookOver`. For any other stop: `Stopped because a desktop switch didn't go as expected, so some desktops weren't arranged`.
  - Refactor `restoreSummary`'s per-reason wording into one private helper used by both functions. `restoreSummary`'s output doesn't change.

- [ ] **Step 1: Write the failing tests.**
  - `fullSuccessSaysNothing`.
  - `theNoticeNamesEverythingThatHappened`: placed 14 on 3 desktops, Slack `.notInstalled`, Muse `.onAnotherDesktop(1)`, elsewhere `["Chrome", "Chrome"]`, missing `dell:4` (screen name `DELL U4323QE`), not stopped. Expected:
    `"Restored CK1: 14 windows on 3 desktops, 1 skipped (Slack isn't installed). 1 window wasn't on any desktop it visited (Muse). 2 were on another desktop or screen than when saved (Chrome), and were arranged where they are. Desktop 4 of DELL U4323QE isn't there any more"`
  - Review Focus 4, `aStoppedSweepSaysSoAndHidesNothing`:
    - `appsToHideAfterSweep(visibleOnCoveredDesktops: [1, 2], layoutPIDs: [1], stopped: .userTookOver) == []`;
    - the same with `stopped: nil` gives `[2]`;
    - placed 5 on 2 desktops with `.userTookOver` gives `"Restored CK1: 5 windows on 2 desktops. Stopped because the mouse or keyboard was used, so some desktops weren't arranged"`.
  - Review Focus 5, `aSavedDesktopThatIsGoneIsReported`:
    - layout windows on `dell:2` and `dell:4`; `dell:1` was reached but held nothing;
    - claimed `[dell:2]`, connected `["dell"]`;
    - result: `missingDesktops == [dell:4]`.
    - A window on `mbp:2` with `mbp` not connected adds nothing.
  - `restoreSummaryIsUnchanged`: the existing restore-plan tests still pass.
- [ ] **Step 2: Run the test command.** Expected: compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the test command.** Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): what an all-desktops restore reports and hides`.

### Task 5: `DesktopSweeper`, which drives the desktops

**Files:**
- Create:
  - `App/Sources/Windows/DesktopSweeper.swift`
  - `App/Sources/Windows/SyntheticInput.swift`
- Modify:
  - `App/Sources/Windows/StageManager.swift`: its clicks post through `SyntheticInput`;
  - `App/Sources/ArrangeItAllApp.swift`: a debug hook.

**Interfaces:**
- Consumes `DesktopSweep`, `SweepStep` and `SweepStop` (Task 2), and `StageManager.pointerLocation()`.
- Produces:
  - `@MainActor enum DesktopSweeper { struct ScreenResult { let screenID: String; let count: Int; let home: Int; let visited: [Int] }; struct Result { var screens: [ScreenResult]; var stopped: SweepStop? } }`
  - `static func sweep(screens: [ScreenInfo], visit: (ScreenInfo, Int) async -> Bool) async -> Result`
    - `visit` returns false to stop, which is recorded as `.userTookOver`.
    - Screens are swept one at a time, with the screen under the pointer last. Before each screen's keys the pointer is moved to that screen's centre.
  - Helper: `static func visibleWindowNumbers(on screen: ScreenInfo) -> Set<Int>`, from `WindowInventory.onScreenWindows()` with window centres inside `screen.frame`. Used for "landed".
  - `@MainActor enum SyntheticInput { static func post(_ event: CGEvent); static func foreignInput(since: ContinuousClock.Instant) -> Bool }`.
    - `post` posts to `.cghidEventTap` and records the time per event type.
    - `foreignInput` is true if `.keyDown`, `.leftMouseDown` or `.rightMouseDown` happened after `since`, by `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:)`, and not within 50 ms of the app's own last post of that type.
    - Both the sweeper's keys and `StageManager.click` post through it. Otherwise the strip clicks made during a visit would look like the user's.
- **Events for `DesktopSweep`, per key:**
  - `moved`: a Space notification within 1.5 s, then the screen landed (visible windows unchanged for 300 ms) within 2 s of the key;
  - `edge`: no notification within 1.5 s;
  - a notification that doesn't land within 2 s stops with `.didNotLand`.
- **Guards before every key:**
  - the pointer is within 2 pt of where the sweeper last put it;
  - `NSEvent.pressedMouseButtons == 0`;
  - `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:)` for `.keyDown`, `.leftMouseDown` and `.rightMouseDown` is not younger than the sweeper's own last post of that type (allow 50 ms).
  - `SyntheticInput.foreignInput(since:)` is false, with `since` the sweep's start.
  - A Space notification while no key is outstanding (including during a visit), or a second one for the same key, gives `.unexpectedDesktopChange`. A bounce-back, seen once on the first switch after a relaunch, ends here. The return home then follows the counted steps, which the bounce has already undone.
- **After a stop other than `.userTookOver`:** press back towards home once, by the counted steps, with the same guards. Then return the pointer.
- **Debug hook:** `ARRANGE_IT_ALL_SWEEP_TEST=<nudge ms or empty>`. Sweep with a `visit` that logs `screen, position, visible app names`, log the `Result` and the duration, and nudge the pointer by +60,+60 after the given ms.

- [ ] **Step 1: Implement** `DesktopSweeper` and the hook. **Run** `make build`. Expected: exit 0, no new warnings.
- [ ] **Step 2: Live, 43" on desktop 3 of 4, laptop 1 of 1.** Run the hook with no nudge. If the first run stops with `.unexpectedDesktopChange` straight after launch (the bounce-back), confirm the screen went home, ledger it, and run again. Expected:
  - visits `dell 1..4` with desktop 2 listing Calendar/Muse/Spark/WhatsApp and desktop 4 Hermes/Telegram;
  - laptop `1`;
  - `stopped == nil`;
  - the 43" back on desktop 3 (its visible apps include Terminal);
  - the duration logged.
- [ ] **Step 3: Live, nudge at 1500 ms.** Expected:
  - `stopped == .userTookOver`;
  - no key after the nudge;
  - the pointer left where it was nudged.
  - Then switch back with the probe's `spaceright`/`spaceleft` to desktop 3 and confirm.
- [ ] **Step 4: Live, own events aren't the user.** The step 2 run must not stop as `.userTookOver`. If it does, the event-age guard is reading the app's own posts: fix it and re-run step 2.
- [ ] **Step 5: Commit** `feat: DesktopSweeper steps through every desktop and returns` and ledger the measured duration.

### Task 6: Save All Desktops…

**Files:**
- Modify:
  - `App/Sources/Windows/WindowInventory.swift`
  - `App/Sources/SavedLayouts/SavedLayoutLibrary.swift`
  - `App/Sources/SavedLayouts/SaveLayoutWindow.swift`
  - `App/Sources/SavedLayouts/SaveLayoutView.swift`
  - `App/Sources/ArrangeItAllApp.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/FirstSightings.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/FirstSightingsTests.swift`

**Interfaces:**
- Consumes `DesktopSweeper.sweep` (Task 5) and `SavedScreenDesktops` (Task 1).
- Core: `public func firstSightings(_ numbers: [Int?]) -> [Int]`. It returns the indices to keep: every nil, and the first index of each number.
- App:
  - `CapturedWindow.desktop: Int?`, nil from `capture()`.
  - `struct AllDesktopsCapture { let inventory: Inventory; let desktops: [SavedScreenDesktops]?; let sweep: DesktopSweeper.Result }`.
  - `WindowInventory.captureAllDesktops() async -> AllDesktopsCapture`:
    - It runs the sweep. On each visit it keeps `capture()`'s windows on the visited screen, tagged with the position, and dedupes them with `firstSightings`.
    - `reached` is the visited positions. `count` is the screen's count, or the highest position seen if the sweep stopped before finding the right edge.
    - If no screen had more than one desktop, `desktops` is nil and every window's `desktop` is nil. The layout is then an ordinary one-desktop layout, as the spec says ("it saves this desktop only").
  - `SavedLayoutLibrary.makeLayout(id:name:windows:screens:desktops:)`, with `desktops: [SavedScreenDesktops]? = nil`, stores `desktop` per window.
  - Menu: "Save All Desktops…" under "Save Layout…".
  - The Save window: `present(inventory:screens:library:allDesktops: AllDesktopsCapture? = nil)`. With nil it behaves exactly as today. Otherwise it:
    - groups by section `"<NSScreen.localizedName> · Desktop <n>"`, then app, then strip, as today;
    - leaves out empty desktops;
    - if the sweep stopped, a note names each screen whose desktops weren't all visited;
    - if `desktops` is nil and the sweep wasn't stopped, it shows the design's text: `Only this desktop was found. If you have more, check that Mission Control's "Move left a space" and "Move right a space" shortcuts are on.`
  - Screen names come from `NSScreen.localizedName`, keyed by the screen's ID. Add `ScreenReader.screenNames() -> [String: String]`.
  - Debug hook: `ARRANGE_IT_ALL_SAVE_ALL_TEST=<name>` saves everything not in the strip, from every desktop.

- [ ] **Step 1: Write the failing test.** Review Focus 1, `aWindowSeenOnTwoDesktopsIsSavedOnce`: `firstSightings([5, nil, 7, 5, nil]) == [0, 1, 2, 4]`.
- [ ] **Step 2: Run the test command.** Expected: compile failure.
- [ ] **Step 3: Implement** `firstSightings`, then the app parts. **Run** the test command and `make build`. Expected: all pass, exit 0.
- [ ] **Step 4: Live.** Run the save hook as "E2E All". Expected in `saved-layouts.json`:
  - Calendar, Muse, Spark and WhatsApp windows have `desktop: 2`;
  - Hermes and Telegram have `desktop: 4`;
  - Terminal, Claude and ChatGPT have `desktop: 3`;
  - laptop windows have `desktop: 1`;
  - `desktops` is `[dell: count 4, reached [1,2,3,4]; laptop: count 1, reached [1]]`;
  - the 43" is back on desktop 3.
- [ ] **Step 5: Live.** Show the Save window through the menu path with `ARRANGE_IT_ALL_SHOW_SAVE`, extended to call "Save All Desktops…". Log its section headings, then close it. Expected: headings for the laptop's desktop 1 and the 43"'s desktops 2, 3 and 4, but not the empty desktop 1.
- [ ] **Step 6: Commit** `feat: Save All Desktops records every desktop on every screen`.

### Task 7: Restoring across desktops

**Files:**
- Modify:
  - `App/Sources/SavedLayouts/LayoutRestorer.swift`
  - `App/Sources/ArrangeItAllApp.swift`
  - `App/Sources/Windows/StageProbe.swift` (its restore closure)

**Interfaces:**
- Consumes:
  - `planDesktopVisit`, `claimDesktop`, `DesktopKey` (Task 3);
  - `AllDesktopsOutcome`, `missingDesktops`, `appsToHideAfterSweep`, `allDesktopsSummary` (Task 4);
  - `DesktopSweeper` (Task 5).
- Produces:
  - `enum RestoreResult { case oneDesktop(RestorePlan), allDesktops(AllDesktopsOutcome) }`.
  - `func restore(_ layout: SavedLayout) async -> RestoreResult?`. It still returns nil while a restore is already running.
  - `func noticeText(_ result: RestoreResult, layoutName: String) -> String?` in the app delegate. It is used by the menu, both debug hooks and the probe.
- `restore` runs `restoreAllDesktops` when any saved window has a `desktop`. Otherwise it runs today's code unchanged, wrapped as `.oneDesktop`.
- `buildStage` gains `only screens: [ScreenInfo]? = nil`. It skips other screens.
- **`restoreAllDesktops(layout)`:**
  1. Unhide the layout's hidden apps, as today.
  2. Sweep. On each visit (screen S, position p):
     - gather, keeping only live windows whose frame centre is on S, with their `LiveWindowPlace`;
     - `planDesktopVisit`;
     - if the claimed desktop has saved windows of an app that isn't running, or that `appsToReopen` says has no window anywhere, open it (`activates = false`, as today), then gather and plan again. Each app is opened at most once per restore;
     - with Stage Manager on and `inStrip` not empty: `buildStage` on a layout made of just this visit's matched saved windows, with `only: [S]`; then gather and plan again with `parked`;
     - move, as in today's step 5;
     - add the visit's `placed` to the placed set, and remove `claimed` from the unclaimed set;
     - with Stage Manager off, if `claimed` is a saved desktop whose position is in its screen's `reached`, add `appsWithVisibleWindows` on S to the covered set.
     - `visit` returns false if `StageManager.click` reported `.pointerMoved`.
  3. After the sweep:
     - unplaced saved windows become `skipped`: launch failure, then strip, then `.onAnotherDesktop` if `existingNumbers` still has the number for its app, else `.windowsNotFound`;
     - `missing = missingDesktops(...)` with the connected screens, or `[]` if the sweep was stopped;
     - hide `appsToHideAfterSweep(...)`.
  4. Log one line, as today.

- [ ] **Step 1: Implement. Run** the test command and `make build`. Expected: all pass, exit 0, no new warnings.
- [ ] **Step 2: Live.** From the 43"'s desktop 3, use the probe to:
  - shove Calendar on desktop 2 and Hermes on desktop 4 (`spaceleft:1` / `spaceright:1` around each `shove`);
  - shove a Finder window on the laptop;
  - return to desktop 3;
  - `restore:E2E All`.

  Expected:
  - the notice is nil, or names only real leftovers;
  - the 43" is back on desktop 3;
  - a window-number check (`ck1check E2E All`) shows every window EXACT.
- [ ] **Step 3: Live, one-desktop layouts unchanged.** Restore CK1 from desktop 2. Expected: "everything placed" and 11/11 EXACT, no sweep (the log has no sweep lines).
- [ ] **Step 4: Live, hands-off.** Restore "E2E All" with the restore hook's nudge at 1500 ms. Expected:
  - `Stopped because the mouse or keyboard was used…`;
  - no keys after the nudge;
  - nothing hidden.

  Then return to desktop 3 with the probe.
- [ ] **Step 5: Commit** `feat: restoring a layout arranges every desktop it covers` and ledger the results.

### Task 8: Docs

**Files:**
- Modify:
  - `README.md`
  - `docs/manual-tests/saved-layouts.md`
  - `docs/superpowers/specs/2026-12-05-arrange-it-all-design.md`
  - `docs/superpowers/spikes/2026-12-window-inventory.md`

- [ ] **Step 1: README.**
  - Under Saved layouts, write a "Save All Desktops…" paragraph:
    - what it does;
    - that the screens slide through their desktops for a few seconds and come back;
    - hands-off;
    - that it needs the two Mission Control shortcuts on;
    - that windows can't be moved between desktops.
  - Add an FAQ entry: "Why did my screens slide through their desktops?"
- [ ] **Step 2: Checklist.** Add items:
  - **7. Save All Desktops** on the 43" with 4 desktops;
  - **8. Restore** from another desktop;
  - **9. Hands-off mid-sweep**;
  - **10. Laptop undocked** with its own desktops;
  - **11. Shortcuts turned off** gives the "Only this desktop was found" note.
- [ ] **Step 3: Main spec and spike notes.**
  - In the main spec §5.5, add one line pointing to the all-desktops design.
  - In the spike notes, add a "Desktops (8 Dec 2026)" section with the measured switch timings and the bounce-back.
- [ ] **Step 4: Commit** `docs: Save All Desktops`.
