# Parity with the Android TV app

The Android TV app's code is the specification: this app looks, reads and behaves the same.
Lines are of `portalcast-tv-android` commit `1e0ed42`, under `app/src/main/java/com/portalcast/tv/`.
Where a doc and the code differ, the code counts.

State: **core** = the rule is in PortalCastCore, no screen uses it yet · **done** = built into a screen ·
**to do**. What tvOS does not allow is in the last section but one. What was seen running is in history.md.

## Start and sign-in

| Behaviour | Android | State |
|---|---|---|
| Which screen comes first: session → Home, server known → pairing, neither → server address; a session that ends later goes back to pairing by itself | ui/nav/AppNavHost.kt:55, 65 | done |
| Intro: logo 1.84 s with a tone, any key skips it, Home is built from 1.3 s | MainActivity.kt:24, 27, 52-90 | done; none with Reduce Motion |
| Server address: no scheme means http, slash at the end dropped; any HTTP answer to `provider-key` counts as reached; another server ends the session | data/net/DynamicBaseUrlInterceptor.kt `normalize`; data/repo/DefaultAuthRepository.kt `setServerUrl` | done |
| Server screen: focus in the field, Go connects, "Connecting…", its two error texts | ui/auth/ServerUrlScreen.kt:40-73; ServerUrlViewModel.kt:46 | done |
| Pairing: QR and code side by side, code in 72 sp monospace, asks every 4 s one at a time, stops when left and goes on with the same code | ui/auth/PairingScreen.kt:93-164; PairingViewModel.kt:46-108 | done |
| Pairing buttons: "Generate new code" (only after expired or failed, focused first), "Use email and password instead", "Change server" | ui/auth/PairingScreen.kt:174-200 | done |
| Back on pairing leaves the app; it does not go to the server form | ui/nav/AppNavHost.kt:107 | done |
| Password: focus in Email, Next goes down, Go signs in; never tried again by itself | ui/auth/PasswordLoginScreen.kt:42-93; LoginViewModel.kt:36-58 | done |
| After "Wrong email or password": "No password? Sign in with the code and your phone.", the code by Back or right below Sign in; focus stays where it was | ui/auth/LoginViewModel.kt `hint`; PasswordLoginScreen.kt (7920dc2) | done |
| A focused text field does not open the keyboard; OK does | ui/components/TvTextField.kt:75-141 | done (tvOS does this itself) |
| Token renewed 5 min before its end and once after a 401, one request for all callers; a refused one signs out | data/net/AuthInterceptor.kt; TokenRefresher.kt; TokenAuthenticator.kt | done (nothing of it is on screen) |
| Sign-out tells the server, then clears; the saved Home and pages go too | data/repo/DefaultAuthRepository.kt `logout`; di/AppContainer.kt:71 | done |

## Tabs, chips, Back

