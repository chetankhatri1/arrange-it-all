# Spike: what macOS tells us about windows (saved layouts, Task 1)

Run on the owner's MacBook Pro (macOS 27.2), laptop screen only, 4 desktops, "Displays have separate
Spaces" on. Tool: Debug ▸ Dump windows (or `open --env ARRANGE_IT_ALL_DUMP=1 …`), which writes
`~/Library/Application Support/Arrange It All/debug/windows-*.txt`.

## Dump 1 — 5 Dec 2026 13:37, owner's everyday setup, Stage Manager ON

21 regular apps. 7 standard AX windows on the current desktop; 14 layer-0 on-screen windows.

1. **Windows on other desktops: not reported by AX.** Terminal, VS Code, Notes and Xcode all have
   windows (Terminal hosts the builder's session) but report zero AX windows and have no on-screen
   windows. → Matches the plan's assumption (1): AX lists only the current desktop's windows.
2. Minimised windows: *pending dump 2.*
3. Hidden app: *pending dump 2.*
4. **AX ↔ window-server link by pid + bounds:** both windows outside Stage Manager's strip (Claude,
   Muse) matched exactly one layer-0 on-screen window, bounds identical. *Confirm with Stage Manager off
   in dump 2.*
5. **Titles:** present via AX for every standard window, without Screen Recording permission. The
   window server's `kCGWindowName` is absent, as expected.

**Stage Manager:** windows parked in the side strip are still reported by AX at their full frame
(e.g. Chrome 1579×1130), while the window server lists them only as ~120–165 pt thumbnails (layer 0,
owned by the real app). So with Stage Manager on, capture misses them and the "visible apps" filter
counts the thumbnails as visible windows. Confirms the plan's precondition: Stage Manager off.

## Stage Manager's strip (5 Dec 2026, 14:0x) — owner wants to keep Stage Manager

Read-only dump of the `com.apple.WindowManager` process's Accessibility tree, Stage Manager on:

- `AXApplication "WindowManager"` (actions `AXShowDesktop`, `AXHideDesktop`)
  - `AXGroup id=sm.space` (the whole screen)
    - `AXList id=sm.strip` — the side strip
      - one `AXButton` per set in the strip, titled with the set's front window title, actions
        **`AXPress`** (bring that set to the stage) and **`AXAddToStage`** (add it to the current stage,
        like shift-clicking a thumbnail).

So the app can see the strip's sets and act on them through public Accessibility calls (no private
API), though these actions are undocumented and could change in a macOS update. Parked sets appear in
the window server as thumbnails owned by both WindowManager and the real app; Accessibility still
reports parked windows at their full frame (dump 1).

## Stage Manager, second round (6 Dec 2026, 22:0x–22:2x)

- **Strip entries name their windows.** Each strip `AXButton` has `AXWindowsIDs`, an array of window-server
  numbers. They are the real app windows (checked: each ID's owner in `CGWindowListCopyWindowInfo` is the
  app the entry shows, drawn as a thumbnail). So an entry can be tied to an app and to specific windows
  without matching titles. Titles are unreliable: Chrome's window title can carry "– Memory usage – 1.1 GB –
  Google Chrome" while the strip shows only the page title, shortened in the middle.
- **The strip shows only a few recent sets** (5 at the time). Other parked windows on the desktop (a second
  Obsidian window, two Grok Build windows) had no entry.
- **A set can hold many windows**: 7 parked Chrome windows sat behind one entry.
- **AXPress on an entry while the strip was tucked off-screen (x = −239) did nothing** for 3 s and returned
  no error. Whether it works with the strip visible, and whether `activate()` or `AXRaise` bring a parked
  app onto the stage, is still to be tested with the owner holding still on one desktop.
- Accessibility does list only the current desktop's windows: the owner confirmed the 8 Chrome windows
  were all on that desktop.

## Stage Manager, third round: which levers work (8 Dec 2026, owner away, laptop + Dell U4323QE)

Probe: `ARRANGE_IT_ALL_STAGE_PROBE` (debug build), state logged every 200 ms for 2.5 s after each step.

