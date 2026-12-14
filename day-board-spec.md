# Day Board — Build Spec (v1)

A personal iPhone app for one user (Colin) that replaces a bedroom whiteboard. Every other day, Colin spreads **pullups, pushups and situps** through the day toward daily targets (building to 100 / 200 / 100). A lock screen icon opens the app; Colin types in the reps just done (any amount) or corrects the day's total. The app sends reminders through the day and makes progress feel like a game.

**Hand this file to Claude Code as the source of truth.** Where something is unspecified, choose the simplest option.

---

## 1. Platform and tech

| Item | Choice |
| --- | --- |
| Device | iPhone, **iOS 17.0+** |
| UI | SwiftUI, dark mode first (must also look right in light mode) |
| Storage | SwiftData, stored in an **App Group** container so the lock screen widget can read today's counts |
| Widget | WidgetKit lock screen widget that opens the app (no interactive widgets or controls) |
| Notifications | UserNotifications, local only; tapping one opens the app |
| Network / accounts | None. No backend, no login, no analytics, no third-party packages |
| Units | Reps only (no weights in v1) |

Targets in Xcode: `DayBoard` (app), `DayBoardWidgets` (widget extension). Shared code (models, `BoardEngine`) lives in a folder both targets compile.

> Signing: Colin has a paid Apple Developer account; use it for the app, widget extension and App Group.

---

## 2. Core concepts and rules

### 2.1 Exercises
Three fixed slots, in this order:

| Slot | Default name | Alternates that count toward it |
| --- | --- | --- |
| pull | Pullups | Chin-ups |
| push | Pushups | Incline pushups, diamond pushups |
| core | Situps | Crunches, leg raises, hanging knee raises |

- Names and alternates are editable in Settings.
- Alternates: in the entry sheet (§4.2), the user can pick an alternate movement. Reps from alternates count 1:1 toward the slot's target. Store the movement name on the entry.

### 2.2 Board days (every-other-day rhythm)
- A **board day** alternates with a **rest day**.
- Stored state: `nextBoardDate` (a calendar date). On first launch it is today.
- Rule, evaluated at app launch, widget refresh and midnight rollover:
  - If today == `nextBoardDate` → today is a board day.
  - If today > `nextBoardDate` and that board day had **no entries** → the missed board **shifts**: today becomes the board day (`nextBoardDate = today`). The rhythm moves; it never "breaks".
  - When a board day ends (midnight), `nextBoardDate = boardDate + 2 days`.
