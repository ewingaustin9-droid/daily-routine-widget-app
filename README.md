# DAILY

A native iPhone routine checklist that lives in a large, interactive Home Screen widget.
Swift, SwiftUI, WidgetKit and App Intents. iOS 17 or later. No accounts, servers or internet use.

| Folder | Contents |
| --- | --- |
| `Packages/DailyCore` | All logic, with unit tests: dates, recurrence, paging, SQLite storage, history, backup |
| `Shared` | The widget panel and its App Intents, compiled into both the app and the widget |
| `Widget` | Widget extension: configuration, timeline, Xcode previews |
| `App` | Today, Routines, History, Customize |
| `Config` | Signing settings, entitlements, Info.plists |

## Set your identifiers (both routes)

Edit `Config/Daily.xcconfig`:

- `BUNDLE_PREFIX`: something unique to you, such as `com.yourname`. The app ID, widget ID and App Group all derive from it.
- `DEVELOPMENT_TEAM`: your 10-character Team ID. Only needed for the Mac route.

## Install with a Mac

1. Install Xcode 16 or later and open `DAILY.xcodeproj`.
2. Xcode > Settings > Accounts: add your Apple ID.
3. Select the **DAILY** target > Signing & Capabilities, choose your team, and check that App Groups lists
   `group.<your prefix>.daily` with a tick. Do the same for **DailyWidget**. The group must be identical in both.
4. Connect the iPhone, turn on Settings > Privacy & Security > Developer Mode, and restart it.
5. Choose the iPhone as the destination and press Run. With a free Apple ID, also trust the developer under
   Settings > General > VPN & Device Management.

## Install without a Mac

1. Put this folder at the root of a GitHub repository. `.github/workflows/build.yml` then tests and builds it on a hosted Mac.
   (macOS minutes are free for public repositories and use up a private repository's allowance faster.)
2. Download `DAILY-ipa` from the finished run on the Actions tab and unzip it.
3. Install the `.ipa` with a sideloading tool for Windows, such as AltStore or Sideloadly, signed in with your Apple ID.
   Keep app extensions when asked; the widget is one.
4. Turn on Developer Mode as above.

If the app reports that the App Group is not available, the tool did not sign the app and widget with a shared group.

## Apple Developer account

- **Free Apple ID**: works for your own iPhone. The app must be re-signed every 7 days; data is kept if you install over the top.
- **Paid program**: lasts a year, and is required for TestFlight or the App Store.

## Add the widget

Open DAILY once and choose a starting routine. Then touch and hold the Home Screen > Edit > Add Widget > DAILY > Add Widget.
Touch and hold the widget > Edit Widget to give that one its own routine, display mode or theme.

## Tests

`swift test --package-path Packages/DailyCore` on a Mac or Linux (Linux needs `libsqlite3-dev`), or Product > Test in Xcode.

## Known limits

- iOS decides when widgets refresh. Two days of changes, including resets, are prepared in advance, but exact timing is not guaranteed.
- Widget rows are about 28 pt tall in Compact, under Apple's 44 pt guideline. The whole row is the target; Roomy is about 40 pt.
- Widgets with identical settings share a page position, because iOS gives an intent no way to tell them apart.
- iOS holds 64 pending reminders per app. DAILY schedules the next 60, tops them up in the background when iOS allows, and
  warns you if they run out. A reminder may still appear for a task checked off in the widget if iOS keeps the widget from cancelling it.
- After changing timezone the widget catches up at its next refresh. Until then, taps for a day that has ended are ignored.
