# Arrange It All

A small, open-source macOS menu-bar app for arranging windows: drag a window and drop it into a layout, use the keyboard, or save and restore whole layouts across screens.

**Status: early development.** Nothing is released yet. The design lives in [`docs/superpowers/specs/`](docs/superpowers/specs/) and the build plans in [`docs/superpowers/plans/`](docs/superpowers/plans/).

## Using it

- **Drag a window** by its title bar. After a short distance a strip of layouts appears at the top of that screen. Move over a box in any layout and a blue preview shows where the window will go; let go to snap it there.
- **Drag to an edge** instead: left or right edge for a half, a corner for a quarter, the top edge (away from the strip) for full screen. Edges shared with another screen never snap, so you can still move windows between screens.
- **Press Esc** mid-drag to hide the strip and move the window normally.
- **Pause** from the menu-bar icon turns all of this off until you choose it again.

Turn off Dell Display Manager's Easy Arrange and macOS's own edge tiling (System Settings → Desktop & Dock) so windows don't get snapped twice. A guided setup for this is planned.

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
