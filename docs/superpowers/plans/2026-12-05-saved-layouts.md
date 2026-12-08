# Saved Layouts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Save the windows on the current desktop as a named layout, with their apps, and restore it later with a "full switch": open missing apps, put every window back, hide the other apps.

**Architecture:**
- All decisions live in `ArrangeCore` as pure functions over value types: the stored model, frame conversion, matching saved windows to live ones, the restore plan and the notice text. They are unit-tested with `swift test`.
- The app gathers value snapshots of the window system (Accessibility for windows, `CGWindowListCopyWindowInfo` for what is on screen, `NSWorkspace` for apps), asks core for a plan, and carries it out. Core never sees an `AXUIElement`.
- Builds on milestone 1: `AXWindow`, `WindowMover`, `ScreenReader`, `StatusItemController`.

**Tech Stack:** Swift 6, AppKit, SwiftUI (the save window only), Swift Testing, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-05-arrange-it-all-design.md`, mainly §5.5 (saved layouts), §5.10 (storage), §5.11 (window edge cases), §8 (testing). Executors read it alongside this plan.

**Where this fits.** The owner asked for saved layouts before the keyboard work, so the roadmap is now:
1. Drag picker, edge snapping, core engine, signing, CI (done; branch `m1-drag-picker`).
2. **This plan:** saved layouts with full switch. Storage moves here from the old plan 2.
3. Per-monitor-setup memory, desktops (Spaces), linking a saved layout to a monitor setup.
4. Keyboard picker and shortcuts (including a shortcut per saved layout), Settings window, custom grid editor, gaps.
5. First-run setup, start at login, updates, DMG and Homebrew tap, full README.

**Branch:** `saved-layouts`, cut from `m1-drag-picker` after milestone 1's review fixes are committed. Open its PR to `main` after milestone 1 merges.

## Global Constraints

Everything in milestone 1's Global Constraints still holds. In addition:

- **Never close or quit any app.** Hiding uses `NSRunningApplication.hide()` only. No `terminate`/`forceTerminate` call may appear anywhere in `App/Sources`.
- **The builder never runs a restore on the owner's Mac.** A restore hides the owner's running apps (a call could be in progress). Restores happen only in owner-run checklist steps. Saving and the debug dump are harmless and the builder may run them.
- **Stage Manager must be off.** Its thumbnails are on-screen windows owned by the real apps, which makes every app look visible. State this in the checklist and README.
- **Storage:** `~/Library/Application Support/Arrange It All/saved-layouts.json`, human-readable (pretty-printed, sorted keys, ISO-8601 dates), `schemaVersion: 1`, written atomically.
- **Opening missing apps:** all at once, each with its own **10 s** wait for a first standard window, never one after another.
- **Notice:** silent when everything was restored; one short notice otherwise.
- **Restore from the menu works while paused.** Spec §5.7 says Pause disables drag, shortcuts and *auto*-restore; a menu click is a deliberate request.
- **No private APIs.** AX windows are linked to on-screen windows by process ID and bounds, not window IDs.

## Review Focus

1. **A damaged or newer-version `saved-layouts.json`.** The owner's layouts must never be lost or overwritten with an empty list. Test: `corruptFileIsBackedUpNotLost`, `newerSchemaIsBackedUpNotOverwritten` (Task 2).
2. **Several windows of one app whose titles change** (Chrome tabs, Terminal tabs). Each saved window should find the right live window, and leftovers must stay put. Tests: `closeTitleMatchesAfterAppSuffixAndTabChanges`, `indexOrderMatchesWhatTitlesCannot`, `closeTitleTieGoesToLowestIndex`, `extraLiveWindowsAreLeftAlone` (Task 4).
3. **A screen that isn't connected any more** (a docked layout restored on the laptop alone), and windows partly off-screen. Windows must land fully on a connected screen. Tests: `missingScreenFallsBackToMainAtSameRelativePosition`, `frameIsKeptInsideVisibleArea` (Task 3).
4. **Apps that are not installed, open without a window, or whose windows are on another desktop.** The restore carries on and says what it skipped. Tests: `planRestoreCoversMoveUnminimiseUnhideHideAndSkip`, `summaryNamesEachKindOfSkip` (Task 5); checklist lines 6–8 (Task 9).
5. **Hiding the wrong thing:** this app, background or menu-bar apps, tiny or invisible windows, or apps only on other desktops. Test: `visibleAppsIgnoreSelfNonRegularTinyAndOtherLayers` (Task 5); the `terminate` grep (Task 8).

---

### Task 1: Spike, what macOS tells us about windows (findings kept, code kept as a debug tool)

Spec §4 and §9.3 require proving how the Accessibility API reports windows before capture is built. **No tests.**

**Files:**
- Create: `App/Sources/Windows/WindowDump.swift` (`#if DEBUG`)
- Modify: `App/Sources/MenuBar/StatusItemController.swift` (Debug ▸ Dump windows)
- Modify: `App/Sources/ArrangeItAllApp.swift` (dump at launch when `ARRANGE_IT_ALL_DUMP=1`)
- Create: `docs/superpowers/spikes/2026-12-window-inventory.md`