| Behaviour | Android | State |
|---|---|---|
| Tabs in order: Home, Live TV, Sports, Search, My List; the logo before them, a Settings icon at the right | ui/home/HomeScreen.kt:101, 332-352 | done |
| Resting on a tab for 350 ms opens it, OK at once; the last one is remembered on the device | ui/home/HomeScreen.kt:91, 242-260 | done |
| Resting on Home while Movies, Series or Cast is open does nothing: they are Home's | ui/home/HomeScreen.kt:259 | done |
| Current tab in `text` with a 2 dp `primary` line, others `textMuted`; focused: white 12 %, ring 2 dp, 1.04 | ui/home/HomeScreen.kt:485-512 | done |
| Focus at start is on the current tab; Up from the content always lands on the current tab | ui/home/HomeScreen.kt:219-222, 325, 390 | done |
| Left at the first tab, Right at Settings, Up on the tabs, and Left, Right, Down at the content's edges do nothing | ui/home/HomeScreen.kt:303-305, 391 | done (nothing is there to take the focus) |
| Chips Movies · Series: both on at Home; one narrows to it; the next press on either brings both back; the chip keeps focus | ui/home/HomeScreen.kt:115-123, 358-373 | done |
| Back from content → tabs → Home → notice "Press Back again to exit" → out within 2 s | ui/home/HomeScreen.kt:266-284 | done (no program can close itself: the second Back is passed to tvOS) |
| Back in Cast goes to the page it was opened from; in a category browse to that page's rows | ui/home/HomeScreen.kt:410, 428, 435 | done |
| Coming back from a title, a person or the player puts focus on the card it was opened from | ui/home/HomeScreen.kt:207-224; ui/discover/DiscoverScreen.kt:424-433 | done for Home; the player and category pages with their steps |
| Three seconds after start: channels, groups, guide and sports are fetched ahead | ui/nav/AppNavHost.kt:89-99 | done, one after another; not once the app is left |
| "IPTV is offline · your library still plays", IPTV cards at 35 %; read from `X-IPTV`, asked for after 5 quiet minutes | ui/components/IptvStatus.kt:49-89 | done |
| A title's page grows out of its card (380 ms) and back into it (260 ms) | ui/nav/TitleTransitions.kt:23-50 | done; with Reduce Motion it only fades |

## Home, Movies, Series

| Behaviour | Android | State |
|---|---|---|
| Order: Continue Watching, the server's rows, What's new, genres; Cast after the second row | ui/discover/DiscoverViewModel.kt:247-268, 208; DiscoverScreen.kt:474-498 | done |
| A title shows once on the page, and not when it is in Continue Watching | ui/discover/DiscoverViewModel.kt:255, 278-286 | done |
| Genres: the viewer's own first, then by size, 10 at most, no "Uncategorized"; two rows load at a time, when they come near | ui/discover/DiscoverViewModel.kt:300, 458, 472-480 | done |
| Older server without `/home`: "Because you watched X" or "Recommended for you" | ui/discover/DiscoverViewModel.kt:260-263 | done |
| Hero 42 % of the height: title (32 sp bold, 1 line), meta line, 3 lines of overview; follows focus at once, its picture after 400 ms | ui/discover/DiscoverScreen.kt:110; DiscoverHero.kt:55, 104-221 | done |
| Hero until something is focused: what was watched last, with bar and "S1·Pilot · 23 min left" | ui/discover/DiscoverScreen.kt:221-228; DiscoverHero.kt:194-208 | done |
| The focused row moves to the top; Left and Right never move the page; a held Down moves a row per 120 ms | ui/components/Scrolling.kt:78-120 | done, except the 120 ms (tvOS sets its own pace) |
| Poster width from the free height, 96 to 150 dp (118.9 on a TV); ring 3 dp, 1.08, radius 14 | ui/discover/DiscoverScreen.kt:118; DiscoverCards.kt:219, 268-272 | done |
| On a poster: channel logo top left; "Local" or else "★ 8.4" top right; the title under it, brighter with focus | ui/discover/DiscoverCards.kt:299-333 | done |
| Hero: the channel's logo (26 dp) before the facts when the title has a network | ui/discover/DiscoverHero.kt:174-181 | done |
| Continue Watching card: 300 dp wide 16:9, backdrop, bar, title, detail; ring 3 dp, 1.05 | ui/discover/DiscoverCards.kt:94, 116-188 | done |
| "See all" as last card from 8 titles on; opens a grid, Back returns to that card | ui/discover/DiscoverScreen.kt:655, 665, 742-761 | done |
| Next page 8 cards before the end; the next row's first 8 posters are fetched ahead | ui/discover/DiscoverScreen.kt:104; DiscoverCards.kt:192 | done (the rows around the one in use load their pictures) |
| Cast row: 20 faces, none below 4 people, 104 dp round, "See all" | ui/people/PeopleRow.kt:47-86 | done |
| Cast page: 7 columns, a chip per role, 60 a page; Movies and Series chips lead Home. A person: photo, facts, 6 lines of biography and Read more, their titles in 4 columns with the role | ui/people/PeopleScreen.kt; ui/person/PersonScreen.kt | done |
| OK on a card: versions first ("Available in N versions. Pick one:"), then looked up in its category, then in all; "Opening…" | ui/discover/DiscoverViewModel.kt:419-447; DiscoverCards.kt:369-518 | done |
| OK on Continue Watching opens the title's page, not the player | ui/discover/DiscoverViewModel.kt:450 | done |
| Hold OK: title menu, with "Remove from Continue Watching" there | ui/components/TitleMenu.kt:145-157 | done |
| Not interested titles are left out of every row and grid | ui/discover/DiscoverScreen.kt:638, 801 | done |
| Filters: side panel 460 dp from the right; picks apply at once; a genre cycles required, left out, off; carried between sections with other genre names | ui/discover/DiscoverFilters.kt; SharedFilter.kt:26-54; ui/components/SidePanel.kt | done |
| The last Home is shown at once at start, then renewed | ui/discover/HomeSnapshot.kt; DiscoverViewModel.kt:184-193 | done |
| Empty and error texts | ui/discover/DiscoverViewModel.kt:462, 463 | done |

