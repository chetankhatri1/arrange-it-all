# Milestone 1: Drag Picker Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A menu-bar app that, when you drag a window, shows the layout strip and drag-to-edge previews, and snaps the window into the chosen box. This replaces DDPM's drag arranging for daily use.

**Architecture:**
- A pure Swift package, `ArrangeCore`, holds all geometry and gesture logic (no AppKit, no Accessibility), so it is unit-tested with `swift test`.
- A thin AppKit menu-bar app, `ArrangeItAll`, does the platform work:
  - it reads mouse events with global `NSEvent` monitors;
  - it reads and moves windows through the Accessibility API (`AXUIElement`);
  - it draws the strip and preview in a non-activating, click-through panel.
- Core works only in **global top-left-origin coordinates** (the AX/CoreGraphics space). The app converts from AppKit's bottom-left space at the edge.

**Tech Stack:**
- Swift 6 (language mode 6), AppKit, Swift Testing.
- XcodeGen 2.49 (`project.yml` generates the Xcode project) and Xcode 27.2.
- GitHub Actions for CI.

**Spec:** `docs/superpowers/specs/2026-12-05-arrange-it-all-design.md`. Executors read it alongside this plan.

**Where this fits.** This is plan 1 of 4. Each plan ends with a working app:
1. **This plan:** drag picker, edge snapping, core engine, dev signing, CI.
2. Keyboard picker and direct shortcuts, settings window, custom grid editor, layout storage, gaps.
3. Saved layouts with full switch, per-monitor-setup memory, desktops (Spaces), linked layouts.
4. First-run setup, start at login, Sparkle updates, DMG and Homebrew tap, full README, CONTRIBUTING, issue forms.

**Branch:** work on `m1-drag-picker`, not `main`. Open a PR to `main` when Task 10 passes.

## Global Constraints

- **macOS 14 (Sonoma) and later.** Release builds are universal (arm64 + x86_64).
- **Not sandboxed.** The app needs Accessibility permission. Hardened runtime is on.
- **No network traffic at all in this milestone.** Later, the only traffic is the update check.
- **No SIP changes, no code injection into other apps, no kernel or system extension.** No private APIs in this milestone.
- **Never close or quit any app.**
- **The overlay never takes focus, never intercepts clicks meant for apps, and always disappears on mouse-up, even if something fails.**
- **Drag threshold:** "roughly 10–15 pt, tunable". Use **12 pt**.
- **Built-in layouts:** halves, thirds, 6-grid (3×2, equal), quarters, main + side (2:1), full screen.
- **Quality bars:**
  - idle CPU ≈ 0%;
  - memory well under 50 MB;
  - launch under 1 s;
  - the picker strip appears within ~100 ms of the drag threshold;
  - a snap completes within ~200 ms.
- **Coordinates:** AX/CG use top-left global coordinates and AppKit uses bottom-left. Zones divide each screen's `visibleFrame` (excluding the menu bar and Dock).
- **Licence:** MIT. Keep Rectangle's MIT notice on any code borrowed from Rectangle, and credit it in the README.
- **Logging:** `os.Logger` (subsystem = bundle ID). No print statements in shipped code.
- **Developer directory:** every build or test command runs with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. On this Mac the active developer directory is the Command Line Tools, which lack `xcodebuild`. The Makefile exports it.
- **Bundle:**
  - bundle ID `io.github.chetankhatri1.ArrangeItAll`;
  - product name `Arrange It All` (bundle `Arrange It All.app`);
  - module `ArrangeItAll`;
  - version 0.1.0.

## Review Focus

1. **Screens that share edges, partly share them, or sit above or left of the main screen (negative coordinates).** Edge snapping must not fire at a shared edge, and windows must land on the screen under the cursor.
   - Tests: `flipScreenAbovePrimary`, `screenContainingHandlesNegativeCoordinates` (Task 4); `sharedEdgeDoesNotSnap`, `partlySharedEdgeSnapsOnlyWhereOpen` (Task 6).
2. **Drags that aren't window moves** (text selection, Finder file drags, resizing a window by its edge, sliders). These must never show the strip.
   - Tests: `resizeNeverShowsOverlay`, `dragWithoutWindowMovementNeverShowsOverlay`, `mouseDownNotOnWindowIsIgnored` (Task 7).
3. **A mouse-up that never arrives** (⌘-Tab, Mission Control or an app hang mid-drag). The overlay must not stick.
   - Tests: `missedMouseUpIsRecovered`, `mouseUpAlwaysHides` (Task 7); manual check in Task 10.
4. **Windows that can't take the box's size** (fixed or minimum size: System Settings, Calculator). Centre them in the box, and never push them up or left out of it.
   - Tests: `smallerWindowIsCentred`, `oversizedAxisAlignsToBoxEdge` (Task 8).
5. **Small or unusual screens** (the laptop alone, a 1024-pt-wide screen, the Dock on the side). The strip must fit on screen and zones must respect the Dock.
   - Tests: `narrowScreenScalesThumbnails` (Task 5), `mainSideOnOffsetVisibleFrame` (Task 4).

---

### Task 1: Project skeleton, dev signing and CI

**Files:**
- Create: `LICENSE` (MIT, © 2026 the repo owner)
- Create: `README.md`
- Create: `.gitignore`
- Create: `Makefile`
- Create: `project.yml`
- Create: `Config/Base.xcconfig`
- Create: `Config/Local.xcconfig.example`
- Create: `Packages/ArrangeCore/Package.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/ArrangeCore.swift`
- Create: `Packages/ArrangeCore/Tests/ArrangeCoreTests/SmokeTests.swift`
- Create: `App/Sources/ArrangeItAllApp.swift`
- Create: `App/Sources/MenuBar/StatusItemController.swift`
- Create: `.github/workflows/ci.yml`

**Interfaces:**
- Produces:
  - `ArrangeCore.version: String` (`"0.1.0"`);
  - `make test`, `make build`, `make run`;
  - `StatusItemController`: `@MainActor final class StatusItemController { init(); func setMenuItems(_ items: [NSMenuItem]) }`. It inserts items above the separator and "Quit Arrange It All".

