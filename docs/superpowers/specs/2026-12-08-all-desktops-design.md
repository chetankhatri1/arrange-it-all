# Saved layouts across all desktops: design

8 December 2026. This extends §5.5 of `2026-12-05-arrange-it-all-design.md` (the main design). Everything there still applies unless this document says otherwise.

## Intent

The owner keeps several desktops (Spaces) per screen. Their 43" has four; the laptop has one while docked and had four when undocked. Today a saved layout covers only the desktop on screen. The owner asked twice, on 5 and 8 December, for Save and Restore to cover all their desktops in one go.

They chose approach A below on 8 December: the app steps through the desktops itself.

## Goals, non-goals, anti-goals

**Goals**
- One action saves every desktop on every connected screen.
- Restoring such a layout arranges every desktop it covers in one go. Afterwards each screen is back on the desktop the user started on.
- It works with Stage Manager on (each desktop has its own stage and strip) and off.
- Hands-off is respected. Any mouse or keyboard use by the user stops it, and the notice says what it didn't reach.
- Existing one-desktop layouts keep working exactly as now.

**Non-goals**
- Moving a window from one desktop to another. There is no public API for it (main design §4).
- Creating, removing or reordering desktops.
- Changing macOS settings, such as the desktop shortcuts, "switch to a Space with open windows" or "rearrange Spaces".
- Full-screen app spaces. The sweep doesn't visit them deliberately, and nothing is placed in them.

**Anti-goals** (failures even if everything else works)
- Typing anything other than ⌃← / ⌃→, or clicking anywhere other than a Stage Manager strip entry.
- Leaving a screen on a different desktop from the one the user started on, unless the user took over mid-way.
- Hiding an app because it isn't on one desktop when the layout has it on another. Hiding is per app, so it would vanish from every desktop.

## Measured facts this rests on

All measured on the owner's Mac, 8 December 2026, macOS 27.2.
- Accessibility lists only the windows on each screen's current desktop.
- The window server lists windows on every desktop with frames, but with no titles (without Screen Recording permission) and nothing saying which desktop they're on.
- ⌃← / ⌃→ posted by the app switch the desktop of the screen under the pointer.
  - With the pointer on a one-desktop screen, nothing happens.
  - The new desktop's windows appear 0.3–0.55 s after the key, and once after 1 s.
  - `NSWorkspace.activeSpaceDidChangeNotification` follows at 0.6–0.85 s.
  - At the first or last desktop nothing changes and no notification comes.
- The owner's settings are macOS defaults:
  - activating an app jumps to the desktop holding its windows;
  - desktops rearrange themselves by recent use;
  - switching animates.
- Once, the first switch bounced straight back, right after the app had relaunched. So a switch can't be assumed to have landed or stayed.
- The owner's 43" desktops, left to right:
  1. empty;
  2. Calendar, Muse, Spark, WhatsApp;
  3. their main desktop;
  4. Hermes, Telegram.
- No public API gives a desktop's identity, the number of desktops, or which one is current. The `com.apple.spaces` preferences are undocumented and are not used.

## Approaches

- **A. The app steps through the desktops itself (chosen).**
  - Save and Restore press ⌃← / ⌃→ to visit each desktop on each screen, then return.
  - Pros: one action covers everything, and Stage Manager's strip clicks happen while the user is waiting with hands off.
  - Cons: the user sees the desktops slide past, about 1 s each. It depends on the desktop shortcuts being on (they are by default).
- **B. Act on each desktop when the user next visits it.**
  - Save uses each desktop as last seen; Restore arranges each desktop the next time it's visited.
  - Pros: no synthetic keys and nothing slides past.
  - Cons: a desktop not visited since login can't be saved, and restore finishes bit by bit. With Stage Manager the strip clicks happen just as the user arrives, hand on the mouse, so they'd often stop.
- **Not considered:** private APIs to read or switch Spaces. They are ruled out by the main design.

## Design

### 1. The sweep (shared by Save and Restore)

**What it does**
- It works on one screen at a time, with the pointer moved onto that screen first, as the strip clicks already do.
- The screen the user is on goes last, so they finish where they started.
- On each screen:
  1. Go right with ⌃→ until nothing changes. That is the last desktop.
  2. Go left, visiting every desktop, until nothing changes. That is the first desktop.
  3. Go right back to the starting desktop. The number of steps is known from the walk.
- A one-desktop screen is detected because the first ⌃→ and ⌃← both change nothing. That costs about 3 s per such screen.
- Builder's call: any visiting order that visits every desktop and returns home, if a cheaper one is found.

**How it tells whether a switch happened**
- **"A switch happened":** the Space-change notification arrived within 1.5 s of the key.
  - Visible windows can't be used alone. Two empty desktops look the same, as desktop 1 does on the owner's 43".
- **"It has landed":** the screen's visible window list has stayed the same for 300 ms after the notification.
- **"Nothing changed" (an edge):** no notification within 1.5 s.

