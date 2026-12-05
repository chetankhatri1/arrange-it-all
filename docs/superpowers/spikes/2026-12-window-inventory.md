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