- [ ] **Step 0: Branch.** The plan is committed on `main`. Run `git switch -c m1-drag-picker`. All of this plan's work happens on this branch.

- [ ] **Step 1: Owner step, Apple ID in Xcode (one time, ~2 min).** Ask the owner to:
  1. Open Xcode → Settings → Accounts.
  2. Click **+** and add their Apple ID.
  3. Select the Personal Team → **Manage Certificates…** → **+** → **Apple Development**.

  Then run `security find-identity -v -p codesigning`.
  Expected: one `"Apple Development: …"` identity.
  Read the Team ID from `defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier`, or from Xcode's Accounts pane.
  Write `Config/Local.xcconfig` (gitignored) from the example, with that Team ID.
  - **Why:** a stable signing identity keeps the Accessibility grant across rebuilds. If this is skipped, builds fall back to ad-hoc signing, and the owner must re-grant Accessibility after every build.

- [ ] **Step 2: Write the smoke test**

```swift
import Testing
import ArrangeCore

@Test func coreVersionIsSet() {
    #expect(ArrangeCore.version == "0.1.0")
}
```

- [ ] **Step 3: Run it and see it fail**

Run: `make test`
Expected: FAIL. Build error: `cannot find 'ArrangeCore' in scope`, or the package doesn't exist yet.

- [ ] **Step 4: Create the package, project and app shell.**
  - **`Package.swift`:**
    - `swift-tools-version: 6.0`;
    - `platforms: [.macOS(.v14)]`;
    - library `ArrangeCore`;
    - test target `ArrangeCoreTests`.
  - **`ArrangeCore.swift`:** `public enum ArrangeCore { public static let version = "0.1.0" }`.
  - **`project.yml`:**
    - `name: ArrangeItAll`;
    - `deploymentTarget macOS "14.0"`;
    - `configFiles` Debug and Release → `Config/Base.xcconfig`;
    - local package `ArrangeCore` at `Packages/ArrangeCore`;
    - one `application` target `ArrangeItAll`, sources `App/Sources`, depends on package `ArrangeCore`;
    - generated `info` at `App/Info.plist` with:
      - `LSUIElement: true`;
      - `CFBundleDisplayName: "Arrange It All"`;
      - `LSApplicationCategoryType: public.app-category.utilities`;
      - `NSHumanReadableCopyright: "MIT License"`;
    - settings:
      - `PRODUCT_NAME: "Arrange It All"`;
      - `PRODUCT_MODULE_NAME: ArrangeItAll`;
      - `PRODUCT_BUNDLE_IDENTIFIER: io.github.chetankhatri1.ArrangeItAll`;
      - `ENABLE_HARDENED_RUNTIME: YES`;
      - `SWIFT_VERSION: "6.0"`;
      - `MARKETING_VERSION: 0.1.0`;
      - `CURRENT_PROJECT_VERSION: 1`.
  - **`Config/Base.xcconfig`:** `CODE_SIGN_STYLE = Manual`, `CODE_SIGN_IDENTITY = -`, `DEVELOPMENT_TEAM =`, then `#include? "Local.xcconfig"`.
  - **`Local.xcconfig.example`:** `CODE_SIGN_STYLE = Automatic`, `CODE_SIGN_IDENTITY = Apple Development`, `DEVELOPMENT_TEAM = YOURTEAMID`.
  - **`Makefile`:**
    - `export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer`;
    - `project`: `xcodegen generate`;
    - `test`: `cd Packages/ArrangeCore && swift test`;
    - `build` (depends on `project`): `xcodebuild -project ArrangeItAll.xcodeproj -scheme ArrangeItAll -configuration Debug -derivedDataPath build -allowProvisioningUpdates -quiet build`;
    - `run` (depends on `build`): `pkill -x "Arrange It All" || true; open "build/Build/Products/Debug/Arrange It All.app"`.
  - **`.gitignore`:** `build/`, `.build/`, `*.xcodeproj/`, `Config/Local.xcconfig`, `.superpowers/`, `.DS_Store`.
  - **`ArrangeItAllApp.swift`:** an `@main` `NSApplicationDelegate` app with no windows that creates `StatusItemController` at launch.
  - **`StatusItemController`:**
    - `NSStatusItem` with the SF Symbol `rectangle.split.3x2` as a template image;
    - accessibility description "Arrange It All";
    - the menu ends with a separator and "Quit Arrange It All" (⌘Q).
  - **`README.md`:**
    - name and one-line description;
    - "Early development" status;
    - "Build from source" (`brew install xcodegen`, copy `Local.xcconfig.example`, `make run`);
    - why it needs Accessibility;
    - licence;
    - "Thanks: Rectangle (MIT)".
  - **`ci.yml`:**
    - runs on `macos-15`, on push and pull_request;
    - steps: `actions/checkout` **pinned to the v4 release's commit SHA**; `cd Packages/ArrangeCore && swift test`; `brew install xcodegen && xcodegen generate`; `xcodebuild -project ArrangeItAll.xcodeproj -scheme ArrangeItAll -configuration Debug CODE_SIGNING_ALLOWED=NO -quiet build`.
  - Install XcodeGen locally: `brew install xcodegen`.

- [ ] **Step 5: Run the tests, build and launch**

Run: `make test`
Expected: `Test run with 1 test passed`.

Run: `make run && sleep 2 && codesign -dv "build/Build/Products/Debug/Arrange It All.app" 2>&1 | grep Authority | head -1`
Expected:
- a `rectangle.split.3x2` icon appears in the menu bar, with a working Quit item and no Dock icon;
- output `Authority=Apple Development: …`. Ad-hoc output means Step 1 wasn't done; stop and tell the owner.

- [ ] **Step 6: Commit**

```bash
git add LICENSE README.md .gitignore Makefile project.yml Config/Base.xcconfig Config/Local.xcconfig.example Packages App .github
git commit -m "chore: project skeleton, dev signing and CI"
```

---

### Task 2: Accessibility permission gate