## Title pages

| Behaviour | Android | State |
|---|---|---|
| Movie: poster 240 dp, logo or title, meta line, facts, 3 lines of overview with credits (OK opens all of it) | ui/movies/MovieDetailScreen.kt:107-235 | done |
| Movie buttons: "Resume from 12:34" and "Play from start", else "Play"; then "+ My List" / "✓ In My List"; focus on the first one | ui/movies/MovieDetailScreen.kt:131-157; ui/discover/TitleExtras.kt:95 | done |
| The movie's file is always looked up before playing | ui/movies/MovieDetailViewModel.kt:62-89, 104-130 | done |
| Cast & crew row (20 cast, creators, directors, 4 writers), then More Like This | ui/components/PeopleRow.kt:53; ui/movies/MovieDetailScreen.kt:168-172 | done |
| Series: the show left (380 dp), season tabs and episodes right; focus on the episode being watched, else Resume, else the first | ui/series/SeriesDetailScreen.kt:140-159, 187-350 | done |
| Seasons ascending, "Specials" for 0; the season being watched is chosen unless the viewer picked one | ui/series/EpisodeInfo.kt:113-127; SeriesDetailViewModel.kt:84-91, 166-174 | done |
| Episodes: loaded up to 15 pages of 14, always in episode order | ui/series/SeriesDetailViewModel.kt:209-215 (15 since 2026-12-22) | done |
| Episode number, title and air date read from the name | ui/series/EpisodeInfo.kt:48-100 | done |
| Episode row: "▶ Continue watching", date, runtime, "Watched" from 90 % | ui/series/SeriesDetailScreen.kt:548-553 | done |
| "Resume S1E3 · 12:34" | ui/series/SeriesProgress.kt:48-60 | done |
| Nothing to go on with after a finished episode: "You've watched every episode." or "Couldn't find the next episode. Try again later." where Resume would be | ui/series/SeriesDetailViewModel.kt nextNotice; ui/Copy.kt Continue | done |
| Series: Cast & crew over the page, My List, and More Like This under it, opened by its button | ui/series/SeriesDetailScreen.kt; ui/components/PeopleRow.kt:139-166 | done |
| After a finished episode the page looks up the next one and goes on to its season; the next one starts from its own file | ui/series/SeriesDetailViewModel.kt lookUpNext, resumeContinue | done |

## Player

