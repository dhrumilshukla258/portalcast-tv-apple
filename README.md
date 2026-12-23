<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/portalcast-logo.svg">
    <img src="docs/brand/portalcast-logo-on-light.svg" alt="PortalCast" width="320">
  </picture>
</p>

<p align="center"><b>PortalCast for Apple TV</b> is the native tvOS app for PortalCast: your IPTV and your Jellyfin in one Home, with the same screens, words and behaviour as the Android TV app.</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/tvOS-18%2B-000000?style=flat-square&logo=appletv&logoColor=white" alt="tvOS 18+">
  <img src="https://img.shields.io/badge/status-in_development-F59E0B?style=flat-square" alt="In development">
  <img src="https://img.shields.io/badge/license-MIT-22C55E?style=flat-square" alt="MIT">
</p>

<p align="center">
  <a href="https://portalcast.stream">Website</a> ·
  <a href="https://github.com/dhrumilshukla258/portalcast-server">Server</a> ·
  <a href="https://github.com/dhrumilshukla258/portalcast-webui">Web app</a> ·
  <a href="https://github.com/dhrumilshukla258/portalcast-tv-android">Android TV app</a> ·
  <b>Apple TV app</b>
</p>

---

## Status

**In development.** The app is written and is tested in the Apple TV simulator only; it has not run on a real Apple TV yet. There is nothing to download: to try it, build it in Xcode.

It needs a running [PortalCast Server](https://github.com/dhrumilshukla258/portalcast-server).

## What is in it

- **Home, Movies and Series**: the title to resume, Continue Watching, rows made for each viewer, one card per title across its versions. It opens on the Home it showed last.
- **Filters**: genre, language, country, channel or platform, mood and rating, plus the provider's IPTV categories and My library.
- **Hold OK on a title** to add it to My List, mark it watched or say "Not interested".
- **Movie and series pages**, **Cast** and a page for each person.
- **Live TV** with now and next from the guide, favourites and recent channels.
- **Sports**: the coming matches of the sports each viewer picks, with the channel showing each one.
- **Search** across movies, series, people and channels.
- **Player**: resume, the next episode, subtitles with per-title timing, audio tracks.
- **Top Shelf**: Continue Watching on the Apple TV's Home Screen; a press opens the title, Play plays on.
- Sign in with a pairing code from your phone, or with email and password; progress, My List and favourites sync with the other apps.

### Not yet

- **MKV files and some other formats.** The app plays what Apple's player opens: HLS and MP4, not MKV, AVI or a bare transport stream. It says so when a title cannot be played. A second player for these is planned.
- Smoothness, memory, HDR and surround sound on a real Apple TV are not checked.

What tvOS makes different from the Android TV app is listed in [docs/parity.md](docs/parity.md).

## Build

You need a Mac with Xcode (27.3 is what the project is built with). No packages are downloaded.

1. Open `PortalCast.xcodeproj`.
2. Choose the scheme **PortalCast** and an Apple TV simulator, then Run. No Apple account is needed.
3. Enter your server address (`192.168.1.10:3000` or `https://tv.example.com`) and approve the code it shows from the web app.

For your own Apple TV, create `Config/Signing.xcconfig` (git ignores it) with your team and a bundle id of your own:

```
DEVELOPMENT_TEAM = YOURTEAMID
APP_BUNDLE_ID = com.example.portalcast
```

Tests:

```bash
swift test --package-path PortalCastCore      # the rules, models and networking; no simulator
xcodebuild test -project PortalCast.xcodeproj -scheme PortalCast \
  -destination "platform=tvOS Simulator,name=Apple TV 4K (4th generation)"
```

## Docs

- [docs/plan.md](docs/plan.md): decisions and open work
- [docs/parity.md](docs/parity.md): every behaviour, where it is in the Android TV app, and its state here
- [docs/history.md](docs/history.md): what was done and how it was checked
- [CLAUDE.md](CLAUDE.md): where things are, and rules that are easy to get wrong

## Disclaimer

PortalCast is software only. It does not provide, host or distribute any content; you connect it to a provider you are entitled to use and, if you like, to your own Jellyfin server. PortalCast is not affiliated with Jellyfin or Apple.

## License

MIT, see [LICENSE](LICENSE).