**Files:**
- Create: `App/Sources/Accessibility/AccessibilityPermission.swift`
- Modify: `App/Sources/ArrangeItAllApp.swift`
- Modify: `App/Sources/MenuBar/StatusItemController.swift`

**Interfaces:**
- Consumes: `StatusItemController.setMenuItems(_:)`.
- Produces:
  - `enum AccessibilityPermission { static var isTrusted: Bool; static func openSettings(); @MainActor static func whenTrusted(_ action: @escaping @MainActor () -> Void) }`.
  - `whenTrusted` runs `action` immediately if trusted. Otherwise it polls every 2 s, and stops polling once trusted.
  - The app delegate calls `AccessibilityPermission.whenTrusted { … }` to start features. Task 10 puts the drag monitors there.

- [ ] **Step 1: Implement.**
  - `isTrusted` uses `AXIsProcessTrusted()`.
  - `openSettings()` opens `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`.
  - While untrusted:
    - the menu shows "Grant Accessibility Permission…", which calls `openSettings()`;
    - the status icon uses the SF Symbol `exclamationmark.triangle`.
  - Once trusted, that item is removed and the normal icon returns.

- [ ] **Step 2: Verify by hand**

Run: `make run`
Expected (first run):
- the warning icon shows, and the menu item opens the Accessibility pane;
- after the owner enables "Arrange It All", the icon changes within 2 s without relaunching.

Rebuild with `make run` again. Expected: still trusted, with no warning icon. This proves stable signing.

- [ ] **Step 3: Commit**

```bash
git add App/Sources
git commit -m "feat: accessibility permission gate in the menu bar"
```

---

### Task 3: Spike, how the drag strip feels (throwaway; the owner checks it on the 43")

This task proves the riskiest part (spec §9.1) before the real code is written. **No tests, no review gate.** The code is deleted at the end; only the findings are kept.

**Files:**
- Create (spike branch only): `App/Sources/Spike/SpikeDrag.swift`
- Create (kept): `docs/superpowers/spikes/2026-12-drag-strip.md`

- [ ] **Step 0: Owner step, turn off the other window movers for testing.** These react to the same drags and would muddy every answer below and the Task 10 checklist. The owner turns them off; the builder only changes them with the owner's explicit OK:
  - DDPM's Easy Arrange, in DDPM's settings (DDPM stays running for monitor controls);
  - System Settings → Desktop & Dock → "Drag windows to screen edges to tile" and "Hold ⌥ key while dragging windows to tile";
  - Stage Manager;
  - Rectangle, if it's running.
- [ ] **Step 1: Branch.** `git switch -c spike/drag-strip`.
- [ ] **Step 2: Hack it.**
  - Install a global `NSEvent` monitor for left-mouse down, dragged and up.
  - At mouse-down, get the AX window under the cursor and its position.
  - Once the cursor has moved ≥12 pt *and* that window's AX position has changed, show a borderless, `.nonactivatingPanel`, `ignoresMouseEvents = true` `NSPanel` at level `.floating`, at the top-centre of the screen under the cursor. Draw one 3×2 grid thumbnail 160 pt wide, and highlight the cell under the cursor.
  - On mouse-up over a cell, set the window's AX position and size to the matching 6-grid box of that screen's `visibleFrame`. Try it both synchronously and inside `DispatchQueue.main.async`.
- [ ] **Step 3: Owner check.** With the U4323QE connected, the owner tries it in Chrome, VS Code, Finder, Terminal and System Settings. The builder records the answers to:
  1. Does the strip appear for every window drag, and never for text selection or file drags?
  2. Does it stay above the window being dragged?
  3. Does the window land correctly first time? Which works: synchronous or async move?
  4. Is a 160-pt thumbnail a good size on the 43"? Too small, or too big?
  5. Any visible lag before it appears?
- [ ] **Step 4: Write the findings** in `docs/superpowers/spikes/2026-12-drag-strip.md`: answers, surprises, recommended values.
- [ ] **Step 5: Keep the findings, drop the code.**

```bash
git switch m1-drag-picker
git checkout spike/drag-strip -- docs/superpowers/spikes/2026-12-drag-strip.md
git add docs/superpowers/spikes && git commit -m "docs: drag strip spike findings"
git branch -D spike/drag-strip
```

- [ ] **Step 6: Decision gate.** Tasks 7–10 assume:
  - global `NSEvent` monitors;
  - an async move after mouse-up;
  - a `.floating` panel level;
  - 160-pt thumbnails.

  If the findings contradict any of these, update those tasks in this plan, and tell the owner, before continuing.

---