| Behaviour | Android | State |
|---|---|---|
| OK and Play/Pause pause and play, with a large icon that fades in 650 ms | ui/player/PlayerScreen.kt:237, 343-363 | done |
| Left and Right: 10 s a press; held, the bar moves without seeking (30x, then up to the whole title in 10 s) and seeks once when let go | ui/player/PlayerScreen.kt:244-245; PlayerViewModel.kt:684-727, 996-1011 | done |
| Movie, Up: the button row, focus on play/pause; Down: the bar; Down or Back from the row returns to the bar | ui/player/PlayerScreen.kt:248-258; PlayerControls.kt:100-108 | done |
| Buttons in order: play/pause, back 10 s, forward 10 s, next episode, subtitles, audio; the name above the focused one | ui/player/PlayerControls.kt:112-128 | done |
| The overlay hides after 4 s, the button row after 6 s without a key; both stay while paused | ui/player/PlayerViewModel.kt:1012, 765-771; PlayerScreen.kt:369, 177-183 | done |
| Live TV: Down is the next channel, Up the one before, round at the ends; tunes 800 ms after the last press; banner top left with "Switching…", now and next | ui/player/PlayerScreen.kt:248-252, 366, 509-544; PlayerViewModel.kt:730-751, 1018 | done |
| Back saves the position and leaves; with the buttons or a panel open it closes those first | ui/player/PlayerScreen.kt:153-165 | done |
| Position saved every 30 s, on pause and on leaving; not below 2 s, not after 90 %, not when moved less than 5 s | playback/DefaultProgressReporter.kt:48-88, 203-213 | done |
| Watched at 90 % or at the end | playback/DefaultProgressReporter.kt:90-97, 183; ui/player/PlayerViewModel.kt:848 | done |
| What a finished episode writes, how rows are read, sent and kept until stored: one rule for all apps | data/repo/ShowProgress.kt; playback/NextEpisode.kt, ProgressOutbox.kt, DefaultProgressReporter.kt; docs/api-contract.md 6.2 (8b13b48) | done |
| Resume above 2 s, an episode only from its own row | playback/DefaultProgressReporter.kt:102-109 | done |
| Next Episode for the last 5 % (30 to 90 s); it never takes focus by itself, Down picks it; plays by itself only at the end | ui/player/PlayerViewModel.kt:843, 854-863, 1024; PlayerScreen.kt:201, 254, 547-577 | done |
| End of a movie or the last episode closes the player; a live stream that ends is opened again, "The channel stopped. Trying again…" (next row) | ui/player/PlayerViewModel.kt `onEnded`; playback/StreamTries.kt | done |
| 401/403: a new address once, and again after a minute of playing, from the same spot, paused if it was. Whatever else fails or ends is opened again after 0, 1, 2, 5, 10, 20, 20 s, about a minute in all, before the first picture 0, 1, 2, 5, 10 s (404: 4 tries), then the panel; anew after a minute of playing. A film that gets further each time goes on. Seeks and the Play/Pause key count meanwhile (films); OK tries at once. What cannot be opened or decoded is said at once | shared-cases/stream-tries.json; playback/StreamTries.kt; ui/player/PlayerViewModel.kt `handleError`, `openAgain`; playback/PlayerFactory.kt `PortalcastLoadErrorPolicy` | done; here also after 30 s in which nothing more was loaded (45 s for the opening), as Apple's player waits without end |
| Try again before anything played starts where it was asked to | ui/player/PlayerViewModel.kt `retry`, `startMs` | done |
| A channel plays from the newest list, whichever page it is picked on | data/repo/DefaultLiveRepository.kt `newest`; playback/DefaultStreamResolver.kt | done |
| Error panel "Playback problem", Try again (focused) and Back; the texts per answer | ui/player/PlayerScreen.kt:580-599; PlayerViewModel.kt:917-933 | done |
| Leaving the app pauses a movie and stops Live TV; coming back plays on, from a new address after 30 s | ui/player/PlayerViewModel.kt:649-681, 960 | done |
| Times "1:02:03", "-41:10  ·  1:51:10", and "1:10:00  ·  +0:30" over the handle | ui/player/PlayerScreen.kt:447-455, 601 | done |
| Picture facts "1080p · 23.976 fps · H.264 · 1920×1080", told to the server once per title | ui/player/PlayerViewModel.kt:546-567; VideoStats.kt | done |
| Subtitles: built in, beside the file, online; best match, timing ±0.25 s kept per title, drawn by the app | ui/player/SubtitlePanel.kt; PlayerViewModel.kt:163-537; playback/SubtitleCues.kt | done |
| Audio tracks: "English  ·  5.1  ·  Dolby Digital" | ui/player/PlayerViewModel.kt:239-269 | done; channels only for a file, a stream does not say them |