- [ ] **Step 1: Build the dump.** For every running app with `activationPolicy == .regular` (except this app), write: pid, bundle ID, name, `isHidden`; then each element of the app's `kAXWindowsAttribute` with role, subrole, title, frame, `kAXMinimizedAttribute`. Then every `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` entry: owner pid, owner name, layer, bounds, alpha. Write it to `~/Library/Application Support/Arrange It All/debug/windows-<yyyyMMdd-HHmmss>.txt` and log the path. The menu item and the environment variable both run it. The file contains window titles; it stays on this Mac.
- [ ] **Step 2: Owner sets the scene.** Stage Manager off. On the laptop:
  - desktop 1: two Chrome windows, one Finder window, one minimised Finder window, Notes hidden with ⌘H;
  - desktop 2: one TextEdit window.

  The owner stays on desktop 1. The builder runs `open --env ARRANGE_IT_ALL_DUMP=1 "build/Build/Products/Debug/Arrange It All.app"` (after quitting the running copy), or the owner uses the menu item.
- [ ] **Step 3: Answer, in the findings file:**
  1. Does `kAXWindowsAttribute` include the TextEdit window on desktop 2?
  2. Is the minimised Finder window in the AX list (with `AXMinimized` true)? Is it in the on-screen CG list?
  3. Does hidden Notes report AX windows? Any on-screen CG windows?
  4. Does every visible AX window have exactly one layer-0 CG window with the same pid and the same bounds (within 2 pt)? Any app with duplicates or misses?
  5. Are AX titles present for all apps without Screen Recording permission?
- [ ] **Step 4: Decision gate.** Task 6's capture rule and Task 8's "another desktop" wording assume: (1) no, (2) AX yes / CG no, (3) AX yes / CG no, (4) yes, (5) yes. If any answer differs, change Task 6 or Task 8 in this plan, record a ruling, and tell the owner before continuing.
- [ ] **Step 5: Commit**

```bash
git add App/Sources docs/superpowers/spikes
git commit -m "spike: window inventory findings and debug dump"
```

---

### Task 2: Core — saved-layout model and storage

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/SavedLayout.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/SavedLayoutStore.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/SavedLayoutStoreTests.swift`

**Interfaces:**
- Produces:
  - `public struct SavedScreen: Codable, Equatable, Sendable { public let id: String; public let frame: CGRect; public let visibleFrame: CGRect }` (memberwise public init). A copy of the `ScreenInfo` it was saved on.
  - `public struct SavedWindow: Codable, Equatable, Sendable { public let bundleID: String; public let appName: String; public let title: String; public let indexInApp: Int; public let screenID: String; public let relativeFrame: CGRect; public let absoluteFrame: CGRect; public let isMinimized: Bool }` (memberwise public init). `relativeFrame` is in fractions of the screen's `visibleFrame`.
  - `public struct SavedLayout: Codable, Equatable, Identifiable, Sendable { public let id: UUID; public var name: String; public let createdAt: Date; public let screens: [SavedScreen]; public let windows: [SavedWindow] }` (memberwise public init).
  - `public enum LoadResult: Equatable, Sendable { case loaded([SavedLayout]); case recovered(backup: URL) }`. After `.recovered`, the app starts with no layouts.
  - `public struct SavedLayoutStore: Sendable { public static let schemaVersion = 1; public static let fileName = "saved-layouts.json"; public init(directory: URL); public func load() throws -> LoadResult; public func save(_ layouts: [SavedLayout]) throws }`
- **Rules:**
  - The file is `{"schemaVersion": 1, "layouts": [...]}`. `save` creates the directory if needed and writes with `.atomic`.
  - `load`: no file → `.loaded([])`. A file that fails to decode, or whose `schemaVersion` is greater than 1, is **moved** to `saved-layouts.unreadable-<unix seconds>.json` in the same directory, and `load` returns `.recovered(backup:)` with that URL. A later `save` writes a fresh `saved-layouts.json` and never touches the backup.
  - Errors other than decoding (permissions, disk) are thrown.

- [ ] **Step 1: Write the failing tests**

```swift
private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}
private let sample = SavedLayout(
    id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, name: "Work",
    createdAt: Date(timeIntervalSince1970: 1_800_000_000),
    screens: [SavedScreen(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))],
    windows: [SavedWindow(bundleID: "com.google.Chrome", appName: "Google Chrome", title: "Inbox", indexInApp: 0, screenID: "mbp",
                          relativeFrame: CGRect(x: 0, y: 0, width: 0.5, height: 1), absoluteFrame: CGRect(x: 0, y: 39, width: 900, height: 1130), isMinimized: false)]
)