### Task 4: Core — screens, coordinates, layouts and zone frames

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Screens.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Layouts.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/ZoneFrames.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/ScreensTests.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/ZoneFrameTests.swift`

**Interfaces:**
- Produces:
  - `public struct ScreenInfo: Equatable, Sendable { public let id: String; public let frame: CGRect; public let visibleFrame: CGRect; public init(id: String, frame: CGRect, visibleFrame: CGRect) }`. Both rects use top-left global coordinates.
  - `public enum CoordinateSpace { public static func flip(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect; public static func flip(_ point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint }`. It converts AppKit ↔ top-left and is its own inverse.
  - `public func screenContaining(_ point: CGPoint, in screens: [ScreenInfo]) -> ScreenInfo?`
  - `public struct Zone: Equatable, Codable, Sendable { public let column: Int; public let row: Int; public let columnSpan: Int; public let rowSpan: Int }`
  - `public struct Layout: Identifiable, Equatable, Codable, Sendable { public let id: String; public let name: String; public let columns: Int; public let rows: Int; public let zones: [Zone] }`. Zones are ordered row-major; this order is the box numbering used everywhere.
  - `public enum BuiltInLayouts { public static let halves, thirds, sixGrid, mainSide, quarters, fullScreen: Layout; public static let all: [Layout]; public static func layout(id: String) -> Layout? }`
    - IDs: `"halves"`, `"thirds"`, `"six-grid"`, `"main-side"`, `"quarters"`, `"full-screen"`.
    - `all` is in strip order: halves, thirds, six-grid, main-side, quarters, full-screen.
    - Main-side is 3 columns × 1 row with zones (0,0,span 2) and (2,0,span 1).
  - `public func zoneFrame(_ zone: Zone, in layout: Layout, on area: CGRect, gap: CGFloat = 0) -> CGRect`
    - Gap `g` applies at the outer edges and between cells: cell width = `(area.width − g·(columns+1)) / columns`.
    - Compute the exact edges, then round `minX`, `maxX`, `minY` and `maxY` **separately** with `.toNearestOrAwayFromZero`, so neighbouring zones share an edge exactly.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func flipIsItsOwnInverse() {
    let r = CGRect(x: 100, y: 200, width: 300, height: 400)
    let f = CoordinateSpace.flip(r, primaryScreenHeight: 1000)
    #expect(f == CGRect(x: 100, y: 400, width: 300, height: 400))
    #expect(CoordinateSpace.flip(f, primaryScreenHeight: 1000) == r)
}
@Test func flipScreenAbovePrimary() {   // 43" above a 982-pt-tall laptop, shifted left
    let appKit = CGRect(x: -1164, y: 982, width: 3840, height: 2160)
    #expect(CoordinateSpace.flip(appKit, primaryScreenHeight: 982) == CGRect(x: -1164, y: -2160, width: 3840, height: 2160))
}
@Test func screenContainingHandlesNegativeCoordinates() {
    let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 33, width: 1512, height: 949))
    let ext = ScreenInfo(id: "ext", frame: CGRect(x: -1164, y: -2160, width: 3840, height: 2160), visibleFrame: CGRect(x: -1164, y: -2135, width: 3840, height: 2135))
    #expect(screenContaining(CGPoint(x: -500, y: -10), in: [laptop, ext])?.id == "ext")
    #expect(screenContaining(CGPoint(x: 10, y: 10), in: [laptop, ext])?.id == "mbp")
    #expect(screenContaining(CGPoint(x: 3000, y: 500), in: [laptop, ext]) == nil)
}
@Test func sixGridBottomRightOn43() {
    let area = CGRect(x: 0, y: 25, width: 3840, height: 2135)
    let six = BuiltInLayouts.sixGrid
    #expect(zoneFrame(six.zones[5], in: six, on: area) == CGRect(x: 2560, y: 1093, width: 1280, height: 1067))
    #expect(zoneFrame(six.zones[0], in: six, on: area) == CGRect(x: 0, y: 25, width: 1280, height: 1068))
}
@Test func mainSideOnOffsetVisibleFrame() {   // Dock on the left
    let area = CGRect(x: 80, y: 25, width: 3760, height: 2135)
    let ms = BuiltInLayouts.mainSide
    #expect(zoneFrame(ms.zones[0], in: ms, on: area) == CGRect(x: 80, y: 25, width: 2507, height: 2135))
    #expect(zoneFrame(ms.zones[1], in: ms, on: area) == CGRect(x: 2587, y: 25, width: 1253, height: 2135))
}
@Test func gapAppliesOutsideAndBetween() {
    let area = CGRect(x: 0, y: 0, width: 1000, height: 500)
    let h = BuiltInLayouts.halves
    #expect(zoneFrame(h.zones[0], in: h, on: area, gap: 10) == CGRect(x: 10, y: 10, width: 485, height: 480))
    #expect(zoneFrame(h.zones[1], in: h, on: area, gap: 10) == CGRect(x: 505, y: 10, width: 485, height: 480))
}
@Test func builtInLayoutsAreValid() {
    #expect(BuiltInLayouts.all.map(\.id) == ["halves", "thirds", "six-grid", "main-side", "quarters", "full-screen"])
    for layout in BuiltInLayouts.all {
        for z in layout.zones {
            #expect(z.column + z.columnSpan <= layout.columns && z.row + z.rowSpan <= layout.rows)
        }
    }
    #expect(BuiltInLayouts.layout(id: "six-grid") == BuiltInLayouts.sixGrid)
}
```

- [ ] **Step 2: Run and see them fail**

Run: `make test`
Expected: FAIL. Compile errors such as `cannot find 'CoordinateSpace' in scope`.

- [ ] **Step 3: Implement** the types and functions in the Interfaces block. `ScreenInfo.id` is an opaque string; the app fills it in Task 10.

- [ ] **Step 4: Run and see them pass**

Run: `make test`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): screens, coordinates, built-in layouts and zone frames"
```

---

### Task 5: Core — picker strip geometry and hit-testing

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Strip.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/StripTests.swift`

**Interfaces:**
- Consumes: `ScreenInfo`, `Layout`, `zoneFrame` (Task 4).
- Produces:
  - `public struct StripMetrics: Equatable, Sendable { public var thumbnailWidth: CGFloat = 160; public var spacing: CGFloat = 12; public var padding: CGFloat = 12; public var topInset: CGFloat = 24; public var maxWidthFraction: CGFloat = 0.9; public var cellInset: CGFloat = 4; public static let standard = StripMetrics() }`
  - `public struct StripThumbnail: Equatable, Sendable { public let layoutID: String; public let frame: CGRect; public let cells: [CGRect] }`. `cells` follows the layout's zone order and is computed with `zoneFrame(…, on: frame.insetBy(dx: cellInset, dy: cellInset), gap: 0)`.
  - `public struct StripGeometry: Equatable, Sendable { public let screenID: String; public let frame: CGRect; public let thumbnails: [StripThumbnail] }`
  - `public struct SnapTarget: Equatable, Sendable { public let layoutID: String; public let zoneIndex: Int; public let screenID: String }`
  - `public func makeStrip(layouts: [Layout], on screen: ScreenInfo, metrics: StripMetrics = .standard) -> StripGeometry`
    - Thumbnail height = `round(width × visibleFrame.height / visibleFrame.width)`.
    - If the natural strip width exceeds `maxWidthFraction × visibleFrame.width`, the thumbnail width becomes `floor((that limit − 2·padding − (n−1)·spacing) / n)`.
    - Strip `x = round(visibleFrame.midX − width/2)`; `y = visibleFrame.minY + topInset`.
  - `public func hitTest(_ point: CGPoint, in strip: StripGeometry) -> SnapTarget?`
    - Returns nil outside every thumbnail frame.
    - Inside a thumbnail, clamp the point into the inset cell area (to at most `maxX − 0.5` and `maxY − 0.5`, because `CGRect.contains` excludes the max edges), then return the cell containing it. That way there are no dead spots inside a thumbnail.

- [ ] **Step 1: Write the failing tests**

```swift
private let ext = ScreenInfo(id: "ext", frame: CGRect(x: 0, y: 0, width: 3840, height: 2160), visibleFrame: CGRect(x: 0, y: 25, width: 3840, height: 2135))

@Test func stripOn43IsCentredBelowMenuBar() {
    let s = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(s.frame == CGRect(x: 1398, y: 49, width: 1044, height: 113))
    #expect(s.thumbnails[0].frame == CGRect(x: 1410, y: 61, width: 160, height: 89))
    #expect(s.thumbnails[2].layoutID == "six-grid")
    #expect(s.thumbnails[2].frame == CGRect(x: 1754, y: 61, width: 160, height: 89))
    #expect(s.thumbnails[2].cells[3] == CGRect(x: 1758, y: 106, width: 51, height: 40))
}
@Test func hitTestFindsCellAndScreen() {
    let s = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(hitTest(CGPoint(x: 1770, y: 120), in: s) == SnapTarget(layoutID: "six-grid", zoneIndex: 3, screenID: "ext"))
    #expect(hitTest(CGPoint(x: 1755, y: 63), in: s) == SnapTarget(layoutID: "six-grid", zoneIndex: 0, screenID: "ext"))  // thumbnail margin clamps in
    #expect(hitTest(CGPoint(x: 1576, y: 100), in: s) == nil)   // between thumbnails
    #expect(hitTest(CGPoint(x: 1400, y: 55), in: s) == nil)    // strip padding
    #expect(hitTest(CGPoint(x: 100, y: 1000), in: s) == nil)   // elsewhere on screen
}
@Test func narrowScreenScalesThumbnails() {
    let small = ScreenInfo(id: "s", frame: CGRect(x: 0, y: 0, width: 1024, height: 768), visibleFrame: CGRect(x: 0, y: 25, width: 1024, height: 743))
    let s = makeStrip(layouts: BuiltInLayouts.all, on: small)
    #expect(s.thumbnails.allSatisfy { $0.frame.width == 139 })
    #expect(s.frame.width == 918)
    #expect(s.frame.minX == 53)
    #expect(s.frame.maxX <= small.visibleFrame.maxX)
}
```

- [ ] **Step 2: Run and see them fail**

Run: `make test`
Expected: FAIL. `cannot find 'makeStrip' in scope`.

- [ ] **Step 3: Implement** `makeStrip` and `hitTest` per the Interfaces block.

- [ ] **Step 4: Run and see them pass**

Run: `make test`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): picker strip geometry and hit-testing"
```

---

### Task 6: Core — edge snapping and target resolution

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/EdgeSnap.swift`
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Targets.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/EdgeSnapTests.swift`

**Interfaces:**
- Consumes: Tasks 4 and 5.
- Produces:
  - `public enum EdgeRegion: Equatable, Sendable { case left, right, top, topLeft, topRight, bottomLeft, bottomRight; public var layoutID: String; public var zoneIndex: Int }`
    - Mapping:
      - `left` → halves 0;
      - `right` → halves 1;
      - `top` → full-screen 0;
      - `topLeft` → quarters 0, `topRight` → quarters 1, `bottomLeft` → quarters 2, `bottomRight` → quarters 3.
  - `public struct EdgeMetrics: Equatable, Sendable { public var edgeThreshold: CGFloat = 6; public var cornerSize: CGFloat = 40; public static let standard = EdgeMetrics() }`
  - `public func edgeRegion(at point: CGPoint, on screen: ScreenInfo, allScreens: [ScreenInfo], strip: StripGeometry?, metrics: EdgeMetrics = .standard) -> EdgeRegion?`
    - Measure against `screen.frame`, not the visible frame. The bottom edge alone never snaps.
    - A side is **open at this point** only if the point 1 pt beyond that side (same y for left/right, same x for top) is in no screen of `allScreens`.
    - A corner needs the point within `edgeThreshold` of an open left or right side *and* within `cornerSize` of the top or bottom.
    - `top` needs the point within `edgeThreshold` of an open top, outside the strip's horizontal span.
  - `public func resolveTarget(at point: CGPoint, screens: [ScreenInfo], strip: StripGeometry?) -> SnapTarget?`. A strip hit wins; otherwise the edge region of the screen containing the point.
  - `public func targetFrame(for target: SnapTarget, screens: [ScreenInfo], gap: CGFloat = 0) -> CGRect?`. It looks up the layout with `BuiltInLayouts.layout(id:)`; plan 2 swaps in a layout store. It returns nil for an unknown layout or screen.

- [ ] **Step 1: Write the failing tests**

```swift
private let mbp = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 33, width: 1512, height: 949))
private let ext = ScreenInfo(id: "ext", frame: CGRect(x: 1512, y: 0, width: 3840, height: 2160), visibleFrame: CGRect(x: 1512, y: 25, width: 3840, height: 2135))
private let both = [mbp, ext]