| Lever | Result |
|---|---|
| `AXPress` on a strip entry (strip tucked away or showing) | Nothing, even after 8 s. Returns success. |
| `AXAddToStage` on a strip entry (strip showing) | Nothing. Returns success. |
| `NSRunningApplication.activate()` | Works in ~0.8 s: the app's set **replaces** the stage on its display. |
| `AXMain` on a parked window + `AXFrontmost` on its app | Same as activate: replaces the stage. |
| `AXRaise` on a parked window | App with no strip entry: gets one, stays parked. App already on stage: that window replaces the stage. |
| Setting `AXPosition` of a parked window | Nothing. |
| Synthetic Shift-click (CGEvent) on the entry's thumbnail, strip showing | Works in ~0.6 s: that entry's front app **joins** the current stage. |
| Same, strip tucked away (x = −239) | Works after sliding the pointer to the display's left edge in 8 pt steps and holding it there until the entry's AX frame is on screen (~0.3 s). A single jump to the edge did not reveal it. |

Other facts:
- Entries map to apps exactly through `AXWindowsIDs` → window-server owner pid; no title matching needed.
- A set built by Shift-clicking goes back to the strip as **one** entry listing all its windows, and comes back whole.
- Shift-clicking a multi-app entry added only its front app's windows; the rest stayed as their own entry.
- Each display has its own stage; the strip with entries was on the laptop only (nothing parked on the Dell).
- Activation took the laptop's stage only; the Dell's stage was untouched.

## Stage Manager, fourth round: building the restore on clicks (8 Dec 2026)

- **Plain click on a set's entry brings the whole set back** (6 windows, 4 apps, one click). Synthetic
  events must carry no modifier flags (`event.flags = []`): an event built from the HID state source
  once carried Shift over and added instead of replacing.
- **One Shift-click adds one window**: the entry's front window, `AXWindowsIDs[0]`. The entry then
  lists the next windows.
- **`AXWindowsIDs` lists at most three windows** (the thumbnail's stack). A big set can hide the
  layout's windows from it; `AXRaise` on such a parked window brought its whole set back.
- **The strip can claim to be showing while covered**: after a window is moved by code over the strip's
  area, the entries' AX frames stay on screen (x = 16) but the topmost thing at those points is the
  window, and hovering the edge doesn't raise the strip. Only `AXUIElementCopyElementAtPosition` tells
  the truth, so every click is preceded by a hit test. (The unguarded debug probe clicked into a Chrome
  page three times before this was found.) After a normal stage change the strip tucks away properly.
- Opening an app (System Settings, Calculator) replaced that display's stage; the previous set went to
  that display's strip as one entry.
- Other apps' overlays: ChatGPT keeps a transparent full-screen window at layer 3 over the laptop, and
  OpenBot a 614×50 bar at layer 25 at the top centre of each display. Accessibility hit-testing does
  not see them; the window list does.

## Desktops (8 Dec 2026, laptop + Dell U4323QE, Stage Manager on)

For saving and restoring across all desktops (`2026-12-08-all-desktops-design.md`).

- **Switching.** ⌃← / ⌃→ posted by the app (key codes 123/124, flags control + fn + numeric pad, to the
  HID tap) switch the desktop of the screen under the pointer. The new desktop's windows show 0.25–0.55 s
  after the key (once 0.9 s); `NSWorkspace.activeSpaceDidChangeNotification` follows at 0.6–0.9 s. At the
  first or last desktop nothing changes and no notification comes. Once, right after the app relaunched,
  the first switch bounced straight back.
- **The app's own keys look like the user's to `CGEventSource.secondsSinceLastEventType`.** The window
  server records the app's posted keyDown 0.37–0.46 s *before* it was sent, and only 100–400 ms later;
  the HID-system and session counters agree, so neither leaves the app's keys out. Event timestamps at
  creation are current (in mach ticks), so the drift is the server's. The sweep instead marks its events
  (`eventSourceUserData`) and watches with NSEvent monitors: they see marked and unmarked pointer moves
  and clicks and tell them apart, but never see the app's ⌃← / ⌃→ (macOS takes them as a shortcut first).
- **A strip click inside a sweep** brought a parked set back on the laptop without any Space-change
  notification, so Stage Manager work during a visit doesn't look like a desktop jump.
- **Timings.** Visiting every desktop (43": 4, laptop: 1) and returning took 12.9 s; Save All Desktops
  about the same; restoring 22 windows over the five desktops, with one strip click, about 14 s. A
  one-desktop screen costs about 3 s (two 1.5 s waits for a change that doesn't come).
- **Desktops change.** Between the morning and the afternoon the 43"'s desktop 1 went from empty to four
  Chrome windows and desktop 4 from Hermes and Telegram to Teams (rearranging by recent use is on), which
  is why restore recognises desktops by their windows rather than their position.