@Test func storeRoundTrips() throws {
    let store = SavedLayoutStore(directory: tempDir())
    try store.save([sample])
    #expect(try store.load() == .loaded([sample]))
}
@Test func missingFileLoadsEmpty() throws {
    #expect(try SavedLayoutStore(directory: tempDir()).load() == .loaded([]))
}
@Test func fileCarriesSchemaVersion() throws {
    let dir = tempDir()
    try SavedLayoutStore(directory: dir).save([sample])
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("saved-layouts.json"))) as? [String: Any]
    #expect(json?["schemaVersion"] as? Int == 1)
}
@Test func corruptFileIsBackedUpNotLost() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = Data("{ not json".utf8)
    try bytes.write(to: dir.appendingPathComponent("saved-layouts.json"))
    let store = SavedLayoutStore(directory: dir)
    guard case let .recovered(backup) = try store.load() else { Issue.record("expected recovery"); return }
    #expect(try Data(contentsOf: backup) == bytes)
    try store.save([sample])
    #expect(try Data(contentsOf: backup) == bytes)
    #expect(try store.load() == .loaded([sample]))
}
@Test func newerSchemaIsBackedUpNotOverwritten() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = Data(#"{"schemaVersion": 99, "layouts": []}"#.utf8)
    try bytes.write(to: dir.appendingPathComponent("saved-layouts.json"))
    guard case let .recovered(backup) = try SavedLayoutStore(directory: dir).load() else { Issue.record("expected recovery"); return }
    #expect(try Data(contentsOf: backup) == bytes)
}
```

- [ ] **Step 2: Run and see them fail.** Run: `make test`. Expected: FAIL, `cannot find 'SavedLayoutStore' in scope`.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run and see them pass.** Run: `make test`. Expected: all tests pass.
- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): saved-layout model and safe JSON storage"
```

---

### Task 3: Core — relative frames and the missing-screen fallback

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/RelativeFrames.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/RelativeFrameTests.swift`

**Interfaces:**
- Consumes: `ScreenInfo` (milestone 1).
- Produces:
  - `public func relativeFrame(of frame: CGRect, in area: CGRect) -> CGRect`: fractions, no rounding.
  - `public func absoluteFrame(fromRelative relative: CGRect, in area: CGRect) -> CGRect`: each edge computed exactly, then rounded separately with `.toNearestOrAwayFromZero` (as `zoneFrame` does).
  - `public func restoreFrame(relative: CGRect, savedScreenID: String, screens: [ScreenInfo]) -> CGRect?`
    - The screen with `savedScreenID` if connected; otherwise `screens.first` (the main screen); nil if `screens` is empty.
    - Then keep it inside that screen's `visibleFrame`: shrink any side longer than the area to the area's length, then shift it inside.

- [ ] **Step 1: Write the failing tests**

```swift
private let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))
private let big = ScreenInfo(id: "ext", frame: CGRect(x: -1020, y: -2160, width: 3840, height: 2160), visibleFrame: CGRect(x: -1020, y: -2135, width: 3840, height: 2135))

@Test func relativeFrameRoundTrips() {
    let absolute = CGRect(x: 900, y: 39, width: 900, height: 565)
    let relative = relativeFrame(of: absolute, in: laptop.visibleFrame)
    #expect(relative == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
    #expect(absoluteFrame(fromRelative: relative, in: laptop.visibleFrame) == absolute)
}
@Test func missingScreenFallsBackToMainAtSameRelativePosition() {
    #expect(restoreFrame(relative: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), savedScreenID: "ext", screens: [laptop]) == CGRect(x: 900, y: 39, width: 900, height: 1130))
}
@Test func connectedScreenIsUsedEvenWhenNotMain() {
    #expect(restoreFrame(relative: CGRect(x: 0, y: 0, width: 0.5, height: 1), savedScreenID: "ext", screens: [laptop, big]) == CGRect(x: -1020, y: -2135, width: 1920, height: 2135))
}
@Test func frameIsKeptInsideVisibleArea() {
    #expect(restoreFrame(relative: CGRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5), savedScreenID: "mbp", screens: [laptop]) == CGRect(x: 900, y: 604, width: 900, height: 565))
    #expect(restoreFrame(relative: CGRect(x: -0.1, y: 0, width: 1.2, height: 1), savedScreenID: "mbp", screens: [laptop]) == CGRect(x: 0, y: 39, width: 1800, height: 1130))
    #expect(restoreFrame(relative: .zero, savedScreenID: "mbp", screens: []) == nil)
}
```

- [ ] **Step 2: Run and see them fail.** Run: `make test`. Expected: FAIL, `cannot find 'relativeFrame' in scope`.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run and see them pass.** Run: `make test`. Expected: all tests pass.
- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): relative frames and missing-screen fallback"
```