@Test func openEdgesSnap() {
    #expect(edgeRegion(at: CGPoint(x: 2, y: 500), on: mbp, allScreens: both, strip: nil) == .left)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 1000), on: ext, allScreens: both, strip: nil) == .right)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 3), on: ext, allScreens: both, strip: nil) == .topRight)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 2150), on: ext, allScreens: both, strip: nil) == .bottomRight)
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 1), on: ext, allScreens: both, strip: nil) == .top)
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 2158), on: ext, allScreens: both, strip: nil) == nil)  // bottom edge alone
}
@Test func sharedEdgeDoesNotSnap() {
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 500), on: mbp, allScreens: both, strip: nil) == nil)
    #expect(edgeRegion(at: CGPoint(x: 1513, y: 500), on: ext, allScreens: both, strip: nil) == nil)
}
@Test func partlySharedEdgeSnapsOnlyWhereOpen() {
    let lowExt = ScreenInfo(id: "ext", frame: CGRect(x: 1512, y: 300, width: 3840, height: 2160), visibleFrame: CGRect(x: 1512, y: 325, width: 3840, height: 2135))
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 100), on: mbp, allScreens: [mbp, lowExt], strip: nil) == .right)
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 500), on: mbp, allScreens: [mbp, lowExt], strip: nil) == nil)
}
@Test func topEdgeUnderStripDoesNotMaximise() {
    let strip = makeStrip(layouts: BuiltInLayouts.all, on: ext)   // spans x 2910...3954
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 1), on: ext, allScreens: both, strip: strip) == nil)
    #expect(edgeRegion(at: CGPoint(x: 2000, y: 1), on: ext, allScreens: both, strip: strip) == .top)
}
@Test func stripHitWinsThenEdges() {
    let strip = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(resolveTarget(at: CGPoint(x: 1512 + 1770, y: 120), screens: both, strip: strip) == SnapTarget(layoutID: "six-grid", zoneIndex: 3, screenID: "ext"))
    #expect(resolveTarget(at: CGPoint(x: 5350, y: 3), screens: both, strip: nil) == SnapTarget(layoutID: "quarters", zoneIndex: 1, screenID: "ext"))
}
@Test func targetFrameUsesScreenVisibleFrame() {
    #expect(targetFrame(for: SnapTarget(layoutID: "halves", zoneIndex: 1, screenID: "ext"), screens: both) == CGRect(x: 3432, y: 25, width: 1920, height: 2135))
    #expect(targetFrame(for: SnapTarget(layoutID: "nope", zoneIndex: 0, screenID: "ext"), screens: both) == nil)
}
```

- [ ] **Step 2: Run and see them fail**

Run: `make test`
Expected: FAIL. `cannot find 'edgeRegion' in scope`.

- [ ] **Step 3: Implement** per the Interfaces block.

- [ ] **Step 4: Run and see them pass**

Run: `make test`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): edge snapping with shared-edge rules and target resolution"
```

