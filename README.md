# Gymless: Consistent Workouts

Previously StayFit (and Day Board). The Xcode project, targets, iCloud container and bundle ID keep their old names so existing data, friends and TestFlight installs carry over. Only the names people see changed.

iPhone app for a daily rep goal: pick your exercises and daily targets, log reps through the day, level up, and earn achievements. Built with SwiftUI and SwiftData, plus a lock screen widget and local reminders. The original design is in [day-board-spec.md](day-board-spec.md).

- `Shared/GoalEngine.swift` holds all the rules: training and rest days, the optional ramp, pace, XP, levels, streaks and achievements. It is pure Swift and unit tested.
- `Shared/Models.swift` holds the SwiftData models, the App Group container, and the snapshot the widget reads.
- `App/` holds the app itself:
  - Today
  - entry sheet
  - History: training days and rest days (last 16 weeks), records, daily totals and achievements. The tiles can be reordered (`Shared/HistoryLayout.swift`).
  - Settings and the exercise editor
  - onboarding
  - reminders
  - JSON backup
  - `LegacyMigration.swift`, which converts data from the old "Day Board" build
- `App/FriendsService.swift` and `App/FriendsView.swift` hold the Friends feature (see below).
- `Widgets/` holds the lock screen widget, in circular and rectangular sizes.
- `Tests/` holds the `GoalEngine` unit tests.

## Leveling

You earn XP like this. Bonuses are half flat and half scaled to the goal, so bigger goals earn more. The rules live in `GoalEngine.dayXP`, and the in-app "How XP works" screen (tap the level badge on Today) shows them with your own numbers.

| Action | XP |
|---|---|
| Each rep | 1 |
| Hitting an exercise's target | 10 + 10% of that target |
| Hitting every target | 50 + 25% of the day's total target |
| …before 6 PM | 10 + 5% of the day's total target |
| New best single set | +20 |
| New goal bonus: for 14 days after raising a target above your best ever | +25% of that exercise's reps |
| Each achievement | +50 |

Going from level n to n+1 takes 300 + 100 × (n − 1) XP.

## Rest-day activities

Optional extra XP on rest days. They never count toward a goal or the streak, and are stored as `ActivityLog`.

- **Activity point:** worth 5% of a full training day's XP at the latest goal, with a minimum of 8 XP.
- **Points earned:**

  | Activity | 1 point per |
  |---|---|
  | Run | 1 mile |
  | Hike | 1 mile |
  | Walk | 2 miles |
  | Bike | 3 miles |
  | Swim | 400 yards |
  | Meditate | 10 minutes |
  | Read | 20 minutes |
  | Journal | 1 page |

- **Caps:** at most 5 points per activity and 8 points per day.
- **Units:** amounts are stored in miles and yards. Metric phones enter and see km and meters instead.
- **Rest days only:** activities logged on a training day earn nothing.
- **Achievements:** first activity; 10 active rest days; 26.2 miles run; 100 miles walked; 10 hours read; meditated on 10 days.

## Getting harder

- **Ramp up** (optional): starts at a chosen percentage (10–90%) and rises in a straight line to 100% over a chosen number of weeks (2–16). Settings can skip ahead or go back a week. Skipping moves `programStartDate`, and past days keep their snapshotted targets.
- **Automatic increases** (optional): raises every target by N% every N weeks, starting after the ramp finishes.
- **"Getting easy?" cards**: shown on Today when a goal looks easy, once that exercise is done for the day. "Easy" means any of:
  - the same target hit 30 training days in a row;
  - one set of 60% or more of the target on 3 of the last 14 days;
  - the target done before noon on 10 of the last 14 training days.

  One tap raises the target by about 10%, starting tomorrow. "Not now" hides the card for 14 days.
- Every target change is logged as a `GoalChange`. Only raises above an exercise's best-ever target count toward the new goal bonus and the "Raised the bar" (1×, 3×) and "Doubled a starting target" achievements.

## Friends (CloudKit)

Friends share a small summary through the public database of the iCloud container `iCloud.com.colinfriedel.StayFit`: name, streak, level, today's reps per exercise, records (lifetime reps and best set per exercise), and achievements. The workout database itself stays on the phone (`cloudKitDatabase: .none`).

There are six record types. Every record is fetched by its ID, so no query indexes are needed.

| Record type | Record name | Field |
|---|---|---|
| `Profile` | `profile-<user>` | `payload`: the summary as JSON (including the level title); `photo`: the profile picture, as an asset |
| `Invite` | `invite-<CODE>` | `owner`: profile ID |
| `Accept` | `accept-<CODE>-<1…10>` | `profile`: the friend who used the code |
| `Kudos` | `kudos-<to>-<day>-<from>` | `from`: the giver. The record existing means kudos was given; deleting it takes it back. |
| `Block` | `block-<from>-<to>` | `from`. The blocked person's app finds it and drops the blocker. |
| `Report` | `report-<uuid>` | `reporter`, `reported`, `reason`, `name`. You review these in the Console. |

To review reports, the Console needs a queryable index on `recordName` for `Report`. Add it under Schema → Indexes, then deploy. After that, query `Report` records under Records → Public Database. To remove someone's content, delete their `Profile` record.

Each 6-character invite code works for up to 10 friends for 30 days.