---

### Task 4: Core — matching saved windows to live ones

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/WindowMatching.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/WindowMatchingTests.swift`

**Interfaces:**
- Consumes: `SavedWindow` (Task 2).
- Produces:
  - `public struct LiveWindow: Equatable, Sendable { public let id: Int; public let bundleID: String; public let title: String; public let indexInApp: Int; public let isMinimized: Bool }` (memberwise public init). `id` is an opaque key the app assigns.
  - `public struct WindowMatch: Equatable, Sendable { public let savedIndex: Int; public let liveID: Int }`
  - `public struct WindowMatches: Equatable, Sendable { public let matches: [WindowMatch]; public let unmatchedSaved: [Int] }`. `matches` sorted by `savedIndex`; `unmatchedSaved` ascending. Both use indices into the `saved` array.
  - `public func matchWindows(saved: [SavedWindow], live: [LiveWindow]) -> WindowMatches`
- **Algorithm** (spec §5.5 step 4). Windows only ever match within the same `bundleID`. Each live window is used at most once. Three passes, each over the still-unmatched saved windows in `saved` order:
  1. **Exact title:** the unused live window with an identical title and the lowest `indexInApp`.
  2. **Close title:** normalise both titles with the *saved* window's `appName`: lowercase; trim; remove a trailing `" - <appname>"`, `" — <appname>"` or `" – <appname>"`; split into words on non-alphanumeric characters, dropping empties. Score = |shared words| ÷ |all words| (Jaccard). Take the unused live window with the highest score ≥ 0.5; on a tie, the lowest `indexInApp`. Two empty word sets score 0.
  3. **Index order:** per app, pair the remaining saved windows (ascending `indexInApp`) with the remaining live windows (ascending `indexInApp`) one-to-one until either runs out.
  - Live windows left over are not touched.

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run and see them fail.** Run: `make test`. Expected: FAIL, `cannot find 'matchWindows' in scope`.
- [ ] **Step 3: Implement** the three passes exactly as above.
- [ ] **Step 4: Run and see them pass.** Run: `make test`. Expected: all tests pass.
- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): match saved windows to live windows"
```

---

