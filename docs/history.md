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
