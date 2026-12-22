# CLAUDE.md

Native Apple TV app of PortalCast (Swift 6, tvOS 18), a client of `portalcast-server` over `/api/v2`.
The Android TV app (`../portalcast-tv-android`) is the specification: same screens, words, behaviour.

Repos, side by side in one folder: [portalcast-tv-apple](https://github.com/dhrumilshukla258/portalcast-tv-apple) (this one),
[portalcast-server](https://github.com/dhrumilshukla258/portalcast-server), [portalcast-webui](https://github.com/dhrumilshukla258/portalcast-webui) and
[portalcast-tv-android](https://github.com/dhrumilshukla258/portalcast-tv-android).

## Read in this order

1. [docs/plan.md](docs/plan.md): decisions, milestones, open work.
2. [docs/parity.md](docs/parity.md): every behaviour, its Kotlin source and its state here. Update its row
   in the commit that changes it.
3. `../portalcast-tv-android/docs/api-contract.md`: the server's answers. It is not repeated here.
4. [docs/history.md](docs/history.md): what was done and how it was checked.

## Where things are

| Path | What |
|---|---|
| `PortalCastCore/` | Swift package, Foundation only: models, networking behind `HTTPTransport`, session, pairing, progress, all rules, all words (`Copy.swift`), colours and sizes (`Design.swift`) |
| `PortalCastCore/Tests/…/Fixtures/shared-cases/` | Rules as plain JSON. `scrub-speed`, `variant-labels`, `episode-order`, `season-number` and `rating-label` are the files the Android and web repos run too: never edit them here, copy them again |
| `App/` | The app: UIKit, SwiftUI for forms |
| `AppTests/` | Tests that need the app; they leave pictures of the screens in `screens/` |
| `UITests/` | The remote walks through the app, which answers itself then (`App/Debug/CannedServer.swift`, debug builds only) |
| `PortalCast.xcodeproj` | Hand-kept. `App/`, `AppTests/` and `UITests/` are synchronized folders: adding a file needs no change |
| `Config/` | Build settings and Info.plist. `Signing.xcconfig` (team id) is not in git |

## Rules

- A word, value or rule exists once. If Android changes it, change it here and its case in the JSON.
- Sizes are written in Android's dp; `Layout.points` turns them into points (1 dp = 2 points).
- Never play or log an item's `cmd`: ask movie-link. A channel's `cmd` is played as it is.
- `/movies` and `/series` always need `category`; `*` when unknown.
- The User-Agent must not hold Tizen, SmartTV or WebOS (`ApiClient.userAgent`).
- `series_number` can be the episode on some portals; show `seasonNumber` instead.
- New dependencies need the owner's yes, and must be there without network during a build.
- The repo is public. No server addresses, provider names, team ids, accounts or people's devices in files or
  commits. Tests use invented ones.

## Build and test

`kiln.toml` has the commands: platform `core` for the package (no simulator), `tvos` for the app and its
tests. No package is downloaded. The simulator build is signed ad hoc, which needs no account and gives
the tests a Keychain.

## Where we differ (from the baseline)

- Swift, not Rust: the gate is both platforms in `kiln.toml`, run by kiln's Mac worker (the lead submits).
- Work goes to the branch `beta`; the lead pushes.
