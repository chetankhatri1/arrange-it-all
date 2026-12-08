# Arrange It All: design

*Name chosen by the owner: "Arrange It All". Repo: `arrange-it-all` on GitHub.*
*Status: draft for owner approval, 5 Dec 2026.*

## 1. What this is, and why

Arrange It All is a small, open-source macOS menu-bar app for arranging windows with the mouse, the keyboard and saved layouts, across several screens and desktops (Spaces).

The owner uses Dell Display and Peripheral Manager (DDPM) mostly for its window arranging ("Easy Arrange"), and finds it flaky:

- Switching between the laptop alone (MacBook Pro, built-in 3024×1964 display) and the laptop extended onto a Dell U4323QE (43", 4K) scrambles windows. Some get moved, some get minimised, and nothing stays where it was.
- DDPM's in-app updater is unreliable. Its December 2026 installer also deleted the owner's custom layouts.
- Rectangle (already installed) is "not that great". The owner likes drag-to-edge, but Rectangle lacks DDPM's best feature, the drag-time layout picker (below).

**The feature the owner loves in DDPM:** as you start dragging a window, an overlay shows several layout arrangements. You drag the window onto a box in any of them, and it moves and resizes there. The owner usually uses an equal 6-box grid (3 columns × 2 rows) on the 43" screen.

**Who it's for:** mostly the owner, then friends and family, some of them non-technical. It is open source so others can use it, suggest improvements and report bugs.

**Success looks like:**

- The owner stops using DDPM for windows.
- Docking and undocking the 43" no longer scrambles anything.
- The app is quietly reliable and nobody thinks about it.

## 2. Goals, non-goals, anti-goals

**Goals**

1. Drag-time layout picker (DDPM-style), plus drag-to-edge snapping.
2. Keyboard control: the same picker driven by keys, plus direct shortcuts.
3. Named saved layouts that capture apps and windows, with easy save and one-action restore ("full switch").
4. Automatic per-monitor-setup memory, which fixes the dock/undock scramble.
5. Works across multiple screens. Each desktop (Space) keeps its own arrangement.
6. Lightweight: native, near-zero idle CPU, instant start.
7. Friendly for friends and family:
   - a one-line Homebrew install and a normal download;
   - a settings window;
   - guided setup;
   - built-in updates.

**Non-goals**

- Monitor controls (brightness, inputs, webcam, KVM). These stay with DDPM.
- Auto-tiling, Amethyst/yabai style. Windows stay where the user puts them.
- Moving windows *between* desktops (Spaces). There is no public API for it; see §4.
- ~~Supporting Stage Manager.~~ Changed 5–6 Dec 2026: the owner keeps Stage Manager on, so saved layouts work with it (see §5.5, "With Stage Manager on").
- A Mac App Store release. The sandbox forbids the Accessibility control this app needs.

**Anti-goals: failures even if it "works"**

- Flaky behaviour: half-applied layouts, windows landing on the wrong screen, overlays that stick.
- Heavyweight: noticeable CPU or memory, slow start, a web-view UI.
- Surprising behaviour: moving, hiding or opening anything the user didn't ask for.
  - Only two things happen automatically:
    - the per-monitor-setup restore (§5.6), which only moves windows;
    - a full switch, but only if the user has explicitly linked a saved layout to that monitor setup. Linking is opt-in, so it counts as asked for.
- Closing or quitting apps, ever. Hiding is the strongest action allowed.
- Any network traffic besides the update check. No analytics, no telemetry.
- Requiring SIP to be disabled, code injection into other apps, or a kernel/system extension.

## 3. Approaches considered

| Approach | Trade-off | Verdict |
|---|---|---|
| **1. Native Swift app written from scratch** (AppKit and SwiftUI) | Built around the owner's features (picker, saved layouts, monitor memory); small and fast. Slower start, because basics like shortcuts must be built first. Rectangle's MIT-licensed code can be read, and borrowed with credit, for known Accessibility quirks. | **Chosen by the owner** |
| 2. Fork Rectangle and add features | Day one includes shortcuts, edge snap, multi-display, updates and Homebrew packaging. But it inherits ~80 actions and a settings design the owner doesn't need, the new features cut across its architecture, and upstream fixes get harder as the fork diverges. | Rejected |
| Reverse-engineer DDPM | Proprietary; the result can't legally be open-sourced. All of DDPM's window behaviour uses public macOS APIs anyway. | Ruled out |
| Hammerspoon scripts | Friends would have to install Hammerspoon plus a config. There's no real app or settings window, and the drag overlays are clunky. | Ruled out |
| Electron or Tauri wrapper | Heavy, and it still needs native code for window control. | Ruled out |

**Where it's built (owner's choice):** in a Claude Code session on the owner's Mac, which has Xcode.
- The builder compiles, runs and tests the app directly. There is no cloud project.
- The owner does the checks that need a person:
  - granting Accessibility permission;
  - trying the drag strip on the 43";
  - plugging and unplugging the monitor;
  - working across desktops.
