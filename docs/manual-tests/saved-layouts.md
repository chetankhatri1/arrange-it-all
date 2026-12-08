# Manual test: saved layouts

Build with `make build`, then `make run`. Items marked **[SM on]** need Stage Manager on (Control
Centre → Stage Manager); **[SM off]** need it off; the rest work either way.

With Stage Manager off, a restore hides every app that isn't in the layout (it never quits anything).
Close or finish any call first. With Stage Manager on, nothing is hidden.

Write ✅ or ❌ next to each, with a note for anything odd.

- [ ] **0. Window inventory (two minutes, once). [SM off]** On the laptop:
  - desktop 1: two Chrome windows, one Finder window, one minimised Finder window, Notes hidden with ⌘H;
  - desktop 2: one TextEdit window and one minimised TextEdit window.

  Stay on desktop 1 and choose Debug ▸ Dump windows, then Debug ▸ Log inventory. Leave the Finder
  window that opens; the builder reads the file.
- [ ] **1. Save.** Arrange two Chrome windows, VS Code and Finder on the laptop. Choose Save Layout…,
  type "Work". The checklist groups windows by app (with Stage Manager on, the stage's windows are
  ticked and the strip's are listed under "In Stage Manager's strip", unticked); untick one Finder
  window; Save.
  `~/Library/Application Support/Arrange It All/saved-layouts.json` is readable by eye.
- [ ] **2. Stage Manager restore. [SM on]** Click another app (say Notes) so the "Work" windows go to
  the strip. Choose "Work": its windows come back onto one stage, each in its place; Notes goes to the
  strip; nothing disappears from the strip; no notice.
- [ ] **3. Stage Manager, split sets. [SM on]** Get Chrome and VS Code into separate sets in the strip
  (click each on its own), then bring up a third app. Restore "Work": Chrome and VS Code end up together
  on one stage. The pointer slides to the strip and back while it does this.
- [ ] **3a. Hands off. [SM on]** Repeat 3, and keep moving the mouse while it restores: it stops clicking
  the strip, and the notice lists what it left there ("Shift-click … to add …"). Nothing outside the
  strip is clicked.
- [ ] **3b. Both displays. [SM on]** With the 43" connected, save a layout with windows on both displays'
  stages. Bring up another app on each display, then restore: each display's stage comes back.
- [ ] **4. Full switch. [SM off]** Move the "Work" windows around and open Notes. Restore: the windows go
  back; Notes is hidden, not quit; the unticked Finder window is untouched; no notice.
- [ ] **5. Opens missing apps.** Quit VS Code and restore: VS Code opens, and its window goes to its
  place within about 10 s.
- [ ] **6. App open, window closed.** Close VS Code's window without quitting it (⌘W), then restore: a
  new VS Code window opens and goes to its place.
- [ ] **7. Minimised and hidden.** Minimise a Chrome window from the layout and restore: it comes back.
  Hide Chrome with ⌘H and restore: Chrome comes back.
- [ ] **8. Same app, changed tabs.** In each "Work" Chrome window switch to a different tab, then click
  the Chrome window that was behind so it comes to the front. Restore: each window goes to its own
  place (they don't swap).
- [ ] **9. App not installed.** Quit Arrange It All, change one window's `bundleID` in the JSON to
  `com.example.missing`, reopen, restore: the notice says "… isn't installed", and everything else is
  restored.
- [ ] **10. App with no window.** Quit a menu-bar-only app if it's running, point a window's `bundleID`
  at it, reopen, restore: within about 10 s the notice says "… didn't open a window".
- [ ] **11. Another desktop.** Move one layout window to desktop 2 and restore from desktop 1: nothing
  moves between desktops, and the notice says that window wasn't found. Restoring from a desktop with
  none of the layout's windows hides nothing.
- [ ] **12. Missing screen.** Save a layout on the 43", unplug it, and restore on the laptop alone: the
  windows land on the laptop in the same relative places, fully on screen.
- [ ] **13. Replace and delete.** Save "work" again: it asks to replace "Work". Then Delete Saved
  Layout ▸ Work: it asks, and after Delete it leaves the menu and the file.
- [ ] **14. Damaged file.** Quit, replace the JSON's contents with `oops`, reopen: a notice says the file
  was kept; a `saved-layouts.unreadable-….json` file exists; saving a new layout works.
- [ ] **15. Idle.** Run `top -l 2 -s 3 -stats command,cpu,mem | grep "Arrange It All"`. The second sample
  shows CPU 0.0–0.3% and MEM under 50M.