### Task 5: Core — the restore plan and the notice text

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/RestorePlan.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/RestorePlanTests.swift`

**Interfaces:**
- Consumes: Tasks 2–4, `ScreenInfo`.
- Produces:
  - `public struct RunningAppInfo: Equatable, Sendable { public let pid: Int32; public let bundleID: String?; public let name: String; public let isRegular: Bool; public let isHidden: Bool }`
  - `public struct OnScreenWindow: Equatable, Sendable { public let pid: Int32; public let layer: Int; public let bounds: CGRect; public let alpha: Double }`
  - `public enum LaunchFailure: Equatable, Sendable { case notInstalled, noWindow }`
  - `public enum SkipReason: Equatable, Sendable { case notInstalled, noWindow, windowsNotFound(Int) }`
  - `public struct SkippedApp: Equatable, Sendable { public let appName: String; public let reason: SkipReason }`
  - `public struct PlannedMove: Equatable, Sendable { public let liveID: Int; public let frame: CGRect; public let unminimize: Bool }`
  - `public struct RestorePlan: Equatable, Sendable { public let moves: [PlannedMove]; public let unhide: [Int32]; public let hide: [Int32]; public let skipped: [SkippedApp] }`
  - `public func appsToLaunch(_ layout: SavedLayout, running: [RunningAppInfo]) -> [String]`: bundle IDs in the layout with no running app, unique, in first-appearance order.
  - `public func appsWithVisibleWindows(_ windows: [OnScreenWindow], apps: [RunningAppInfo], selfPID: Int32) -> Set<Int32>`: pids with at least one window where layer == 0, alpha > 0, width ≥ 100 and height ≥ 100, whose app is regular and is not `selfPID`.
  - `public func planRestore(layout: SavedLayout, screens: [ScreenInfo], apps: [RunningAppInfo], live: [LiveWindow], visibleAppPIDs: Set<Int32>, launchFailures: [String: LaunchFailure]) -> RestorePlan`
    - `moves`: from `matchWindows(saved: layout.windows, live: live)`, in match order. `frame` = `restoreFrame(relative:savedScreenID:screens:)`; matches with a nil frame are dropped. `unminimize` = saved window not minimised and live window minimised.
    - `unhide`: pids of running apps whose bundle ID is in the layout and that are hidden, ascending.
    - `hide`: `visibleAppPIDs` minus the pids of apps whose bundle ID is in the layout, ascending.
    - `skipped`: one entry per app, in first-appearance order in `layout.windows`, using the saved `appName`. A launch failure gives `.notInstalled` or `.noWindow`. Otherwise unmatched saved windows give `.windowsNotFound(count)`.
  - `public func restoreSummary(_ plan: RestorePlan, layoutName: String) -> String?`
    - nil when `skipped` is empty.
    - Otherwise `"Restored <name>: <n> window(s), <k> skipped (<details>)"`. `n` is `moves.count`. `k` counts skipped *apps*. "window"/"windows" agrees with `n`. Details are joined with `"; "`:
      - `.notInstalled` → `"<App> isn't installed"`;
      - `.noWindow` → `"<App> didn't open a window"`;
      - `.windowsNotFound(c)` → `"<App>: <c> window(s) not found, maybe on another desktop"`.

- [ ] **Step 1: Write the failing tests**

```swift
private let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))
private func window(_ bundle: String, _ app: String, _ title: String, x: CGFloat, minimised: Bool = false) -> SavedWindow {
    SavedWindow(bundleID: bundle, appName: app, title: title, indexInApp: 0, screenID: "mbp",
                relativeFrame: CGRect(x: x, y: 0, width: 0.5, height: 1), absoluteFrame: .zero, isMinimized: minimised)
}
private let work = SavedLayout(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, name: "Work", createdAt: Date(timeIntervalSince1970: 0),
    screens: [SavedScreen(id: "mbp", frame: laptop.frame, visibleFrame: laptop.visibleFrame)],
    windows: [window("com.google.Chrome", "Google Chrome", "Inbox", x: 0),
              window("com.microsoft.VSCode", "Code", "arrange-it-all", x: 0.5),
              window("com.tinyspeck.slackmacgap", "Slack", "Slack", x: 0)])
private let apps = [
    RunningAppInfo(pid: 100, bundleID: "com.google.Chrome", name: "Google Chrome", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 200, bundleID: "com.microsoft.VSCode", name: "Code", isRegular: true, isHidden: true),
    RunningAppInfo(pid: 300, bundleID: "com.microsoft.teams2", name: "Microsoft Teams", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 500, bundleID: "com.apple.finder", name: "Finder", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 600, bundleID: "com.apple.WindowManager", name: "WindowManager", isRegular: false, isHidden: false),
    RunningAppInfo(pid: 999, bundleID: "io.github.chetankhatri1.ArrangeItAll", name: "Arrange It All", isRegular: false, isHidden: false),
]

