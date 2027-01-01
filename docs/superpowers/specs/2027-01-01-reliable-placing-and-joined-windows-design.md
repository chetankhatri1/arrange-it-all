# Reliable placing, then joined windows: design

*Approved by the owner in conversation, 1 Jan 2027. Extends
`2026-12-05-arrange-it-all-design.md` and `2026-12-08-all-desktops-design.md`.*

## Intent

The owner likes how [Morphglass](https://morphglass.app/docs/guides/join-windows) joins windows, and finds
Arrange It All's arranging and saving "still far from perfect". Joining moves several windows at once with
the same code that places one, so placing has to be dependable first.

**Order (owner's choice):** 1. placing and restoring; 2. joined windows; 3. docking memory (design of
5 Dec, §5.6, unchanged and never built). Each phase gets its own plan.

**Anti-goals:** a window left off its box without a word; joined windows that lag so much they feel broken;
windows joining when the user only passed by. Nothing is ever closed or quit.

## Approaches

| Approach | Trade-off | Verdict |
|---|---|---|
| **Fix placing and restoring, then join** | Joining arrives later, on code that works | **Chosen by the owner** |
| Join first | The liked feature sooner, but it inherits every placing fault, several windows at a time | Rejected |
| Docking memory first | Cures the original complaint sooner; offered if docking is what the owner sees most | Not chosen |

## Phase 1: placing and restoring

Found by reading the code on `all-desktops` (49af840). **Not yet reproduced on a Mac.**

| What goes wrong | Cause | What it should do |
|---|---|---|
| Windows land off their box | The size is read back at once; an app that resizes late is "corrected" from its old size (`WindowMover.move`) | Watch until the window settles, send the frame again if it didn't take, and only then fit a window that can't take the size |
| Failures look like successes | The result of a move is only logged (`LayoutRestorer.perform`) | Count what really landed; name the rest in the notice |
| Same-app windows swap | Minimised, parked and exactly overlapping windows have no number (`linkWindows`) | Every window has its number, asked of the window itself |
| Reopened apps partly arranged | One second's wait after the first window (`LayoutRestorer.open`) | Wait for as many windows as the layout has, or until no more come |
| Wrong window in front | Front-to-back order isn't saved | Save it, and restore it where windows overlap |
| The strip doesn't appear for a window macOS tiled | Its size changes as the drag starts, taken for a resize (`DragTracker`) | Only a drag that starts at a window's edge can be a resize |
| Four open review findings on #2 and #3 | See the plan, Task 8 | Fixed |

**A private call, read-only.** Asking a window for its number needs `_AXUIElementGetWindow`, which Apple
doesn't document. The 5 Dec design (§4) accepts read-only private calls that need no SIP change, behind one
small interface with a fallback. Rectangle uses this one too. If it's missing, today's matching by
position is used.

**Left as it is:** a window saved minimised isn't minimised by a restore.

## Phase 2: joined windows

- **Join.** Drag a window beside, above or below another. Within reach and slowed down, a glass bridge
  appears between them; letting go joins them. Passing by quickly does nothing. Over a layout box or a
  screen edge, that snap wins.
- **Use.** Moving one moves all. Clicking one brings all forward. Minimising or bringing back one does it
  to all. Dragging the glass between two makes one bigger and the other smaller, down to what each allows.
- **Separate.** ⌘-drag takes one out, at its old size. Double-clicking the glass parts them all.
- **Save.** Saved layouts remember which windows were joined; a restore joins those it placed.
- **Limits.** One screen, one desktop. No room for one more: the window goes back where it was picked up.
- **Later, not in this phase:** Morphglass's layout menu, resizing a whole group from its outer glass,
  the melt into the Dock, named frames (saved layouts already do this).

**Prove first: do the others keep up?** macOS has no public way to move several apps' windows in one step;
each app answers in its own time. On the owner's Mac, a throwaway build moves 2 and 4 joined windows
(Chrome, VS Code, Finder, Terminal) during a fast drag and logs how far each trails. The owner judges the
feel. If trailing looks bad, the fallback to try is moving an outline during the drag and the other windows
on release. The joined-windows plan is written after this test. The test also covers Stage Manager, which
the owner keeps on: joined windows should stay on one stage.

## Building and testing

The app needs a Mac with Xcode to build, and real windows to judge. GitHub's checks have never run on this
repository, so a green pull request can't be assumed. Pure logic goes in `ArrangeCore`, test first; each
phase ends with hands-on checks.