- Each milestone should end with a short, written hands-on checklist for the owner.

## 4. Platform constraints the builder must design around

- **Window control:** uses the Accessibility API (`AXUIElement`: position, size, minimised, raise). It needs the user to grant Accessibility permission, and the app cannot be sandboxed.
- **Spaces (desktops):**
  - There is no public API to move a window to another Space, or to address Spaces.
  - Moving windows between Spaces on current macOS needs SIP partly disabled (yabai) or fake desktops (AeroSpace). Both are excluded.
  - The Accessibility API is expected to return only windows on the *currently visible* Space of each display. **Verify this early.** The per-desktop behaviour in §5.6 is designed around it: other desktops are restored when the user next visits them.
  - **The owner's setup** (checked 5 Dec 2026): "Displays have separate Spaces" is on (the macOS default), with 4 desktops on the built-in display and no full-screen apps. The U4323QE was not connected when checked; it gets its own desktops when docked.
    - Test this mode first.
    - Still support "Displays have separate Spaces" turned off for other users. There, one desktop spans every screen, so a desktop snapshot covers several screens.
  - Identifying which Space is current may need a read-only private CoreGraphics/SkyLight call (for example `CGSGetActiveSpace` / `CGSCopyManagedDisplaySpaces`). This is acceptable if it needs no SIP changes. Wrap it behind one small interface, with a fallback if it breaks: infer the Space from the set of on-screen window IDs.
- **Competing window movers on the owner's Mac today:**
  - Stage Manager is **on**.
  - macOS's own tiling is on: `com.apple.WindowManager` `EnableTilingByEdgeDrag=1` and `EnableTilingOptionAccelerator=1`.
  - Rectangle is installed.
  - DDPM's Easy Arrange is active.
  - All of these react to drags or shortcuts. Setup handles them (§5.8).
- **Signing:** deferred by the owner. The app is built and run on the owner's Mac under a free Apple account (Personal Team) for now. Consequences once it is shared without a paid Developer ID:
  - Homebrew's main cask repo rejects it. Since Homebrew 5.0 (Nov 2025), casks that fail Gatekeeper are disabled, and `--no-quarantine` is deprecated.
  - Users see "Apple could not verify…" on first launch.
  - Ad-hoc-signed updates look like a new app to macOS, so Accessibility permission must be re-granted after each update.
  - Nothing in the design should depend on which way this goes. Keep signing and notarization as a pipeline step that can be switched on later.
- **Minimum macOS:** 14 (Sonoma) and later, so friends and family on older Macs are covered. The owner is on macOS 27. Ship a universal binary, because Intel Macs still run 14 through 26.
- **Coordinates:**
  - AX/CG use top-left-origin global coordinates; AppKit uses bottom-left.
  - Screens differ in scale and arrangement.
  - Use each screen's `visibleFrame` (excluding the menu bar and Dock) as the area that zones divide.

## 5. Design

### 5.1 Layouts and zones

