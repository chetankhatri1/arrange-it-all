# Manual test: saved layouts

**Before you start:** turn off Stage Manager (Control Centre → Stage Manager). With it on, windows
parked at the side look like tiny visible windows to the app, so saving misses them and a restore
can't tell which apps are showing. Build with `make build`, then `make run`.

A restore hides every app that isn't in the layout (it never quits anything). Close or finish any
call first.

Write ✅ or ❌ next to each, with a note for anything odd.

- [ ] **0. Window inventory (two minutes, once).** On the laptop:
  - desktop 1: two Chrome windows, one Finder window, one minimised Finder window, Notes hidden with ⌘H;
  - desktop 2: one TextEdit window.

  Stay on desktop 1 and choose Debug ▸ Dump windows from the menu-bar icon. A Finder window opens on the
  new file; leave it there (the builder reads it). Then choose Debug ▸ Log inventory.
- [ ] **1. Save.** Arrange two Chrome windows, VS Code and Finder on the laptop. Choose Save Layout…,
  type "Work". The checklist groups windows by app; untick one Finder window; Save.
  `~/Library/Application Support/Arrange It All/saved-layouts.json` is readable by eye.
- [ ] **2. Full switch.** Move those windows around and open Notes. Choose "Work" from the menu: the
  windows go back; Notes is hidden, not quit; the unticked Finder window is untouched; no notice appears.
- [ ] **3. Opens missing apps.** Quit VS Code and choose "Work": VS Code opens, and its window goes to
  its place within about 10 s.
- [ ] **4. Minimised and hidden.** Minimise a Chrome window from the layout and restore: it comes back.
  Hide Chrome with ⌘H and restore: Chrome comes back.
- [ ] **5. Changed tabs.** Change the tab in each Chrome window, then restore: each window still goes
  to its own place.
- [ ] **6. App not installed.** Quit Arrange It All, change one window's `bundleID` in the JSON to
  `com.example.missing`, reopen it, restore: the notice says "… isn't installed", and everything else is
  restored.
- [ ] **7. App with no window.** Point a window's `bundleID` at an installed app that opens without a
  window (for example a menu-bar-only app), reopen, restore: within about 10 s the notice says
  "… didn't open a window".
- [ ] **8. Another desktop.** Move one layout window to desktop 2 and restore from desktop 1: nothing
  moves between desktops, and the notice says that window wasn't found.
- [ ] **9. Missing screen.** Save a layout on the 43", unplug it, and restore on the laptop alone: the
  windows land on the laptop in the same relative places, fully on screen.
- [ ] **10. Replace and delete.** Save "work" again: it asks to replace "Work". Then Delete Saved Layout ▸
  Work: it asks, and after Delete it leaves the menu and the file.
- [ ] **11. Damaged file.** Quit, replace the JSON's contents with `oops`, reopen: a notice says the file
  was kept; a `saved-layouts.unreadable-….json` file exists; saving a new layout works.
- [ ] **12. Idle.** Run `top -l 2 -s 3 -stats command,cpu,mem | grep "Arrange It All"`. The second sample
  shows CPU 0.0–0.3% and MEM under 50M.
