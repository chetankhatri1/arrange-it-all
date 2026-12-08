# Arrange It All

A small, open-source macOS menu-bar app for arranging windows: drag a window and drop it into a layout, use the keyboard, or save and restore whole layouts across screens.

**Status: early development.** Nothing is released yet. The design lives in [`docs/superpowers/specs/`](docs/superpowers/specs/) and the build plans in [`docs/superpowers/plans/`](docs/superpowers/plans/).

## Using it

- **Drag a window** by its title bar. After a short distance a strip of layouts appears at the top of that screen. Move over a box in any layout and a blue preview shows where the window will go; let go to snap it there.
- **Drag to an edge** instead: left or right edge for a half, a corner for a quarter, the top edge (away from the strip) for full screen. Edges shared with another screen never snap, so you can still move windows between screens.
- **Press Esc** mid-drag to hide the strip and move the window normally.
- **Pause** from the menu-bar icon turns all of this off until you choose it again.

Turn off Dell Display Manager's Easy Arrange and macOS's own edge tiling (System Settings → Desktop & Dock) so windows don't get snapped twice. A guided setup for this is planned.

## Saved layouts

Save the windows on your current desktop as a named layout, with their apps, and bring the whole
arrangement back later.

- **Save Layout…** in the menu-bar menu lists the windows on this desktop, grouped by app. Untick any
  you don't want, name it, and save. Saving with an existing name asks before replacing it.
- **Choose a layout** in the menu to restore it with a full switch: apps that aren't running are
  opened, every window goes back to its place (minimised and hidden ones come back), and other apps
  with windows showing are hidden. Nothing is ever closed or quit.
- If something can't be restored (an app that isn't installed, a window on another desktop), a short
  notice says what was skipped.
- **Delete Saved Layout** removes one.

**With Stage Manager on**, saving lists the windows on your stage, ticked, and the windows parked in the
side strip under their own heading, unticked: tick any you want in the layout. Restoring makes the
layout your stage again, on each display: its windows come out of the strip onto the stage, each in its
place, and everything else stays in the strip. Nothing is hidden.

Stage Manager has no way for other apps to do this, so the restore clicks the strip the way you would:
the pointer briefly slides to the strip and comes back. Leave the mouse alone for the second or two
that takes. If you move it, the restore stops clicking and tells you which windows it left in the strip
(Shift-click one in the strip to add it to your stage). It never clicks unless the strip itself is
under the pointer.

Apps that get opened reopen whatever documents or tabs they normally would. An app that's still running
but has no window open is asked for a new one.

Layouts are kept in `~/Library/Application Support/Arrange It All/saved-layouts.json`.

**Dropping a window sometimes doesn't snap.** If macOS's own tiling is on (System Settings → Desktop &
Dock → "Drag windows to screen edges to tile"), the two fight over some drops: dragging a window macOS
tiled makes macOS put back its old size mid-drag. Turn macOS's tiling off and use Arrange It All's edges.

**Why do hidden apps disappear from my other desktops too?** Hiding is per app in macOS, so an app
hidden by a restore is hidden on every desktop. Click its Dock icon to bring it back.

## Build from source

Requires macOS 14 or later and Xcode.

```sh
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # then set your Team ID
make run
```

Setting a Team ID (a free Apple account works) signs the app with a stable identity, so macOS remembers its Accessibility permission between builds. Without it the app is signed ad hoc and you'll need to re-grant the permission after every build.

Run the core unit tests with `make test`.

## Why it needs Accessibility permission

macOS only lets an app move and resize other apps' windows if you allow it under **System Settings → Privacy & Security → Accessibility**. Arrange It All uses that permission only to move and resize windows. It makes no network connections.

## Licence

MIT. See [LICENSE](LICENSE).

## Thanks

- [Rectangle](https://github.com/rxhanson/Rectangle) (MIT), whose open-source code documents many of macOS's window-moving quirks.