- A **layout** is a named grid of **boxes (zones)**: rows × columns, where adjacent cells can be merged into one box.
- Boxes are stored as fractions of the screen's visible area, so one layout fits any screen.
- **Built-in layouts:** halves, thirds, 6-grid (3×2, equal), quarters, main + side (2:1), full screen.
- **Custom layouts:** a simple editor in Settings. Pick rows × columns, merge cells by dragging across them, and name the layout. This replaces the DDPM custom layouts the owner lost.
- The user chooses which layouts appear in the picker, and their order.
- Gaps between windows: optional setting, default 0. *(Builder's call on the range.)*

### 5.2 Drag picker (the core feature; mockup "A", picked by the owner)

1. The user drags a window by its title bar. Once it has moved a short distance (roughly 10–15 pt, tunable), a **strip of layout thumbnails** drops down at the top-centre of the screen under the cursor.
2. The thumbnails are drawn to that screen's proportions. Each thumbnail shows its boxes.
3. Hovering a box in any thumbnail shows a **translucent blue preview** of where the window will land on the real screen.
4. Releasing over a box moves and resizes the window there. Releasing anywhere else is a normal macOS move, with no snapping.
5. Esc during the drag hides the strip, and the drag continues as a normal move. *(Claude's call.)*
6. The overlay never takes focus, never intercepts clicks meant for apps, and always disappears on mouse-up, even if something fails. A stuck overlay is an anti-goal.

Implementation notes (builder's call on specifics):
- Detect drags with a global event monitor or event tap for left-mouse down, drag and up. Resolve the window under the cursor via AX at mouse-down. Confirm that a *window move* is happening by seeing the window's position change, not just the mouse moving.
- Draw the overlay as borderless, non-activating panels at a high window level, one per screen.

Mockup reference (the owner saw it in a browser): the strip shows about 5 thumbnails (halves, thirds, 6-grid, main+side, quarters), with the hovered cell in blue and a blue preview box on the screen.

### 5.3 Drag-to-edge snapping

- Drag to the left or right edge gives a half; drag to a corner gives a quarter; drag to the top edge gives full screen. A blue preview is shown before release.
- It works alongside the picker. The strip is at top-centre, so the top-edge maximise zone must not collide with it. *(Builder's call; for example, the maximise zone covers only the top edge outside the strip's span.)*
- It replaces macOS's own edge tiling. Setup asks the user to turn that off (§5.8).
- It can be switched off in Settings.

### 5.4 Keyboard

- **Keyboard picker:**
  - A shortcut (default ⌃⌥Space) shows the same strip, with each layout numbered.
  - Pressing a number shows that layout's boxes on screen, numbered. Pressing a second number sends the focused window there.
  - Esc cancels at any point.
  - Example: the 6-grid's bottom-right box is ⌃⌥Space, 3, 6.
- **Direct shortcuts:** left half, right half, maximise, centre, and move to next screen (keeping the relative position), plus one optional shortcut per saved layout.
- All shortcuts can be changed in Settings. Defaults must not clash with common system shortcuts. *(Builder picks defaults.)*
- Rectangle's shortcuts would clash, so setup offers to deal with Rectangle (§5.8).

### 5.5 Saved layouts (named) and "full switch" restore

**Save**
1. Choose "Save layout…" from the menu bar, or press a shortcut.
2. Type a name.
3. A checklist shows every window on every screen of the currently visible desktop, grouped by app. All are ticked; the user can untick some.
4. Save.

Per window, the app stores:
- the app (bundle ID), plus its name for display;
- the window title, and its index among that app's windows;
- which screen it was on;
- its frame as fractions of that screen's visible area, plus the absolute frame;
- whether it was minimised.

It also stores which screens the layout was made for.

**Restore: full switch** (the owner chose this over "arrange only" and "open and arrange")
1. **Open missing apps** in the layout. Wait for their windows to appear, with a timeout of ~10 s per app. *(Builder's call on the exact timeout.)*
2. **Place every window** in its saved spot, and un-minimise any that the layout has as not minimised.
3. **Hide every other regular app that has a window on the currently visible desktop(s)** and isn't in the layout. Never close or quit anything. *(Claude's call, after builder review.)*
   - Apps whose windows are only on other desktops are left alone. Hiding them would break "each desktop keeps its own arrangement".
   - Use the public `CGWindowListCopyWindowInfo` on-screen list to see which apps have visible windows. No private call is needed here.
   - Known macOS limitation: hiding an app hides its windows on *every* desktop. This affects apps that have windows on both the current desktop and another one. Mention it in the README FAQ.
4. **Matching saved windows to live ones** (best effort):
   - exact title, then a close title (titles change, for example a browser's tab title), then index order within the app;
   - extra live windows of an app in the layout are left where they are;
   - missing windows are reported.
5. **Windows on another desktop** can't be pulled over (§4). Leave them, and list them as skipped.
6. **A screen is missing** (for example, a docked layout restored on the laptop alone): windows meant for the missing screen go to the main screen at the same relative position.
7. **Feedback:**
   - one small, unobtrusive notice after restore, such as "Restored Work: 9 windows, 1 skipped (Slack is on another desktop)";
   - no notice when everything worked. *(Builder's call; it might stay silent on full success.)*

Apps can be reopened, but Arrange It All cannot choose which document, project or tabs they open with; the app decides. Say this plainly in the README.

**Triggers:** the menu-bar list, a per-layout shortcut, or a link to a monitor setup (§5.6).


**With Stage Manager on** (owner decision, 6 Dec 2026):
- Save lists the windows on the stage (ticked) and, under their own heading, the windows parked in the strip (unticked).
- Restore makes the layout the stage on each display: it opens missing apps, brings back the strip set holding the layout's windows on each display (each display has its own stage and strip), adds any stragglers to the stage, and puts each window in place. Everything else stays in the strip. **Nothing is hidden.**
- How (measured 8 Dec 2026, see the spike notes): the strip's Accessibility actions do nothing, so the restore clicks the strip with synthetic mouse events — a click brings a set back whole, a Shift-click adds an entry's front window — after sliding the pointer to the display's left edge if the strip is tucked away. Strip entries are tied to apps by the window IDs they list (`AXWindowsIDs`, top three windows only); when a set doesn't list the layout's windows, raising one of them brings its set back. Every click is guarded: the strip entry must be under the point, no mouse button may be down, and the pointer must be where the restore found it before its first click (someone moving the mouse at any point stops all clicking). Shift is not left held after a Shift-click (measured: it is released within 0.3 s). Raising a parked window is used at most once per app and stops the restore if it replaced a stage holding layout windows. Every step is checked by looking again. Known limit: the hit test sees only what Accessibility sees; another app's window that Accessibility can't see but that takes clicks, lying over the strip, would get the click (the overlays measured on the owner's Mac, ChatGPT's and OpenBot's, let clicks through or sit elsewhere).
- All of this is undocumented. If it stops working, restore still places the windows it can reach and reports the rest, with what to do (Shift-click them in the strip).

**Across all desktops** (owner request, 5 and 8 Dec 2026): "Save All Desktops…" and restoring a layout saved with it step through every desktop of every screen with ⌃← / ⌃→ and return; see `2026-12-08-all-desktops-design.md`.
### 5.6 Automatic per-monitor-setup memory

This feature fixes the owner's main pain. It is separate from named layouts.

- A **monitor setup** is the set of connected displays (identified by a stable display UUID or vendor/model/serial, *not* the display ID, which changes across reconnects) plus their arrangement.
- **Keep the memory continuously.** Arrange It All keeps an up-to-date snapshot of window positions for the current monitor setup, per desktop. It must be taken *before* a change, because by the time macOS reports a display change it has already moved the windows.
  - Keep it current cheaply. Builder's call: AX observers for window moved/resized/created/destroyed, and/or a low-frequency refresh. Either way it must meet the idle-CPU target in §6.
- **When the monitor setup changes:**
  1. Wait until macOS has finished its own reshuffling: screen-change events have stopped and window positions have been stable for ~1–2 s. *(Builder's call on detection.)*
  2. **Act only on a real, lasting change.** The new setup must stay connected for a few seconds *and* differ from the setup in use before the change. *(Claude's call, after builder review.)*
     - A monitor dropping off briefly during standby or wake and coming back as the same setup must trigger nothing. This matters most for linked layouts, which open and hide apps.
  3. If a named layout is **linked** to the new setup, apply it to the visible desktop(s) (full switch, §5.5).
  4. If no layout is linked, **put windows back** on the visible desktop(s) from the snapshot last saved for this setup. Only move and un-minimise; never open or hide.
  5. **Other desktops** get their snapshot restore the first time the user visits each one after the change. This applies in both cases, including when a linked layout ran. Detect Space changes with `NSWorkspace.activeSpaceDidChangeNotification`.
- If a setup has never been seen before, do nothing beyond what macOS does, and start remembering.
- Can be switched off in Settings. A notice is shown only if something couldn't be restored.

### 5.7 Menu bar and Settings

**Menu bar menu**
- the saved layouts (click to restore);
- "Save layout…";
- "Pause Arrange It All" (disables drag, shortcuts and auto-restore until resumed);
- "Settings…";
- "Check for updates…";
- "Quit".

**Settings window** (SwiftUI is fine; it must still feel native)
- **Layouts:** built-in and custom layouts, the grid editor, and which layouts the picker shows and in what order.
- **Saved layouts:** rename, delete, re-capture, assign a shortcut, link to a monitor setup.
- **Monitor setups:** the setups seen so far (shown with friendly names, such as "Built-in + DELL U4323QE"); auto-restore on or off; the linked layout.
- **Shortcuts:** all keyboard shortcuts.
- **General:** start at login, drag picker on or off, edge snapping on or off, gaps, updates.

### 5.8 First-run setup (and a re-runnable "Check setup" in Settings)

A short guided window:

1. **Accessibility permission.**
   - Explain in plain words why it's needed ("so Arrange It All can move and resize your windows").
   - A button opens the right System Settings pane.
   - The step ticks itself as soon as permission is granted (poll `AXIsProcessTrusted`).
2. **Stage Manager.** Supported (owner decision, 6 Dec 2026). If it's on, explain in one line how saved layouts behave with it; don't offer to turn it off.
3. **macOS's own edge tiling** (drag to edge, Option-drag). Same treatment as Stage Manager.
4. **Other window tools.** If Rectangle is running, offer to quit it, and explain how to stop it starting at login. If DDPM is running, explain how to turn off its Easy Arrange, so DDPM can stay for monitor controls.
5. **Start at login** (`SMAppService`).

### 5.9 Updates, packaging, distribution

- **Updates:** in-app update checks using Sparkle (open-source, the standard Mac update framework) with EdDSA-signed updates. This is the only network traffic.
- **GitHub Releases:** a DMG (or zip) download for non-technical users.
- **Homebrew:** a one-line install.
  - Until a paid Developer ID exists, use the owner's own tap (`brew install <owner>/tap/arrange-it-all`).
  - Move to the main `homebrew/cask` repo once the app is signed and notarized.
- **README "Install" section:** be honest about the unsigned-build steps until signing is decided.

### 5.10 Storage

- Layouts, saved layouts and monitor-setup memory are stored as human-readable JSON in `~/Library/Application Support/Arrange It All/`. That makes them easy to attach to bug reports. *(Builder's call on schema and versioning; include a schema version.)*
- Preferences go in `UserDefaults`.
- Export and import of layouts is nice-to-have, not required for v1.

### 5.11 Window edge cases

Handle these explicitly:
- **Fixed-size or minimum-size windows:** place as close as possible, centred in the box.
- **Apps that animate or fight resizing:** Chromium/Electron apps with `AXEnhancedUserInterface`. Rectangle temporarily disables it; see its source.
- **Full-screen windows** (their own Space): skip.
- **Sheets, panels, popovers and other non-standard windows:** ignore.
- **Apps that don't expose AX windows:** skip, and report in the save checklist and restore notice.
- **Hidden apps in a saved layout:** unhide during full switch.

## 6. Quality bars

- **Lightweight:**
  - idle CPU ≈ 0%;
  - memory well under 50 MB in normal use (DDPM uses ~77 MB);
  - app bundle a few MB;
  - launch under 1 s.
- **Responsive:**
  - the picker strip appears within ~100 ms of the drag threshold;
  - a snap completes within ~200 ms;
  - restoring a 10-window layout of already-running apps takes ~1 s.
- **Reliable:** no stuck overlays; a failure to move one window never stops the rest; every partial result is reported.
- **Privacy:** no network except Sparkle's update check.
- **Accessible:** settings and onboarding work with VoiceOver and keyboard only.

## 7. Open source and project hygiene

- **Licence:** MIT. Keep Rectangle's MIT notice for any borrowed code, and credit it in the README.
- **GitHub:** the owner's repo `arrange-it-all`. The owner is making it public from the start. It contains:
  - a README covering what it does, install (both ways), permissions, FAQ ("Why can't it move windows between desktops?", "How do saved layouts work with Stage Manager?") and screenshots;
  - CONTRIBUTING;
  - issue forms for bugs (macOS version, Arrange It All version, screens connected, steps) and ideas;
  - a code of conduct.
- **CI:** GitHub Actions builds the app and runs the unit tests on a macOS runner for every PR.
- **Credit:** Rectangle and Sparkle; plus Microsoft PowerToys FancyZones as prior art for zone snapping.

## 8. Testing approach

- **Unit tests (pure logic, no AX):**
  - zone-to-frame maths across screen sizes, scales, arrangements and visible-frame insets;
  - coordinate conversions;
  - layout storage round-trips;
  - saved-window-to-live-window matching;
  - monitor-setup identity;
  - restore planning (which windows move where, which apps open or hide).
  - Keep AX and window-system access behind a small protocol so this logic can be tested with fakes.
- **Manual test checklist** in the repo, for the owner's real setup:
  - MacBook Pro built-in display alone, and with the U4323QE;
  - plug and unplug;
  - two or more desktops;
  - Chrome and Electron apps;
  - a fixed-size app;
  - an app on another desktop during full switch.

## 9. Risks to prove first

1. **Drag detection and the overlay feel.** Reliably telling a window drag apart from other drags, and showing the strip smoothly without stealing focus.
2. **Monitor-change restore timing.** Snapshot before the change, and wait for macOS to settle after it.
3. **Per-desktop visibility of windows via AX** (see §4). It decides how "other desktops are restored when you visit them" is built.

A throwaway spike of (1) on the owner's 43" screen is worth doing before committing to the overlay architecture.

## 10. Decided by the owner vs left to the builder

**Decided by the owner (5 Dec 2026):**
- build from scratch as a native app (approach 1);
- the drag picker in style A;
- per-desktop layouts with no moving between desktops;
- full-switch restore;
- automatic per-monitor-setup memory, with optional linked layouts;
- audience: owner, then friends and family, open source;
- one-line install, settings window, guided setup;
- MIT licence;
- no tracking;
- macOS 14+;
- not doing monitor controls or auto-tiling; Stage Manager is supported for saved layouts;
- the keyboard scheme in §5.4;
- the Apple Developer ID decision is **deferred**;
- the name "Arrange It All", with the repo public from the start;
- built entirely on the owner's Mac in a local Claude Code session.

**Claude's calls, made after a builder review (the owner should check these):**
1. **A linked layout runs a full switch unattended** when its monitor setup appears (§5.6).
   - This follows the owner's "when the 43" is connected, apply Work".
   - It is the only automatic action that opens or hides apps.
2. **Full switch hides only apps with windows on the visible desktop(s)**, not every app outside the layout (§5.5). This protects the other desktops' arrangements.
3. **Monitor changes must be real and lasting** before anything happens (§5.6), so a monitor blinking off during standby or wake triggers nothing.
4. **Other desktops still get their remembered arrangement** when visited, even after a linked layout ran (§5.6).

**Left to the builder:** everything marked *Builder's call*, project structure, the exact frameworks beyond those named, default shortcuts, the storage schema, and the order of work (guided by §9).