## Live TV, Sports, Search, My List, Settings

| Behaviour | Android | State |
|---|---|---|
| Live TV: groups (Recent, Favourites, All, the server's), channels by number, details 300 dp; group and channel of last time | ui/live/LiveScreen.kt:133-214; LiveFilter.kt; LiveViewModel.kt:88-107 | done |
| Live TV shown again takes over what changed; a list older than 10 min is checked with the server; what cannot be read leaves what is shown | ui/live/LiveViewModel.kt `refresh`, `load`; data/repo/SessionCache.kt `checkAfterMs` | done |
| Row 72 dp: number, logo, name, heart, now with bar, "Next 15:00 · News"; clock every 30 s, guide every 30 min | ui/live/ChannelRow.kt:77-179; LiveScreen.kt:52-53 | done |
| Hold OK: favourite, shown at once and taken back when the server says no | ui/live/ChannelRow.kt:100; LiveViewModel.kt:148-160 | done |
| Sports: 30 days by day, live first, a chip per sport, "Find channel" searches Live TV, own choice of up to 20 leagues | ui/sports/SportsScreen.kt:188-300, 390-467; SportsLayout.kt | done; the last schedule is kept while the app runs, not over a restart |
| Sports shows its last schedule at once, also after a restart; one that is still loading is not kept | data/repo/DefaultLiveRepository.kt `sports`, `lastSports` | done |
| Search: from 2 letters, 400 ms after typing; All, Movies, Series, Cast, Live TV; people first when one is named; 60 channels; 6 recent | ui/search/SearchViewModel.kt:126-146, 294-357; SearchScreen.kt:154-196 | done. One version picker everywhere, as on Android since 724a725 |
| My List: My List, Watched, Not interested, Favourite channels; 6 columns; undo in the title menu | ui/mylist/MyListScreen.kt:70, 143-242 | done |
| Categories and My library: list left, 5 columns, 14 a page, Latest or A–Z; no title menu | ui/movies/CatalogScreen.kt; CatalogViewModel.kt; MoviesScreen.kt:22 | done |
| Settings: server, account, theme, direct live streams, player, subtitle accounts, sign out, version | ui/settings/SettingsScreen.kt:73-221 | done, without the player (3. below) |
| Themes Classic, Minimal, Console, kept with the account: colours; Minimal and Console also their own tabs, hero, posters, Continue Watching (a poster, the time left on its own line), headings, chips and sports schedule. Looks only: same focus order, Back and labels. Classic is as before | ui/theme/Theme.kt, Style.kt (of `001f9e8`); ThemeSync.kt | done; `ThemeStyle`. Posters are drawn one way, with Android's `poster` values; "More Like This" takes only the corners; grid captions are not semibold with focus |
| Answers kept 10 min per viewer; a 1-year address per catalog version | data/repo/KeyedSessionCache.kt (10 since 2026-12-22); data/net/AnswerVersions.kt | done (nothing of it is on screen) |

## Not possible, or different, on tvOS

1. **Leaving the app.** An app cannot close itself, and Apple's guidelines want Back at the top level
   to go to the Home Screen ([HIG, Remotes](https://developer.apple.com/design/human-interface-guidelines/remotes)).
   The notice stays and the second Back within 2 s is passed to the system. If App Review objects,
   Back on the tabs leaves at once.
2. **Keys the Siri Remote lacks:** Menu, Info, Captions, Stop, channel up/down. Menu's favourite toggle
   and Info's overlay toggle go; holding OK already does the first. The hint of Live TV is alike; only the empty
   Favourites text differs, as Android's also names the Menu key ("(or press Menu)"). Remotes that have page up/down
   keys can change channels.
3. **Another player app** (Settings › Player). tvOS has no list of installed players, no chooser and
   no way back with a position. The setting is left out.
4. **DTS and TrueHD** pass to a receiver only through a second player that decodes them (plan.md).
5. **What is kept on disk.** tvOS may empty an app's caches; the saved Home and Sports can be gone at a start.
6. **A format Apple's player cannot open** is named plainly ("This Apple TV app can't play this file format
   yet (MKV).") and logged; Android plays it.
7. **Distance from the left and right edge** is at least Apple's safe area, 40 dp. Android starts Live TV's groups at
   20, the categories at 24, a category's titles at 16 when the list is away, and ends some pages at 24 or 32.
8. **Text fields** with focus are tvOS's white shape, with dark words; Android draws a ring.
9. **Swipes.** The Siri Remote's surface swipes; in the player, swipes up and down open and close the
   button row of a movie. They do not change channels: a thumb resting on the remote would.

## Top Shelf

tvOS only; Android has no counterpart.

| Behaviour | Where | State |
|---|---|---|
| Continue Watching as on Home, newest first, at most 10, with backdrop (else poster) and bar; no hidden titles | PortalCastCore `TopShelfRules`; TopShelf/ContentProvider.swift | done |
| Written 10 s after a start, after a change in the title menu and when the app is left; not when the server or the hidden titles cannot be read | App/TopShelfUpdater.swift | done |
| Signing out, another viewer or server empties it at once, also when the session ended before this start; a file that cannot be deleted is not shown, as its owner is not who is signed in | `TopShelfKeeper`, `TopShelfFile` | done |
| OK opens the title's page, Play also plays on from where the viewer stopped; both in place of what is open, and without the intro at a start | App/RootViewController.swift, App/Shell/ShellViewController.swift `open` | done |
| Signed out: the sign-in, then Home. A title that is gone: Home, with "This title is no longer there." for 4 s | the same | done |
| Only `portalcast://open` or `play`, `/movie/` or `/series/`, and a plain id are taken | PortalCastShelf `TitleAddress` | done |
| Picture addresses do not expire. One that no longer answers (another server secret, a replaced picture) leaves the card with its title until the file is written again | the server's `portalAssets.ts`, `art.ts` | as it is |
| Nothing to show, or no shared container: the app's own Top Shelf picture | TopShelf/ContentProvider.swift | done |

## Found on the way

For the Android and web side; nothing here was chosen. Settled 2026-12-22 and taken over here: direct live
streams ask for `proxy=0`, movie-link's `series` is left out when no number is known, a rating is the
server's own text, "S1·Pilot · 23 min left" everywhere. What follows a finished episode, also past the end of what is loaded, is one
shared rule (shared-cases/finished-episode.json).

- **Sports.** Web puts live games in a section of their own (sportsLayout.ts `splitLiveSchedule`);
  Android first within their day.
- **Season number.** Android also reads `number` (EpisodeInfo.kt:115); the web does not.
- **Cast shown on a title.** Android 20, web 16 (MediaInfoHeader.tsx).
- **Design system doc against Android's code:** poster focus 1.06 and ring 2 (code 1.08 and 3), radius
  8 (14), hero 56 % and 560 wide (42 %, 620), chips Movies · Series · Cast (Cast is a row), side
  filters "along the left edge" (right), detail buttons "Resume S1E3" and Trailer on a movie (code
  "Resume from 12:34", no trailer).
- **Comments in the Kotlin code:** PlayerScreen.kt:72 (±30 s held), PlayerViewModel.kt:55 (≤ 5 min) and
  :729 (2 s) describe older values.