- If the user logs reps on a rest day, accept them: today becomes a board day, and `nextBoardDate` is recalculated from today. (Doing extra is never blocked.)
- Settings: "Make today a board day" / "Make today a rest day" buttons to manually swap.
- Day boundary: local midnight. (Setting: "Day ends at" 12 AM–4 AM, default 3 AM, so late-night reps count for the evening's board.)

### 2.3 Targets and ramp-up
Default is a 7-week ramp starting from the first board day. Week number = floor(days since program start / 7) + 1.

| Week | Pullups | Pushups | Situps |
| --- | --- | --- | --- |
| 1 | 50 | 100 | 50 |
| 2 | 60 | 120 | 60 |
| 3 | 70 | 140 | 70 |
| 4 | 80 | 160 | 80 |
| 5 | 90 | 180 | 90 |
| 6 | 95 | 190 | 95 |
| 7+ | 100 | 200 | 100 |

- Settings: toggle "Ramp up" (default on). Off = full targets now. Each target is also directly editable; editing a target turns the ramp off for that slot.
- **Each BoardDay snapshots its targets** when it starts, so history stays correct when targets change.

### 2.4 Pace
- Pace window: first reminder time → last-call time (defaults 10:00 AM → 8:30 PM).
- Expected reps at time *t* = target × (fraction of window elapsed), clamped 0…target.
- **On pace** if logged ≥ expected for every slot.

---

## 3. Data model (SwiftData)

```text
Settings (singleton)
  programStartDate: Date
  nextBoardDate: Date (date only)
  dayEndsHour: Int = 3
  rampEnabled: Bool = true
  reminderTimes: [DateComponents] = [10:00, 13:00, 16:00, 19:00]
  lastCallTime: DateComponents = 20:30
  remindersEnabled: Bool = true
  skipRemindersWhenOnPace: Bool = true
  restDayNote: Bool = false
  freezesBanked: Int = 0          // max 2
  lastFreezeAwardDate: Date?

SlotConfig (3 rows: pull, push, core)
  slot: String (pull|push|core)
  displayName: String
  manualTarget: Int?              // nil = use ramp table
  alternates: [String]

BoardDay
  date: Date (date only, unique)
  kind: board | rest
  targetPull, targetPush, targetCore: Int   // snapshot
  status: inProgress | cleared | partial | missed | rest
  clearedAt: Date?
  xpEarned: Int

BoardEntry
  id: UUID
  boardDate: Date (date only)
  slot: String
  movement: String                // "Pullups", "Chin-ups", ...
  reps: Int
  loggedAt: Date
  kind: add | correction        // correction = delta created by "Set total"

PlayerStats (singleton, derived but cached)
  totalXP: Int
  level: Int
  boardStreak: Int
  longestBoardStreak: Int
  lifetimePull, lifetimePush, lifetimeCore: Int
  bestEntryPull, bestEntryPush, bestEntryCore: Int   // biggest single "add" entry
  unlockedMilestones: [String]
```

`PlayerStats` must be fully recomputable from `BoardEntry` + `BoardDay` (add a debug "Recompute stats" button).

Put all rules in one pure `BoardEngine` type (no SwiftUI imports) so they are unit-testable: board-day resolution, targets for a date, pace, XP, streak, milestones.

---

## 4. Screens

Three tabs: **Board** (default), **History**, **Settings**. Big tap targets (min 60 pt), usable one-handed.

### 4.1 Board (home)
Top bar:
- Left: "Board day" or "Rest day" + date ("Thu, Dec 4").
- Right: flame icon + board streak number; level badge ("Lv 4") with thin XP progress bar beneath.

Body on a **board day**: three stacked tiles (Pullups, Pushups, Situps). Each tile:
- Left: progress ring (fills toward target, small tick on the ring at the current pace point). Center of ring: logged count large, "/target" small.
- Right: name (bold), "38 left" (or "Done ✓" when complete, ring turns green), today's entries in small text: "9:14 +12 · 11:02 +8" (most recent 4, then "+N more").
- The whole tile is tappable and opens the entry sheet (§4.2).

Body on a **rest day**: calm card "Rest day — board tomorrow", yesterday's result, and a small secondary button "Do a board anyway" (turns today into a board day).

Below tiles: one-line status — "On pace", "Behind pace — 30 pushups to catch up", or "Board cleared at 4:12 PM".

When all three targets are met: full-screen **"Board cleared"** moment — a marker-wipe animation across the three tiles, XP earned counting up, streak +1, haptic success. Tap to dismiss.

### 4.2 Entering numbers
Tapping a tile opens a sheet for that exercise:
- Large number field with the keypad already up (autofocused, empty). Stepper buttons −1 / +1 / +5 beside it for small tweaks.
- Segmented control: **Add reps** (default) or **Set today's total**.
  - Add reps: the number is added as a new entry. Shows a live preview: "62 → 74 / 100".
  - Set today's total: the number replaces the day's total for this exercise. The app stores the difference as a `correction` entry (positive or negative), so history and stats stay consistent.
- Movement picker (slot name + alternates), defaulting to the last one used.
- "Save" button (also the keyboard's return key). Light haptic, sheet closes, ring animates.
- The sheet also lists today's entries for that exercise; swipe an entry to delete it, tap to edit its number.

Any amount is allowed, including going over the target (shown as "+12 extra").

### 4.3 History
- **Calendar heatmap** (GitHub-style, last 16 weeks): board days colored by % of total target completed (0, 1–49, 50–99, cleared). Rest days shown as a faint dot.
- Tap a day → day detail: targets, totals per slot, every entry with time.
- **Totals chart** (Swift Charts): daily total reps per slot for the last 30 board days, with target line.
- **Records card**: lifetime totals per slot, biggest single entry per slot, longest board streak, boards cleared.
- **Milestones grid** (see §6), locked ones greyed.

### 4.4 Settings
- Targets: ramp toggle, current week of ramp, per-slot target override.
- Exercises: name, alternates (add/remove).
- Schedule: next board day, "make today board/rest", day-ends hour.
- Reminders: on/off, the 4 times (editable, add/remove), last call time, skip-when-on-pace toggle, rest-day note toggle.
- Data: export all data as JSON (share sheet), import JSON, recompute stats.

---

## 5. Reminders

- Scheduled only for **board days**, as local notifications. Reschedule whenever: app opens, an entry is logged, settings change, day rolls over.
- Defaults: **10:00 AM, 1:00 PM, 4:00 PM, 7:00 PM**, plus **last call 8:30 PM** if the board isn't cleared.
- Content, computed at schedule time and refreshed on every log:
  - Title: "Board time 💪" (last call: "Last call for the board")
  - Body: what's left, e.g. "38 pullups · 80 pushups · 60 situps to go"
- Tapping a reminder opens the app on the Board tab. No action buttons.
- **Skip when on pace**: when an entry is logged, cancel any pending reminder whose time would find the user on/ahead of pace (calculate expected at that reminder time vs current totals). Last call is never skipped unless cleared.
- When the board is cleared: cancel all remaining reminders for the day.
- Rest day: none, unless "rest day note" is on (one at 10:00 AM: "Rest day. Board tomorrow.").
- Ask for notification permission on first launch after a one-screen explanation.

---

## 6. Game mechanics

### 6.1 XP
| Event | XP |
| --- | --- |
| Each rep logged | 1 |
| A slot reaches its target | 25 |
| Board cleared (all three) | 100 |
| Board cleared before 6 PM | +25 bonus |
| New biggest single entry (any slot, `add` entries only) | 20 |
| Milestone unlocked | 50 |

Deleting or correcting an entry adjusts its XP (recompute day XP from entries).

### 6.2 Levels
XP needed to reach level *n+1* from *n* = 300 + 100 × (n − 1). (Lv1→2: 300, Lv2→3: 400, …). Level-up shows a small banner with haptic.

### 6.3 Board streak
- Counts consecutive board days with status **cleared**.
- A **partial** board (≥ 50% of total target reps) keeps the streak alive but doesn't add to it.
- A board day below 50% or missed: spend a **freeze** if one is banked (streak kept, show "Freeze used ❄️"); otherwise streak resets to 0.
- Earn 1 freeze per 7 cleared boards, max 2 banked.
- Shifted board days (§2.2) don't count as missed.

### 6.4 Milestones (badges)
First board cleared · 3 / 10 / 25 / 50 / 100 boards cleared · board streak 5 / 10 / 25 · lifetime pullups 1,000 / 5,000 / 10,000 · lifetime pushups 2,000 / 10,000 / 20,000 · lifetime situps 1,000 / 5,000 / 10,000 · first full-target board (100/200/100) · cleared before noon · 15 / 20 / 25 pullups in one entry.

---

## 7. Lock screen widget

The point of the widget is a one-tap way into the app from the lock screen. No logging happens in the widget.

| Family | Content | Tap |
| --- | --- | --- |
| `accessoryCircular` (default) | App icon glyph (a whiteboard/marker symbol). On board days, a thin ring around it shows total progress across all three exercises; on rest days, just the glyph | Opens the app on the Board tab |
| `accessoryRectangular` (optional) | "62/100 · 120/200 · 40/100" and the streak flame | Opens the app on the Board tab |

- Use `widgetURL` (e.g. `dayboard://board`) so a tap always lands on the Board screen.
- The widget reads today's totals from the shared App Group store. After any save in the app, call `WidgetCenter.shared.reloadAllTimelines()`. Also refresh at day rollover.

---

## 8. First launch (≤ 4 screens, all skippable)
1. "Your whiteboard, in your pocket." One line about the every-other-day board.
2. Starting point: "Ramp up from 50/100/50 (recommended)" or "Start at 100/200/100".
3. "Is today a board day?" Yes / No (sets `nextBoardDate`).
4. Notification permission + "Add the lock screen icon" tip with a static illustration (long-press lock screen → Customize → add Day Board).

---

## 9. Acceptance criteria

Logging
- [ ] Tapping a tile opens the entry sheet with the keypad up; typing a number and pressing Save adds it, and the ring, count, "left" text and XP update immediately.
- [ ] "Set today's total" replaces the day's total for that exercise (stored as a correction entry), including lowering it.
- [ ] Any amount can be entered (1, 7, 23...); going over the target is allowed and shown as extra.
- [ ] An alternate movement can be chosen; its reps count toward the slot.
- [ ] Today's entries can be edited or deleted from the sheet, and totals and XP follow.

Rhythm
- [ ] Board and rest days alternate; a board day with zero entries shifts to the next day rather than counting as missed.
- [ ] Logging on a rest day turns it into a board day and recalculates the next board day.
- [ ] Targets follow the 7-week ramp table; each day keeps its snapshot after targets change.

Reminders
- [ ] On a board day, notifications fire at 10 AM, 1 PM, 4 PM and 7 PM plus an 8:30 PM last call, each listing what's left.
- [ ] Tapping a reminder opens the Board tab; after logging, the next reminder's text reflects the new totals.
- [ ] Reminders are skipped when on pace, and all are cancelled once the board is cleared.
- [ ] No reminders on rest days (unless the rest-day note is on).

Widgets
- [ ] The circular lock screen widget can be added from lock screen customization and opens the app on the Board tab in one tap.
- [ ] Its progress ring reflects today's totals within a few seconds of saving in the app, and shows only the glyph on rest days.

Game
- [ ] Clearing all three targets plays the "Board cleared" animation once, awards XP, and increments the streak.
- [ ] Streak rules (partial keeps, freeze use, reset) behave as in §6.3, covered by unit tests.
- [ ] Milestones unlock exactly once with a banner.

Data
- [ ] All data survives app restarts and phone restarts; JSON export then import reproduces identical stats.
- [ ] `BoardEngine` has unit tests for: board-day resolution (normal, missed shift, rest-day logging, day-ends-hour), ramp targets by week, pace, XP, streak, freezes, milestones.

---

## 10. Build order (each step usable on its own)

1. Models + `BoardEngine` + unit tests.
2. Board screen with the entry sheet (add / set total) and rings. → **Usable on day 1.**
3. Lock screen widget (icon that opens the app, with progress ring).
4. Reminders with pace skipping.
5. XP, levels, streak, "Board cleared" moment, milestones.
6. History tab and Settings polish, JSON export/import, onboarding.

## 11. Out of scope for v1
Quick-log buttons (interactive widgets, lock screen controls, notification actions), gym lifts and weights, climbing logs, Apple Watch, iCloud sync, Apple Health, social features, accounts. (Planned later; keep the model simple but don't block adding a `Session`/`LoggedSet` model next to it.)