---

### Task 7: Core — the drag gesture tracker

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/DragTracker.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/DragTrackerTests.swift`

**Interfaces:**
- Produces:
  - `public enum DragEvent: Equatable, Sendable { case mouseDown(at: CGPoint, windowFrame: CGRect?); case mouseDragged(to: CGPoint, windowFrame: CGRect?); case mouseUp(at: CGPoint); case escape }`
    - `windowFrame` on `mouseDown` is the frame of the standard window under the cursor, or nil if there is none.
    - On `mouseDragged` it is that same window's current frame. It may be nil after the gesture is confirmed; the app stops reading AX then.
  - `public enum DragPhase: Equatable, Sendable { case idle, pressed(start: CGPoint, frame: CGRect), moving, suppressed, ignored }`
  - `public enum DragAction: Equatable, Sendable { case showOverlay, updatePointer(CGPoint), hideOverlay, commit(at: CGPoint) }`
  - `public struct DragTracker: Sendable { public init(threshold: CGFloat = 12); public private(set) var phase: DragPhase; public mutating func handle(_ event: DragEvent) -> [DragAction] }`
- **Rules:**
  - **`mouseDown`:**
    - if `phase != .idle`, first emit `.hideOverlay` (this recovers a lost mouse-up);
    - then go to `.pressed` if there is a frame, or `.ignored` if not.
  - **`mouseDragged` in `.pressed`:**
    - the frame's size differs from the start → `.ignored` (a resize);
    - the distance from start ≥ threshold, *and* the frame's origin differs from the start, *and* the size is equal → `.moving`, emitting `[.showOverlay, .updatePointer(p)]`;
    - otherwise stay `.pressed`. This includes a nil frame, meaning the AX read failed; treat it as no information.
  - **`mouseDragged` in `.moving`:** `[.updatePointer(p)]`.
  - **`escape` in `.moving`:** `.suppressed`, emitting `[.hideOverlay]`.
  - **`mouseUp`:** always emits `.hideOverlay`. If the phase was `.moving`, it also emits `.commit(at: p)`. The phase becomes `.idle`.
  - **Any other combination:** no actions.

- [ ] **Step 1: Write the failing tests**

```swift
private let start = CGRect(x: 0, y: 0, width: 800, height: 600)

@Test func windowMoveShowsOverlayAfterThreshold() {
    var t = DragTracker()
    #expect(t.handle(.mouseDown(at: CGPoint(x: 100, y: 100), windowFrame: start)).isEmpty)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 105, y: 100), windowFrame: start.offsetBy(dx: 5, dy: 0))).isEmpty)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 113, y: 100), windowFrame: start.offsetBy(dx: 13, dy: 0))) == [.showOverlay, .updatePointer(CGPoint(x: 113, y: 100))])
    #expect(t.phase == .moving)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 200, y: 150), windowFrame: nil)) == [.updatePointer(CGPoint(x: 200, y: 150))])
}
@Test func mouseUpWhileMovingCommits() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.mouseUp(at: CGPoint(x: 30, y: 5))) == [.hideOverlay, .commit(at: CGPoint(x: 30, y: 5))])
    #expect(t.phase == .idle)
}
@Test func resizeNeverShowsOverlay() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 40, y: 0), windowFrame: CGRect(x: 0, y: 0, width: 840, height: 600))).isEmpty)
    #expect(t.phase == .ignored)
    #expect(t.handle(.mouseUp(at: CGPoint(x: 40, y: 0))) == [.hideOverlay])
}
@Test func dragWithoutWindowMovementNeverShowsOverlay() {   // text selection, slider, file drag
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 300, y: 0), windowFrame: start)).isEmpty)
    #expect(t.phase == .pressed(start: .zero, frame: start))
}
@Test func mouseDownNotOnWindowIsIgnored() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: nil))
    #expect(t.phase == .ignored)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 300, y: 0), windowFrame: nil)).isEmpty)
}
@Test func escapeSuppressesUntilMouseUp() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.escape) == [.hideOverlay])
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 60, y: 0), windowFrame: nil)).isEmpty)
    #expect(t.handle(.mouseUp(at: CGPoint(x: 60, y: 0))) == [.hideOverlay])
}
@Test func missedMouseUpIsRecovered() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.mouseDown(at: CGPoint(x: 5, y: 5), windowFrame: start)) == [.hideOverlay])
    #expect(t.phase == .pressed(start: CGPoint(x: 5, y: 5), frame: start))
}
@Test func mouseUpAlwaysHides() {
    var t = DragTracker()
    #expect(t.handle(.mouseUp(at: .zero)) == [.hideOverlay])
}
```

- [ ] **Step 2: Run and see them fail**

Run: `make test`
Expected: FAIL. `cannot find 'DragTracker' in scope`.

- [ ] **Step 3: Implement** `DragTracker.handle(_:)` per the rules above.

- [ ] **Step 4: Run and see them pass**

Run: `make test`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore
git commit -m "feat(core): drag gesture tracker"
```

