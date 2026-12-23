# Plan

## Goal

The Android TV app as a native Apple TV app: same screens, words and behaviour ([parity.md](parity.md)),
60 frames a second, little memory, for anyone's PortalCast server.

The code is public at [portalcast-tv-apple](https://github.com/dhrumilshukla258/portalcast-tv-apple), beside [portalcast-server](https://github.com/dhrumilshukla258/portalcast-server),
[portalcast-webui](https://github.com/dhrumilshukla258/portalcast-webui) and [portalcast-tv-android](https://github.com/dhrumilshukla258/portalcast-tv-android).

Not goals: a shared or cross-compiled core, WireGuard, several sources at once, an iPhone app, casting,
finding the server by itself (Android TV cannot either, and the server would have to announce itself).

## Decisions

### Playback: AVPlayer first, a second player for what it cannot open

What the server hands out:

| What | Form | AVPlayer |
|---|---|---|
| Live TV | HLS, `application/vnd.apple.mpegurl`, the provider's own segments, usually MPEG-TS | H.264 yes. HEVC in TS no. MPEG-2 video or interlaced: not to be counted on |
| Movie or episode with `m3u8=1` | HLS, rewritten | as above |
| Movie or episode without | the provider's file as it is, with ranges: MP4 or MKV | MP4 yes, MKV no |
| The server's own library | the file as it is; HLS made for browsers only for H.264 with other audio | MP4 yes, MKV no |
| Online subtitles | WebVTT | drawn by the app, as on Android |

Apple's rules: H.264 in fMP4 or TS, HEVC only in fMP4, AC-3 and E-AC-3 allowed, interlaced not
([HLS authoring specification](https://developer.apple.com/library/archive/documentation/General/Reference/HLSAuthoringSpec/),
1.2, 1.5, 1.14, 2.5). Swiftfin lists MKV, bare TS, DTS, TrueHD and MPEG-2 as not playable by AVPlayer
([its table](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/players.md)).

| Way | For | Against |
|---|---|---|
| **AVPlayer on the server's addresses** | no dependency, least power and memory, HDR and Dolby from the system, frame rate matching through [AVDisplayManager](https://developer.apple.com/documentation/avkit/avdisplaymanager) | the formats above |
| Own remux on the device to fMP4 | keeps AVPlayer | a demuxer and muxer of our own. A resource loader is not enough: segments under an own scheme fail with -12881 ([forum](https://developer.apple.com/forums/thread/113063)), so also a small HTTP server in the app |
| AVSampleBufferDisplayLayer with own demuxing | full control | clock, seeking and audio sync are ours to build |
| [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.85.0 (2026-12-21) | FFmpeg reads, fMP4 goes to AVPlayer over a local address, software only where needed; [handles](https://github.com/superuser404notfound/AetherEngine/blob/main/docs/formats.md) HEVC in TS, interlaced, DTS, TrueHD, MKV subtitles, HDR switching; tvOS 17.4; LGPL-3.0 with an App Store exception | several releases a week; how many maintain it was not checked |
| [MPVKit](https://github.com/mpvkit/MPVKit) 1.1.1 (2026-12-14: mpv 0.42, FFmpeg 9.1) | plays nearly everything, Swiftfin's default; LGPL-3.0 without its GPL build | own picture path: no frame rate matching in Swiftfin's table; LGPL in an App Store app needs care |
| KSPlayer | much used in IPTV apps | GPL, or paid for LGPL ([readme](https://github.com/kingslay/KSPlayer)) |
| VLCKit | long known | limited HDR and no picture in picture according to third parties; its licence was not checked |

**Main path: AVPlayer** with our own controls over an AVPlayerLayer (the system's player view cannot
look and behave like Android TV). **Fallback: AetherEngine**, as it keeps AVPlayer's picture and sound
where it can; MPVKit if it disappoints. Both stand behind one `PlayerEngine` protocol. The file's
`container_extension` picks the player; without one AVPlayer tries first.

**How much needs the fallback.** Counted by the lead in a stored catalog of one Stalker portal
(2026-12-04), no provider asked:

| | `.m3u8` | `.mp4` | `.mov` | MKV, bare TS |
|---|---|---|---|---|
| Films (103,749) | all | | | none |
| Episodes | 961,143 | 921 | 1 | none |

Of 198 titles played so far the codec is known for 93 (up to 2160p), all H.264; for 105 none was noted, so
HEVC in TS stays possible. AVPlayer alone covers this kind of provider. The second player is for Xtream and
M3U providers with MKV, for own libraries, and for HEVC in TS if it turns up; so it comes **after the App
Store**. Until then the player says plainly that it cannot open such a format, and names the case in its
error so that it can be counted.

**Dependency to approve before M7:** AetherEngine, pinned to one release, LGPL-3.0 with exception;
brings FFmpeg and dav1d. Its size in the app is not measured. (For scale, MPVKit's archives for all
Apple platforms are about 120 MB zipped.) kiln builds without network, so it has to be in kiln's vault.

### The rest

| Decision | Why |
|---|---|
| **tvOS 18 and later** | Leaves out no Apple TV with an App Store: the 2015 HD and the first 4K stop at tvOS 26 ([MacRumors](https://www.macrumors.com/2026/09/14/tvos-27-drops-support-for-two-apple-tv-models/)). Apple gives no share per tvOS version; whoever has not updated since 2024 is left out |
| **UIKit for Home, grids, Live TV and the player; SwiftUI for forms and Settings** | Developers report lag with `.focused` in large lazy stacks on tvOS 18 and 26 ([1](https://developer.apple.com/forums/thread/785201), [2](https://developer.apple.com/forums/thread/764200)), and lazy stacks only [estimate](https://developer.apple.com/videos/play/wwdc2026/321/) positions, while our rows pin exactly. Collection views reuse cells for 10,000 channels and let us decide every focus move |
| **A Swift package without UI, Foundation only** | Every rule is tested without a simulator, on Linux too. Networking is a protocol the app fills in |
| **A plain Xcode project with synchronized folders** | It lists no source files, so it is not edited when files come and go. XcodeGen or Tuist would be one more tool |
| **Session in the Keychain, this device only** | Android keeps it in plain app storage; the Keychain costs nothing |
| **`NSAllowsArbitraryLoads`** | Servers are the viewer's own and often plain http, also by name from outside. `NSAllowsLocalNetworking` covers [IP addresses, `.local` and bare names](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking) only, and with both keys the wide one is ignored. App Review wants a [reason](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowsarbitraryloads): the server is chosen by the user |
| **Pictures** decoded to the size shown, off the main thread, 60 MB in memory, the rest on disk | An Apple TV HD has 2 GB; tvOS closes apps that take too much. The limit is a first guess, to be measured |
| **Top Shelf** (Continue Watching): the app writes a ready file into an App Group container, the extension only shows it | The token stays in the app's Keychain, and only the app renews it: a refresh token has one successor, so two that renew sign the viewer out. The price: what other devices watched shows only after the app has run |

### App Review

- 5.2.3: streaming apps have to show that they may use their sources; radio and IPTV apps are refused
  under it. We ship no server, no list and no content, and say so in the review notes.
- 2.1(a): Review needs a server to sign in to, with free films. A demo server is the owner's to provide.
- 5.1.1(v): accounts are made on the user's own server, not in the app.

([Guidelines](https://developer.apple.com/app-store/review/guidelines/).) TestFlight for one's own team
(up to 100 people) goes without a full review.

### References

Read for ideas and facts, no code taken: Swiftfin (MPL-2.0 as far as known, not checked), AetherEngine
(LGPL-3.0 with exception), MPVKit (LGPL-3.0), KSPlayer (GPL or paid).

## Milestones

| | What | Done when |
|---|---|---|
| **M0** | Core package, app shell, tests, project | Both compile; all tests pass on kiln's Mac |
| **M1** | Server, pairing, password; tabs and chips; Home with hero and rows | Paired on the simulator; Home has the rows of Android TV in the same order; focus comes back to its card |
| **M2** | Player on AVPlayer; movie page; a plain channel list | A film resumes where Android TV left it and the other way round. What the simulator can show (below) is written down for H.264 and HEVC, each in MP4, HLS with fMP4 and HLS with TS. A format it cannot open is named on screen and in the error |
| **M3** | Series page, next episode, subtitles, audio tracks | Every player row in parity.md is done |
| **M4** | Live TV with guide, Sports, Search, My List, categories, Settings, themes | parity.md has no "to do" left |
| **M5** | Speed, icon, TestFlight, App Store | On an Apple TV HD: no hitch over 5 ms/s while browsing Home, memory under 300 MB (both to be confirmed by a first measurement) |
| **M6** | Top Shelf | Continue Watching shows there and opens its title |
| **M7** | Second player | MKV and HEVC in TS play, with HDR and sound right |

### What the simulator shows, and what waits for an Apple TV

There is no Apple TV yet. In the simulator, with short clips made for it (invented, no provider):

- whether a stream opens at all, and with which error it does not;
- start, seek, resume, Next Episode, a new address after 401 or 403;
- subtitles and their timing, the list of audio tracks;
- focus: where it starts, moves and comes back to; Back at every level (`UITests/` walks through it);
- memory over a long browse: whether it settles, not how much an Apple TV has left.

The simulator decodes with the Mac's hardware, so "opens here" is no promise for an Apple TV. **Not
verified until there is one:** HDR and Dolby Vision, Dolby sound and what a receiver gets, frame rate
matching, HEVC and AV1 in the Apple TV's hardware, smoothness (M5's numbers), memory limits, the touch
surface of the remote. The app does not go to the App Store before these are checked.

### M6: what is open

Written ([parity.md](parity.md), "Top Shelf"). Only an Apple TV, signed with a team, shows:

- whether tvOS loads pictures from a plain http server for the shelf, as both Info.plists allow it. If not, the app has to
  put the pictures beside the file;
- that the shared container can be written (`Library/Caches`; tvOS allows nothing else there);
- that the shelf changes right after the app is left.

### M5: what is open

Done: icon, privacy manifest, release build for the device ([testflight.md](testflight.md) has the steps that need an account).
Possible savings, to be measured before they are built; the gains are guesses:

| What | Gain |
|---|---|
| Let go of the decoded pictures when the app is left, not only when memory is short | up to 60 MB while another app runs, so tvOS closes it less often |
| Stop loading a picture when its card has scrolled away; now it is loaded to its end for the disk | network and processor in fast scrolling through grids |
| Channels, groups, guide and sports fetched 3 s after every start (as on Android), also by who never opens them | 10 to 20 MB with 10,000 channels |
| Answers older than ten minutes stay in memory until 300 newer ones came | a few MB after long browsing |
| The line of a subtitle is looked up every 80 ms, also while paused | below 1 % of a core |
| `-Osize` in place of `-O` | 10 to 20 % of the program, perhaps slower |

## Risks

- **AVPlayer refuses streams of another provider.** Then M7 moves forward.
- **A provider with one connection:** AVPlayer opens several requests for an MP4. To be watched in M2.
- **Focus on tvOS** can fight the pinned rows; M1 tries that first.
- **App Review** refuses the app. TestFlight and own devices still work.
- **LGPL and the App Store:** to be read by the owner before M7.

## Server changes

None are needed for M0 to M3. Useful, not required: `container_extension` (or the content type) in
movie-link's answer, so that the right player is picked without a failed first try.

## What only the owner can do

**Decide**

| What | Before |
|---|---|
| Apple Developer account (decided 2026-12-22, still to be made) | TestFlight, App Store |
| The bundle id for good: `stream.portalcast.tv`, from our own domain portalcast.stream (chosen 2026-12-23; Android keeps `com.portalcast.tv`, a change there would be a new app to everybody who has it) | the first upload |
| A demo server with free films for App Review | the App Store |
| AetherEngine as second player (LGPL-3.0 with an App Store exception), for MKV and HEVC in TS | M7 |

**Get:** an Apple TV, best the oldest one supported. Without it everything below stays open, and the app does
not go to the App Store.

**Try on it**, as the simulator cannot show it:

1. Smoothness: Home up and down, 10,000 channels, a long season.
2. Swiping on the remote's surface, in lists and in the player; holding OK.
3. One film and one channel of each provider in use: does it start, seek, go on where another device left it?
4. A provider that allows one connection: does a film still play? AVPlayer asks for several parts at once.
5. HDR, Dolby sound through a receiver, and the TV changing its frame rate.
6. An hour of use: does tvOS close the app?

The app has no code of others in it, so there are no licences to show. AetherEngine would bring some.