@Test func appsToLaunchAreTheMissingOnesOnce() {
    #expect(appsToLaunch(work, running: apps) == ["com.tinyspeck.slackmacgap"])
}
@Test func visibleAppsIgnoreSelfNonRegularTinyAndOtherLayers() {
    let big = CGRect(x: 0, y: 39, width: 900, height: 1130)
    let windows = [
        OnScreenWindow(pid: 100, layer: 0, bounds: big, alpha: 1),
        OnScreenWindow(pid: 999, layer: 0, bounds: big, alpha: 1),
        OnScreenWindow(pid: 600, layer: 0, bounds: big, alpha: 1),
        OnScreenWindow(pid: 400, layer: 25, bounds: CGRect(x: 593, y: 0, width: 614, height: 56), alpha: 1),
        OnScreenWindow(pid: 300, layer: 0, bounds: CGRect(x: 0, y: 0, width: 40, height: 40), alpha: 1),
        OnScreenWindow(pid: 500, layer: 0, bounds: big, alpha: 0),
    ]
    #expect(appsWithVisibleWindows(windows, apps: apps, selfPID: 999) == [100])
}
@Test func planRestoreCoversMoveUnminimiseUnhideHideAndSkip() {
    let live = [LiveWindow(id: 1, bundleID: "com.google.Chrome", title: "Inbox", indexInApp: 0, isMinimized: true),
                LiveWindow(id: 2, bundleID: "com.microsoft.VSCode", title: "arrange-it-all", indexInApp: 0, isMinimized: false)]
    let plan = planRestore(layout: work, screens: [laptop], apps: apps, live: live, visibleAppPIDs: [100, 300, 500],
                           launchFailures: ["com.tinyspeck.slackmacgap": .notInstalled])
    #expect(plan == RestorePlan(
        moves: [PlannedMove(liveID: 1, frame: CGRect(x: 0, y: 39, width: 900, height: 1130), unminimize: true),
                PlannedMove(liveID: 2, frame: CGRect(x: 900, y: 39, width: 900, height: 1130), unminimize: false)],
        unhide: [200], hide: [300, 500],
        skipped: [SkippedApp(appName: "Slack", reason: .notInstalled)]))
    #expect(restoreSummary(plan, layoutName: "Work") == "Restored Work: 2 windows, 1 skipped (Slack isn't installed)")
}
@Test func summaryNamesEachKindOfSkip() {
    let plan = RestorePlan(moves: [PlannedMove(liveID: 1, frame: .zero, unminimize: false)], unhide: [], hide: [],
                           skipped: [SkippedApp(appName: "Notes", reason: .noWindow), SkippedApp(appName: "Google Chrome", reason: .windowsNotFound(2))])
    #expect(restoreSummary(plan, layoutName: "Home") == "Restored Home: 1 window, 2 skipped (Notes didn't open a window; Google Chrome: 2 windows not found, maybe on another desktop)")
}
@Test func fullSuccessIsSilent() {
    #expect(restoreSummary(RestorePlan(moves: [PlannedMove(liveID: 1, frame: .zero, unminimize: false)], unhide: [], hide: [], skipped: []), layoutName: "Work") == nil)
}
```

- [ ] **Step 2: Run and see them fail.** Run: `make test`. Expected: FAIL, `cannot find 'planRestore' in scope`.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run and see them pass.** Run: `make test`. Expected: all tests pass.
- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): restore plan and notice text"
```

---

### Task 6: App — reading the window inventory

**Files:**
- Create: `App/Sources/Windows/WindowInventory.swift`
- Modify: `App/Sources/Windows/AXWindow.swift`