---

### Task 8: App — reading and moving windows

**Files:**
- Create: `Packages/ArrangeCore/Sources/ArrangeCore/Fit.swift`
- Test: `Packages/ArrangeCore/Tests/ArrangeCoreTests/FitTests.swift`
- Create: `App/Sources/Windows/AXWindow.swift`
- Create: `App/Sources/Windows/WindowMover.swift`
- Create: `App/Sources/Screens/ScreenReader.swift`
- Modify: `App/Sources/MenuBar/StatusItemController.swift` (DEBUG-only menu)

**Interfaces:**
- Consumes: `ScreenInfo`, `CoordinateSpace`, `zoneFrame`, `BuiltInLayouts`.
- Produces:
  - **Core:** `public func fittedFrame(actualSize: CGSize, in target: CGRect) -> CGRect`. On each axis: centre if the actual size is smaller than the target, otherwise align to the target's minimum edge.
  - **`struct AXWindow`:**
    - `let element: AXUIElement`;
    - `let pid: pid_t`;
    - `static func at(_ point: CGPoint) -> AXWindow?` (top-left global point);
    - `static func focused() -> AXWindow?`;
    - `var frame: CGRect?`.
    - `at` uses `AXUIElementCopyElementAtPosition` on the system-wide element, then the element's `kAXWindowAttribute`, or the element itself if its role is `kAXWindowRole`.
    - It returns nil unless the subrole is `kAXStandardWindowSubrole`, and for this app's own windows.
  - **`enum WindowMover`:** `@MainActor static func move(_ window: AXWindow, to target: CGRect)`.
    1. If the app element's `"AXEnhancedUserInterface"` is true, set it false, and restore it at the end. This is the technique Rectangle uses for Chromium/Electron; credit it in a code comment.
    2. Set size, then position, then size.
    3. Read the frame back. If its size differs from the target, set the position to `fittedFrame(actualSize:in:).origin`.
    4. Log AX errors and never throw.
  - **`enum ScreenReader`:** `@MainActor static func currentScreens() -> [ScreenInfo]`.
    - Use `NSScreen.screens`, flipped with `CoordinateSpace.flip` using the height of `NSScreen.screens[0].frame`.
    - `id` = `CGDisplayCreateUUIDFromDisplayID(displayID)` as a string, where `displayID` comes from `deviceDescription["NSScreenNumber"]`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func smallerWindowIsCentred() {
    #expect(fittedFrame(actualSize: CGSize(width: 400, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800)) == CGRect(x: 300, y: 250, width: 400, height: 300))
}
@Test func oversizedAxisAlignsToBoxEdge() {
    #expect(fittedFrame(actualSize: CGSize(width: 1200, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800)) == CGRect(x: 0, y: 250, width: 1200, height: 300))
}
```

- [ ] **Step 2: Run and see them fail**

Run: `make test`
Expected: FAIL. `cannot find 'fittedFrame' in scope`.

- [ ] **Step 3: Implement** `fittedFrame`, `AXWindow`, `WindowMover` and `ScreenReader`. Add a `#if DEBUG` menu "Debug ▸ Snap front window to 6-grid box 1–6". It uses `AXWindow.focused()`, the screen containing the window's centre, and `zoneFrame`.

- [ ] **Step 4: Run the tests, then verify by hand**

Run: `make test`
Expected: all tests pass.

Run: `make run`. Then use Debug ▸ Snap on each of these: a Finder window; a Chrome or VS Code window (Electron); and System Settings (fixed width).
Expected:
- each lands in the box on the screen it's on, with no animation fight;
- System Settings sits centred horizontally in the box.

Repeat on the 43" if it's connected.

- [ ] **Step 5: Commit**

```bash
git add Packages/ArrangeCore App/Sources
git commit -m "feat: read and move windows via Accessibility"
```

---

### Task 9: App — the overlay (strip and preview)

**Files:**
- Create: `App/Sources/Overlay/OverlayController.swift`
- Create: `App/Sources/Overlay/StripView.swift`
- Create: `App/Sources/Overlay/PreviewView.swift`
- Modify: `App/Sources/MenuBar/StatusItemController.swift` (DEBUG-only menu)

**Interfaces:**
- Consumes: `StripGeometry`, `SnapTarget`, `ScreenInfo`, `CoordinateSpace`.
- Produces:
  - `@MainActor final class OverlayController { init(); func show(strip: StripGeometry?, on screen: ScreenInfo); func update(hovered: SnapTarget?, preview: CGRect?); func hide() }`
  - `strip` may be nil (edge preview only).
  - `preview` uses top-left global coordinates.
  - `hide()` is idempotent and cheap: it orders the panel out without destroying it.