Debug builds use the CloudKit **Development** environment. Release and TestFlight builds use **Production**. At launch, a Debug build saves one record of each type and then deletes them, which creates the schema in Development.

After the schema changes, deploy it to Production:
1. Go to https://icloud.developer.apple.com and open CloudKit Database.
2. Choose the container `iCloud.com.colinfriedel.StayFit`.
3. Click **Deploy Schema Changes…** and confirm.

## Development

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). Regenerate it after adding or removing files:

```bash
xcodegen generate
```

Run the tests:

```bash
xcodebuild test -project StayFit.xcodeproj -scheme StayFit -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Build and install on the iPhone

```bash
xcodebuild build -project StayFit.xcodeproj -scheme StayFit -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build -allowProvisioningUpdates
```

```bash
xcrun devicectl device install app --device <your-iphone-udid> build/Build/Products/Release-iphoneos/StayFit.app
```

You can also open `StayFit.xcodeproj` in Xcode, pick your iPhone and press Run.

## TestFlight

The bundle ID is still `com.colinfriedel.DayBoard`. That way Gymless installs over the old build and keeps its data.

1. In App Store Connect, create an app record with that bundle ID (its App Store name is now "Gymless: Consistent Workouts").
2. In Xcode, choose Product → Archive, then Distribute App → TestFlight & App Store.
3. Bump `CURRENT_PROJECT_VERSION` in `project.yml` before each upload.
4. Add your friend as a tester.

New users start with onboarding, where they pick their exercises.

## App Store screenshots

`design/screenshots/appstore/` holds the 6.9" (1320 × 2868) screenshots, made from `raw/` by `swift design/screenshots/frame.swift`. App Store Connect now asks for "iPhone with Dynamic Island (medium display)", 1206 × 2622, so the uploaded set is `appstore-1206x2622/`, made with:

```sh
for f in design/screenshots/appstore/*.png; do
  sips -s format jpeg -s formatOptions 95 -z 2622 1206 "$f" --out "design/screenshots/appstore-1206x2622/$(basename "$f" .png).jpg"
done
```

The app is iPhone only. Each target in `project.yml` sets `TARGETED_DEVICE_FAMILY: "1"`, because XcodeGen's target defaults otherwise add iPad, and App Store Connect then asks for iPad screenshots.

To retake the raw shots:

1. Build Debug for the iPhone 17 Pro Max Simulator.
2. Set the status bar: `xcrun simctl status_bar <udid> override --time 9:41 --batteryState charged --batteryLevel 100`.
3. Launch with `xcrun simctl launch <udid> com.colinfriedel.DayBoard -demo`.

`-demo` (Debug builds only, see `App/DemoData.swift`) wipes the Simulator's data, fills it with made-up history and fictional friends, and keeps Friends offline.

## Friends: usernames, search and requests

Invite links are `gymless://add/CODE`; older `stayfit://` links still open the app.

Friends can add each other three ways: an invite code (instant, both ways), a friend request found by
exact `@username` (or by name, for people who turn on "Let people find me by name"), or an invite sent
from Contacts. The Contacts invite uses the system picker, so the app never reads or uploads contacts.

New CloudKit record types (public database): `Handle`, `Request`, `Reply`. See the comment at the top of
`App/FriendsService.swift`. A Debug build creates them in the Development schema on launch. Then, in the
CloudKit Console (Development → Indexes), add:

- `Handle`: `nameKey` QUERYABLE, `recordName` QUERYABLE
- `Request`: `to` QUERYABLE, `recordName` QUERYABLE
- `Reply`: `to` QUERYABLE, `recordName` QUERYABLE

Deploy the schema to Production before shipping a build that uses it, or Release builds can't save usernames.

### Leaderboard

Opt-in, from the Leaderboard tab in Friends or Edit profile. Each person who joins writes one `Board` record
(`board-<profileID>`) with their name, username, level, streak, total XP, this week's XP and the ISO week key
(`2026-W51`). "This week" is XP earned on days Monday to Sunday in the person's own time zone; achievement XP
only counts toward all time. The app reads the top 100 sorted by `weekXP` (filtered to this week's key) or
`totalXP`. Add these indexes in the CloudKit Console:

- `Board`: `totalXP` QUERYABLE and SORTABLE, `weekXP` SORTABLE, `weekKey` QUERYABLE, `recordName` QUERYABLE

Scores are self-reported, so the app can't stop a modified client from posting a fake score. To remove someone
from the leaderboard and search, create a `Ban` record in the Public database with record name
`ban-<their profile ID>` (find the ID on their `Board` or `Report` record). Their app keeps working; they just
stop appearing to others.

Friend request notifications are CloudKit query subscriptions, so the app has the Push Notifications
entitlement (`aps-environment`). "Delete Friends account" (Friends menu and Settings) removes the profile,
photo, username, requests, replies, kudos, blocks and invites the person created, plus their subscriptions.
Reports are kept for moderation.

## Website

`site/` holds the static website at gymless.colinfriedel.com: home, privacy policy (`/privacy`) and
support (`/support`). It's its own Vercel project, importing this repo with the default root (`./`).
`vercel.json` at the repo root tells Vercel to serve `site/` with clean URLs and no build step.