**Interfaces:**
- Consumes: `AXWindow`, `ScreenReader`, `RunningAppInfo`, `OnScreenWindow`, `relativeFrame`, `screenContaining`.
- Produces:
  - `AXWindow` gains `var title: String`, `var isMinimized: Bool`, `func setMinimized(_ minimized: Bool)` (logs AX errors), and `static func windows(ofPID pid: pid_t) -> [AXWindow]` (the app's `kAXWindowsAttribute`, standard windows only, in AX order).
  - `struct CapturedWindow { let window: AXWindow; let app: RunningAppInfo; let title: String; let frame: CGRect; let isMinimized: Bool; let indexInApp: Int; let screen: ScreenInfo }`
  - `struct Inventory { let windows: [CapturedWindow]; let unreadableApps: [String] }`
  - `@MainActor enum WindowInventory`:
    - `static func runningApps() -> [RunningAppInfo]` (from `NSWorkspace.shared.runningApplications`);
    - `static func onScreenWindows() -> [OnScreenWindow]` (`CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`);
    - `static func capture() -> Inventory`: the windows on the current desktop plus minimised windows, for regular apps other than this one.
- **Capture rule** (confirm or revise at the Task 1 gate):
  - a window that isn't minimised is captured only if a layer-0 on-screen window with the same pid has bounds within 2 pt of its AX frame on every edge (this is how it is known to be on the current desktop);
  - a minimised window is captured with `isMinimized = true`, and its screen is the one containing its frame's centre, or the main screen;
  - `indexInApp` is the window's position in that app's AX list;
  - windows whose `AXFullScreen` attribute is true are skipped (spec §5.11);
  - an app whose `kAXWindowsAttribute` read fails (not merely empty) goes into `unreadableApps` by name.
  - Expose the rule as `static func isOnCurrentDesktop(_ frame: CGRect, minimized: Bool, pid: pid_t, onScreen: [OnScreenWindow]) -> Bool`; Task 8 reuses it.

- [ ] **Step 1: Implement.** Add `Debug ▸ Log inventory` (`#if DEBUG`), which logs each captured window as `app | title | frame | minimised | screen` and the unreadable apps.
- [ ] **Step 2: Verify.** Run: `make test && make run`. Expected: tests pass. With the Task 1 scene set up, `Debug ▸ Log inventory` lists both Chrome windows, the Finder window and the minimised Finder window. It doesn't list TextEdit on desktop 2, or anything from hidden Notes.
- [ ] **Step 3: Commit**

```bash
git add App/Sources
git commit -m "feat: capture the window inventory of the current desktop"
```

---

### Task 7: App — Save Layout

**Files:**
- Create: `App/Sources/SavedLayouts/SavedLayoutLibrary.swift`
- Create: `App/Sources/SavedLayouts/SaveLayoutWindow.swift`
- Create: `App/Sources/SavedLayouts/SaveLayoutView.swift`
- Modify: `App/Sources/ArrangeItAllApp.swift`

**Interfaces:**
- Consumes: `SavedLayoutStore`, `SavedLayout`, `WindowInventory`, `relativeFrame`.
- Produces:
  - `@MainActor final class SavedLayoutLibrary { private(set) var layouts: [SavedLayout]; var onChange: (() -> Void)?; init(store: SavedLayoutStore); func reload() -> LoadResult?;  // nil if reading failed for a reason other than a damaged file (logged) func upsert(_ layout: SavedLayout) throws; func delete(id: UUID) throws }`
    - The store directory is `FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Arrange It All")`.
    - `upsert` replaces an existing layout with the same name (case-insensitive, trimmed), otherwise appends. It saves, then calls `onChange`.
  - `@MainActor final class SaveLayoutWindow { func present(inventory: Inventory, library: SavedLayoutLibrary) }`
- **Flow:**
  1. "Save Layout…" captures the inventory **first**, before anything activates or changes focus.
  2. Then show the window: `NSApp.activate()`, a titled `NSWindow` hosting `SaveLayoutView`, made key so the user can type. This window is the exception to the overlay's no-focus rule. It is centred on the main screen.
  3. `SaveLayoutView`:
     - a name field, focused;
     - windows grouped by app name, one toggle each, all on, labelled with the title (or "Untitled") and "(minimised)" where relevant;
     - a footnote listing `unreadableApps` as "Couldn't read windows of: …";
     - Cancel and Save. Save is disabled while the name is blank or no window is ticked.
  4. On Save:
     - if the name matches an existing layout, ask with an `NSAlert`: "Replace “<name>”?" with Replace and Cancel;
     - build the `SavedLayout` (new `UUID`, `Date()`, the `SavedScreen`s of the current screens, a `SavedWindow` per ticked window with `relativeFrame` in its screen's `visibleFrame`);
     - `upsert` it and close the window;
     - a thrown error shows an `NSAlert` with the error text and keeps the window open.

- [ ] **Step 1: Implement.** Load the library at launch. If `reload()` returns `.recovered(backup)`, show the notice (Task 8's `NoticePanel`; until it exists, log it) "Couldn't read saved layouts. The file was kept as <file name>."
- [ ] **Step 2: Verify by hand (builder may do this).** Run `make run`, then use Save Layout… with name "Test". Expected: the checklist matches `Debug ▸ Log inventory`, and `saved-layouts.json` appears with one layout, readable by eye. Save "test" again: it asks to replace, and after Replace the file still holds one layout.
- [ ] **Step 3: Commit**

```bash
git add App/Sources
git commit -m "feat: save the current desktop as a named layout"
```

---

### Task 8: App — Restore, the menu, Delete, and the notice

**Files:**
- Create: `App/Sources/SavedLayouts/LayoutRestorer.swift`
- Create: `App/Sources/SavedLayouts/NoticePanel.swift`
- Modify: `App/Sources/ArrangeItAllApp.swift`

**Interfaces:**
- Consumes: Tasks 5–7, `WindowMover`.
- Produces:
  - `@MainActor final class LayoutRestorer { private(set) var isRestoring: Bool; func restore(_ layout: SavedLayout) async -> RestorePlan? }`
  - `@MainActor final class NoticePanel { func show(_ text: String) }`: a non-activating, click-through panel at the top centre of the main screen's visible area. It uses the strip's look (black at 85%, radius 10, white system font at 13 pt, 12 pt padding) and fades out after 4 s. A new notice replaces the current one.
- **Restore steps** (a second restore while `isRestoring` is ignored):
  1. **Launch:** `appsToLaunch`. For each bundle ID, at the same time: `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`; if nil, record `.notInstalled`. Otherwise `openApplication(at:configuration:)` with `activates = false`, then poll `AXWindow.windows(ofPID:)` every 0.25 s for up to 10 s; record `.noWindow` if none appears.
  2. **Unhide:** apps in the layout that are hidden.
  3. **Gather:** live windows of every running app in the layout that pass `WindowInventory.isOnCurrentDesktop`, so a window on another desktop is never moved and is reported as not found. These are `LiveWindow`s whose ids index a local `[AXWindow]`; `indexInApp` is the AX order.
  4. **Plan:** `planRestore(…, visibleAppPIDs: appsWithVisibleWindows(onScreenWindows(), apps: runningApps(), selfPID:))`.
  5. **Move:** for each move, un-minimise first if asked, then `WindowMover.move(window, to: frame, within:)`, where `within` is the `visibleFrame` of the screen containing the frame's centre. Put `await Task.yield()` between windows.
  6. **Hide:** `NSRunningApplication(processIdentifier:)?.hide()` for each pid in `plan.hide`.
  7. **Notice:** `restoreSummary`; show it if non-nil.
- **Menu** (rebuilt whenever the library changes):
  - one item per saved layout, by name, which restores it;
  - "No saved layouts" (disabled) when there are none;
  - "Save Layout…";
  - "Delete Saved Layout" ▸ one item per layout, confirmed by `NSAlert` "Delete “<name>”?" with Delete and Cancel (activate the app first);
  - separator;
  - "Pause Arrange It All".

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Check the never-quit rule.** Run: `grep -rn -E 'terminate|forceTerminate' App/Sources`. Expected: only `NSApplication.terminate` for this app's own Quit item.
- [ ] **Step 3: Run the tests and build.** Run: `make test && make build`. Expected: all tests pass, and the build succeeds. **Do not restore a layout yourself** (see Global Constraints).
- [ ] **Step 4: Commit**

```bash
git add App/Sources
git commit -m "feat: restore saved layouts with full switch, delete, notice"
```

---

### Task 9: Checklist, README, owner check, PR

**Files:**
- Create: `docs/manual-tests/saved-layouts.md`
- Modify: `README.md`

- [ ] **Step 1: Write the checklist.** It starts with the precondition: Stage Manager off. Each line has a pass/fail box:
  1. Save "Work" with two Chrome windows, VS Code and Finder on the laptop. The checklist groups them by app. Untick one Finder window. `saved-layouts.json` is readable by eye.
  2. Move those windows around and open Notes. Restore "Work": the windows return; Notes is hidden, not quit; the unticked window is untouched; no notice appears.
  3. Quit VS Code and restore: VS Code opens, and its window goes to its place within about 10 s.
  4. Minimise a Chrome window from the layout and restore: it comes back un-minimised. Hide Chrome with ⌘H and restore: Chrome unhides.
  5. Restore with two Chrome windows whose tabs have changed since saving: each goes to the right place.
  6. Edit one window's `bundleID` in the JSON to `com.example.missing` and relaunch. Restore: the notice says "… isn't installed", and everything else is restored.
  7. Point a window's `bundleID` at an installed app that opens without a window (for example a menu-bar-only app). Restore: the notice says "… didn't open a window" within about 10 s.
  8. Put a layout window on desktop 2 and restore from desktop 1: nothing moves between desktops, and the notice says it wasn't found.
  9. Save on the 43" and restore on the laptop alone: windows land on the laptop in the same relative places.
  10. Delete a layout: it leaves the menu and the file.
  11. Replace the JSON contents with `oops` and relaunch: the notice says the file was kept. The backup file exists, and saving a new layout works.
  12. Idle: run `top -l 2 -s 3 -stats command,cpu,mem | grep "Arrange It All"`. The second sample shows CPU 0.0–0.3% and MEM under 50M.
- [ ] **Step 2: Update the README.** Add a "Saved layouts" section covering save, restore, delete and full switch (open, place, hide; never quits). It says Stage Manager must be off, and that apps reopen with whatever documents or tabs they choose. Add an FAQ line: hiding an app hides its windows on every desktop (a macOS limit).
- [ ] **Step 3: Run the tests and build.** Run: `make test && make build`. Expected: all tests pass, and the build succeeds.
- [ ] **Step 4: Owner check.** The owner works through the checklist. Every failure becomes a fix in this task, or a GitHub issue if the owner agrees it can wait.
- [ ] **Step 5: Commit, push and open the PR** (after milestone 1 has merged, so the PR shows only this plan's commits).

```bash
git add docs/manual-tests README.md
git commit -m "docs: saved layouts checklist and README"
git push -u origin saved-layouts
gh pr create --base main --title "Saved layouts with full switch" --body-file <(printf '%s\n' "Implements docs/superpowers/plans/2026-12-05-saved-layouts.md." "" "Owner checklist results: (paste)")
```
