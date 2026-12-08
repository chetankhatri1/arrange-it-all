# Manual test: milestone 1, the drag picker

Run this before every release that touches dragging. Build with `make run`.

**Before you start:** turn off the other window movers, or they will react to the same drags:
DDPM's Easy Arrange, System Settings → Desktop & Dock → "Drag windows to screen edges to tile"
and "Hold ⌥ key while dragging windows to tile", Stage Manager, and Rectangle if it's running.

Tick each box when it passes. Note anything that fails underneath its line.

- [ ] 1. **On the 43":** drag a window and the strip appears. Drop into each of the six 6-grid boxes, then into a halves box and a main + side box. Each lands in the box you dropped it in.
- [ ] 2. **On the laptop alone:** the same as 1.
- [ ] 3. **Edges:** drag to the left edge, the right edge, all four corners, and the top edge away from the strip. Each snaps to its half, quarter or full screen. Edges where the laptop and the 43" meet never snap.
- [ ] 4. **Not window moves:** select text by dragging, drag a file in Finder, resize a window from its edge, drag a slider. No strip appears.
- [ ] 5. **Esc:** press Esc mid-drag. The strip disappears and the window moves normally, with no snap.
- [ ] 6. **Interrupted drags:** press ⌘-Tab mid-drag, and separately open Mission Control (F3) mid-drag. No strip is left on screen.
- [ ] 7. **Awkward windows:** snap System Settings, Calculator, Chrome and VS Code. Each lands correctly; fixed-size windows sit centred in the box.
- [ ] 8. **Pause:** choose Pause from the menu (the icon greys out). Dragging does nothing. Choose it again to resume; dragging works again.
- [ ] 9. **Idle performance:** run `top -l 2 -s 3 -stats command,cpu,mem | grep "Arrange It All"`. The second sample shows CPU 0.0–0.3% and MEM under 50M.
- [ ] 10. **Feel:** the strip appears without visible delay, and snaps feel instant.
- [ ] 11. **Small screen, big window:** on the laptop alone, snap System Settings into the right third and into the 6-grid bottom-right box. It stays fully on screen and above the Dock.
- [ ] 12. **Mission Control drop:** drag a window and hold it against the top edge until Mission Control opens. Drop it on another desktop: it isn't resized. Drag again and drop it back on this desktop: no unexpected snap.
- [ ] 13. **Other arrangements:** in System Settings → Displays, put the 43" above and to the left of the laptop, then repeat items 1 and 3.
- [ ] 14. **Trackpad dragging:** with three-finger drag (or tap-to-drag) on, drag a window and pause for a second mid-drag. The strip stays up, and dropping into a box still snaps.
- [ ] 15. **Memory after use:** after a dozen drags on the 43", run the command from item 9. MEM stays under 50M.
