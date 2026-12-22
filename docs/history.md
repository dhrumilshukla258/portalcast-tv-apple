# History

Append only: what, why, how it was checked.

## 2026-12-22: start

- Research on playback, tvOS versions, UIKit and SwiftUI, networking rules and App Review; the results
  and their links are in plan.md.
- The Android TV app's Kotlin code read in full (commit `1e0ed42`), parity.md written from it. Three
  values are newer than that commit: episodes load up to 15 pages, are always sorted, and answers are
  kept 10 minutes.
- PortalCastCore, its tests and shared cases, and an app shell that shows which part comes first.
- Checked: every JSON file parses, every shared case has its rule in the test and the other way round,
  the project file's references resolve, the tvOS version of the Apple APIs that were looked up is 18
  or older. **Not compiled, no test has run**: written on Windows.

## 2026-12-22: signing in

- Server address, pairing with QR code, e-mail and password, in SwiftUI; the models are apart from the
  views and have tests. One test draws each screen and keeps the picture in the test result.
- First compile (kiln job 1861, Xcode 27.3): the package's sources compile; its tests stopped at one name,
  as Foundation has a `ProgressReporter` of its own now. Ours is `WatchReporter`.
- `SessionState` had no public initializer, which the app's tests need.
- plan.md: there is no Apple TV; what the simulator can show and what stays open are listed apart.
- Checked: the tvOS version of the new SwiftUI and Core Image calls. **The sign-in screens are not compiled, no test has run.**

## 2026-12-22: rules taken over again

- From Android's fixes of that day: `series` of movie-link, direct live streams, rating text; the shared
  cases `season-number` and `rating-label` came with them.
- kiln job 1862 (first commit): the app builds; its tests stopped at the `SessionState` initializer.
- Counts of a stored catalog are in plan.md. They moved the second player behind the App Store.