**Recognising a desktop**
- During a sweep, each desktop has a position counted from the left (1-based, per screen).
- Between a save and a restore, positions can't be trusted: macOS rearranges desktops by recent use (on by default, on the owner's Mac), and desktops get added or removed.
- So restore recognises a saved desktop by its contents (§3): it is the current desktop on that screen holding most of its saved windows.
- Position is used only for saved desktops that contents can't place, such as an empty one.
- *(Claude's call, after builder review.)*

**It stops, without pressing any more keys, when:**
- the pointer isn't where the sweep left it, a mouse button is down, or a key or mouse event happened that the app didn't send (`CGEventSource.secondsSinceLastEventType`, compared with the app's own last post);
- a Space change happens that the sweep didn't cause (a notification while not switching, or a second one after a switch);
- a switch doesn't land within 2 s;
- more than 16 desktops are found on one screen (a safety cap).

**After it stops**
- **If the user took over:** the app leaves them where they are.
- **Otherwise:** it tries once to return each screen to its starting desktop.
- Either way, the notice says which desktops weren't done.

**Pointer and Stage Manager**
- The pointer goes back to where it was, unless the user moved it.
- Stage Manager's strip clicks run inside the sweep and use the same pointer guard.

### 2. Save

**New menu item: "Save All Desktops…"**
- It sits under "Save Layout…", which keeps saving only the desktop on screen.
- *(Claude's call: a separate item, because the sweep moves the screens around and the user should choose it.)*

**What happens**
1. It runs the sweep. On each desktop it captures what `WindowInventory.capture()` does today: showing windows, plus strip windows when Stage Manager is on.
2. It returns home.
3. It opens the Save window.

**The Save window**
- Windows are grouped by screen, then desktop ("43-inch · Desktop 2"), then app.
- Ticking is as today: stage windows ticked, strip windows unticked.
- Desktops that are empty aren't listed.
- If the sweep was stopped, the window says which desktops are missing. Save still works with what was captured.
- If no screen has more than one desktop, it saves this desktop only. It also says: "Only this desktop was found. If you have more, check that Mission Control's 'Move left a space' and 'Move right a space' shortcuts are on."

**What's stored**
- Each saved window also stores `desktop: Int?`, its desktop's position on its screen at save time, counted from the left.
  - It is `nil` for windows saved by "Save Layout…".
  - Old layout files are read unchanged.
- The layout also stores, per screen:
  - how many desktops that screen had;
  - which positions the save actually reached, empty ones included.
- Together these let restore tell three cases apart:
  - a desktop that was saved empty;
  - a desktop the save never reached, because the user stopped it;
  - a desktop added since.

### 3. Restore

**Which restore runs**
- A layout with any `desktop` set restores by sweeping.
- A layout with none restores exactly as today, with no sweep.

**Which saved desktop each desktop is**
- On each desktop visited, the windows visible are matched against the layout by window number, exact title and close title.
- The visited desktop is taken to be the saved desktop on the same screen that most of its matched windows belong to.
- Saved desktops still unclaimed after the sweep are paired with unclaimed visited desktops by position, in order.
- Only after that does index-order matching run.

**On each desktop visited**
1. **Matching:**
   - Matches by window number and title stand, whichever saved desktop they came from.
   - Index order runs only among windows saved for the saved desktop this desktop was taken to be. Index order across desktops would pair unrelated windows.
2. **Placing:** matched windows are placed on **the screen they're on**.
   - On their saved screen, today's placement rules apply.
   - Found on another connected screen: same relative position on the screen they're on. *(Claude's call, after builder review.)*
     - Moving such a window to its saved screen would drop it onto whatever desktop that screen is showing, in effect a move between desktops.
     - Docking moves desktops between screens: on the owner's Mac the laptop's four desktops now sit on the 43". Moving every window "home" would pile them onto one desktop.
   - A window found on another desktop or screen than it was saved on is reported, for example "on Desktop 3 instead of 2" or "on the 43" instead of the laptop".
   - Rearranged desktops recognised by their contents are not reported; that is normal.
3. **Stage Manager on:** the stage is built for this desktop as today, since each desktop has its own stage and strip.
4. **Opening apps:** a layout app that isn't running is opened, without activating it, on the first desktop visited that has its saved windows, so its window appears there.
   - If an app's saved windows span several desktops and it has to be opened, only the first desktop gets a window. The rest are reported.

**Hiding (Stage Manager off only)**
- Hiding is the last step. It happens only if the sweep finished without being stopped. A restore the user interrupted hides nothing, since they're starting to work. *(Claude's call, after builder review.)*
- It hides apps that are showing on a visited desktop the layout covers and appear nowhere in the layout.
  - "Covers" means the desktop was taken to be one of the saved desktops the save actually reached.
  - Desktops the save never reached, and desktops added since, are left alone.
- Never hide an app the layout has on any desktop.
- Never close or quit anything.

**Reporting**
- Saved desktops that no longer exist are reported, for example when the 43" now has 3 desktops.
- Screens that aren't connected follow the missing-screen rule (main design §5.5 step 6). Their desktop numbers are ignored, and their windows can only be placed if found on a connected screen.
- One notice for the whole restore, for example: "Restored Work: 14 windows on 3 desktops, 2 skipped (Slack: on Desktop 3 instead of 2; Desktop 4 of the 43" isn't there)". There's no notice on full success, as today.

### 4. Things the app itself must not trigger

- It never activates an app during a sweep except as Stage Manager's last resort (§5.5). Activating can jump to another desktop.
- If a jump happens anyway, the sweep stops, by the rule in §1.
- Opening an app always uses `activates = false`.

## Testing

- **Unit tests (ArrangeCore)** for the pure parts:
  - the sweep as a state machine (observations in, next key or stop out);
  - per-desktop matching, including the index-order restriction;
  - the stop rules;
  - the summary text;
  - reading old layout files.
- **Live on the owner's Mac**, through debug hooks as for saved layouts:
  - save all four 43" desktops;
  - disturb two desktops and restore;
  - hands-off mid-sweep;
  - a layout with a desktop that no longer exists (simulated);
  - Stage Manager per desktop.
- **Owner checklist items:**
  - the laptop undocked with its own desktops;
  - shortcuts turned off;
  - the feel of the slide.

## Left to the builder

- The visiting order and timings, within the measured numbers.
- Where the sweep code lives.
- The Save window's exact layout.
- The wording of the notices, within the main design's tone.