- **Panel:**
  - one reused `NSPanel` with `styleMask [.borderless, .nonactivatingPanel]`, level `.floating`;
  - `ignoresMouseEvents = true`, `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false`;
  - `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`;
  - shown with `orderFrontRegardless()`, never `makeKey`;
  - framed to the screen's `frame`, converted back to AppKit coordinates;
  - content views have `isFlipped = true`, so local = global − `screen.frame.origin`.
- **Look** (matches mockup A):
  - strip background: black at 85% opacity, corner radius 10;
  - thumbnails: white at 12%, radius 4;
  - cells: white at 55%, drawn inset by 1.5 pt, radius 2;
  - hovered cell: `NSColor.systemBlue`;
  - preview: `systemBlue` at 32% fill with a 2-pt `systemBlue` border, radius 6;
  - appearing: 0.1 s fade-in plus an 8-pt slide down (strip only).

- [ ] **Step 1: Implement** the controller and views. Add a `#if DEBUG` menu "Debug ▸ Preview strip (3 s)". It shows the strip on the screen under the mouse, hovers six-grid box 5 with its preview frame from `targetFrame`, then calls `hide()`.

- [ ] **Step 2: Verify by hand**

Run: `make run`. Use Debug ▸ Preview strip while a text field in another app has focus.
Expected:
- the strip appears at the top-centre of that screen;
- six-grid box 5 is blue, and a blue preview fills the bottom-right sixth;
- typing still goes to the other app (no focus steal);
- clicks pass through during the 3 s;
- everything disappears after 3 s.

Check it on both screens if the 43" is connected.

- [ ] **Step 3: Commit**

```bash
git add App/Sources
git commit -m "feat: click-through overlay for the strip and snap preview"
```

---

### Task 10: Wire the drag picker end to end, add Pause, and the owner's milestone check

**Files:**
- Create: `App/Sources/Drag/MouseMonitor.swift`
- Create: `App/Sources/Drag/DragCoordinator.swift`
- Modify: `App/Sources/ArrangeItAllApp.swift`
- Modify: `App/Sources/MenuBar/StatusItemController.swift`
- Create: `docs/manual-tests/m1-drag-picker.md`
- Modify: `README.md` (usage section)

**Interfaces:**
- Consumes: everything above.
- Produces:
  - **`MouseMonitor`:** `@MainActor final class MouseMonitor { init(onEvent: @escaping @MainActor (MonitoredEvent) -> Void); func start(); func stop() }`, with `enum MonitoredEvent { case down(CGPoint), dragged(CGPoint), up(CGPoint), escape }`.
    - Points use top-left global coordinates, from `NSEvent.mouseLocation` flipped.
    - Escape is key code 53, from a global `keyDown` monitor.
  - **`DragCoordinator`:** `@MainActor final class DragCoordinator { var isEnabled: Bool; init(overlay: OverlayController); func handle(_ event: MonitoredEvent) }`
    - On `.down`: capture `AXWindow.at(point)`.
    - Read its `frame` only while the tracker is `.pressed`.
    - Turn monitored events into `DragEvent`s for `DragTracker`.
    - On `.showOverlay` / `.updatePointer`: find the screen under the pointer; build the strip with `BuiltInLayouts.all` (rebuild it when the screen changes); call `overlay.update(hovered:preview:)` from `resolveTarget` and `targetFrame`.
    - On `.commit(at:)`: resolve the target and frame, then call `WindowMover.move` inside `DispatchQueue.main.async`, unless Task 3's findings said synchronous works better.
      - With no target (the window was dropped outside the strip and edges), do nothing; it was a normal move.
    - When `isEnabled` is false, ignore everything except `.up`, which still hides.
- **Menu:** add "Pause Arrange It All" (a checkmark when paused) that sets `isEnabled`. The status icon dims while paused.
- **Startup:** `AccessibilityPermission.whenTrusted { monitor.start() }`.

- [ ] **Step 1: Implement** `MouseMonitor`, `DragCoordinator`, Pause and the startup wiring.

- [ ] **Step 2: Write `docs/manual-tests/m1-drag-picker.md`.** It is a checklist the owner runs for this and every later release. Each line has a pass/fail box:
  1. Drag a window on the 43", and the strip appears; drop into each six-grid box; drop into a halves box and a main-side box.
  2. The same on the laptop alone.
  3. Drag to the left and right edges, all four corners, and the top edge outside the strip. Edges between the laptop and the 43" never snap.
  4. Select text with a drag, drag a file in Finder, resize a window from its edge, drag a slider: no strip appears.
  5. Esc mid-drag hides the strip and the window moves normally.
  6. ⌘-Tab, and Mission Control (F3), mid-drag: no strip is left behind.
  7. Snap System Settings, Calculator, Chrome and VS Code: each lands correctly, and fixed-size windows are centred.
  8. Pause → dragging does nothing; Resume → it works again.
  9. Performance, idle: run `top -l 2 -s 3 -stats command,cpu,mem | grep "Arrange It All"`. The second sample shows CPU 0.0–0.3% and MEM under 50M.
  10. The strip appears without visible delay, and snaps feel instant.

- [ ] **Step 3: Run the tests and build**

Run: `make test && make build`
Expected: all tests pass and the build succeeds.

- [ ] **Step 4: Owner milestone check.** Run `make run`. The owner works through the checklist with the U4323QE connected; the builder records the results in the PR description. Every failure becomes a fix in this task, or a GitHub issue if the owner agrees it can wait.

- [ ] **Step 5: Update the README** with a short "Using it" section: drag a window to see the strip; edges; Esc; Pause. Say that DDPM's Easy Arrange and macOS's own edge tiling should be turned off to avoid double-snapping. The guided setup for that comes in plan 4.

- [ ] **Step 6: Commit and open the PR**

```bash
git add App/Sources docs/manual-tests README.md
git commit -m "feat: drag picker end to end, pause, milestone 1 checklist"
git push -u origin m1-drag-picker
gh pr create --base main --title "Milestone 1: drag picker" --body-file <(printf '%s\n' "Implements docs/superpowers/plans/2026-12-05-m1-drag-picker.md." "" "Owner checklist results: (paste)")
```
