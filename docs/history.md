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

## 2026-12-22: Home

- Tabs, chips, hero, rows, Cast row, "See all" grid, version picker, Back, the account's look. Title,
  person and Cast pages, Live TV, Sports, Search and My List are placeholders; Settings only signs out.
- Rows do not scroll by themselves. The one in use is moved to the top, and strips lead the focus to
  the next row, which lies outside what is seen. Whether tvOS follows them is the first thing to try.
- Pictures are loaded for the row in use and two on either side, and let go of elsewhere.
- Tests: order and uniqueness of rows, two fetches at a time, an older and an unreachable server, a card
  that cannot be opened, and the page drawn with the focus on Home's tab. Pictures of the screens go to
  the test result and to `target/screens/`.
- **Not compiled, no test has run.**

## 2026-12-22: focus tests

- `UITests/`: the remote goes down through every row of Home and up again, sideways and back, into a
  title, a version picker and "See all" and out again, over the chips, and out with Back. The app answers
  itself then (`-canned-answers`, debug builds only). A failure names what has the focus instead and keeps
  a picture.
- An unsupported format is shown and logged only; there is no server route to count it (the lead's call).
- **Not compiled, no test has run.**

## 2026-12-22: first results from kiln

- Job 1886 (`01cebe2`): all of PortalCastCore's tests pass.
- Job 1887: the app stopped at one name, `tab`, which UIViewController has of its own since tvOS 18. The
  members of all UIKit subclasses were compared with Apple's lists; there is no other clash.
- `target/` stays between jobs, so each test run removes the pictures of the last one. A job that stops
  at the build still lists the old ones.

- Job 1908 (`c988a25`): the app and all tests compile; 17 app tests and 6 of 7 focus tests pass.
- The seventh found a real mistake, before it opened any title: when the server's rows came before Continue
  Watching, Home kept the row that had been first at the top, and opened scrolled past Continue Watching.
  A row now counts as in use only once the viewer has been in the rows; a test makes that order happen.
- Found while reading: pictures did not come back after a title was closed, as the page has no window yet
  in `viewWillAppear`; and lists were up to half a point lower than their cards (a UIKit warning in the log).
- No picture reached kiln, and the tests hid why. A picture that cannot be written now fails its test
  with the reason, and the folder's content is printed.

## 2026-12-22: the player

- AVPlayer behind `PlayerEngine`, the model apart from it with a fake engine in its tests: resume, a new
  address after 401 or 403, retries, formats it cannot open, channels, Next Episode, holding a key.
- Two tests make small films on the spot (H.264 and HEVC in MP4) and play them with the real engine: open,
  start at a place, facts of the picture, seek, end; and a file that is no film.
- Not there yet: subtitles and audio tracks, now and next in the banner, HLS clips for the tests.
- **Not compiled, no test has run.**

## 2026-12-22: the movie page, a plain channel list, faster tests

- kiln job 1923 (tvos, 8f17e2f), as the lead reports it: build, app tests and focus tests pass; build 203 s,
  tests 180 s.
- The movie page in SwiftUI: file always looked up, Resume / Play from start, My List, the text in full,
  Cast & crew, More Like This. Opening a card is `TitleOpener` now, shared by Home and this page.
- Live TV lists every channel and plays it; groups, guide and favourites are M4.
- kiln builds once (`build-for-testing`, then `test-without-building`), and a focus test that walked back to
  where it began leaves the app running for the next one. The gain is not measured yet.
- The tests' pictures go to `screens/`: in kiln's `outputs` a leading `target/` means its cargo folder, which is
  why none arrived.
- Open from M2: resuming between Android TV and here on a real server, and HLS clips (fMP4 and TS) in the tests.
- **This and the player before it are not compiled yet.**

## 2026-12-22: the player closed the app

- kiln job 1937 (core) passes at 65c73d2; 1938 (tvos) compiles and fails one test, "Focus is on nothing". The
  test's own picture shows the Apple TV's Home Screen: the app was gone, the focus was not the problem.
- Likely cause, by reading: `UIWindow.avDisplayManager` comes from AVKit, of which nothing else is used, so
  AVKit was not loaded and the call had no receiver. Only a player in a window gets there; no app test had one.
  AVKit is linked by name now and the engine asks before it calls. App tests put the real engine in a window
  and print whether the window has it, so the next log says whether this was it.
- A focus test says "the app is gone" now when it is.
- Home against Android's code: logo and chips are as in the code (docs/screenshots/home.jpg is older). The hero's
  text was about 12 dp too short, as labels have lower lines than Android's: `LineLabel` has the design's.
- The tests' titles have drawn pictures, ratings and long names (`DrawnPictures`).

## 2026-12-22: the series page

- The show left (SwiftUI), its seasons and episodes right (UIKit: the row in use stays on top and opens, which a
  SwiftUI list does not allow), More Like This under both.
- What both title pages share is in `TitleExtras` and `TitleParts` now.
- Left out on purpose: what follows a finished episode. That rule is still being reviewed for all apps.
- Focus waits for the account's progress before it settles; Android settles on the first episode when progress is
  slower than the episodes. A difference to be told to the lead.
- **Not compiled yet.**

## 2026-12-22: subtitles and audio tracks

- The panel at the right (`SidePanel`, for Filters later): off, files beside the video, built-in tracks, Best
  match, online search, language, timing. The app draws online ones and files itself; built-in ones are Apple's.
- `SubtitlesModel` apart from the player; its tests load, fail, remember, shift and report with a made-up server.
- Not tested with real tracks: the films the tests make have neither built-in subtitles nor sound.
- **Not compiled yet.**

## 2026-12-22: Live TV with guide

- kiln job 1953 (tvos, 98ad548), as the lead reports it, passes whole: AVKit was why the player closed the app.
- Groups, channels with now and next, the channel in use at the right, favourites by holding OK, the account's
  last channel and group; now and next in the player's banner too.
- The account's channel lists are only changed after they were read: a list is replaced whole, so a failed read
  must not end in a list of one. Android sends that list (DefaultLiveRepository.kt recordRecent); told to the lead.
- 10,000 channels: rows of one height placed by hand, logos only for rows that stay 120 ms, the guide read with
  Foundation's plain JSON reader. Two tests measure and print it: reading a guide of that size, and scrolling
  the list. **No numbers yet: not compiled.**
- A subtitle file beside the video keeps its check mark when the panel opens again (the lead's decision; Android
  is to follow).
- Focus waiting for the account's progress on a series stays (the lead's decision; Android is to follow).

## 2026-12-22: the finished-episode rule, for all apps

- From portalcast-tv-android 8b13b48: `ShowProgress` (reading), `NextEpisode` (what follows), `ProgressOutbox` (one
  at a time, tried until stored, kept over a restart), `WatchReporter` (writing). Its finished-episode.json runs
  here unchanged: 89 scenarios, on time that the test lets pass.
- Unsent rows are in the app's settings, not in a file: tvOS clears an app's files when it needs room.
- The server's time comes from the `Date` of `/api/user/` answers only; others can come from the disk.
- The player no longer waits for a finished episode to be stored before it goes on, as on Android.
- `next` as a label's name stopped tvos 1983. The name check had listed it and the line was filtered out as noise;
  it is stricter now and prints only what clashes.
- **Not compiled, no scenario has run yet.**

## 2026-12-22: focus after a series' page

- kiln job 1994 (tvos, 70d148f), as the lead reports it: all 44 app tests and 9 of 10 focus tests pass. 10,000
  channels: loaded in 0.168 s; a row 0.66 ms on average, 0.96 ms (95 %), 3.5 ms at worst; a jump of 97 rows 3.0 ms
  (median), 4.3 ms at worst; 14 cells made, 6 on screen. In the simulator, on a Mac.
- After closing a series nothing had focus. Home was whole in the test's picture, so its row was not the reason.
  Likely, not proven: the episodes' table updated its heights as it lost focus, and a table takes focus back
  during an update, here on a page that was leaving. It is left alone now when the page goes.
- The shell brings focus back when a page left none, and says so; the focus test fails on that, so it hides nothing.
- An episode without date, length or mark had an empty line under its title.

## 2026-12-22: the scenarios' first run

- kiln job 1999 (core, 0d73d3a): compiles; of 89 scenarios only those differ in which the app is opened again. The
  test's app never told the outbox whose rows it holds, as the real one does at its start, so nothing was kept.
  The runner opens its apps like the real one now. "Signed out: it goes" had passed only because of this.
- A guide of 7.4 MB with 10,000 channels is read in 1.37 s, in a debug build on a Mac.

## 2026-12-22: Search

- The field, a filter with its counts, the recent ones, and the results: under "All" a row of each kind, else a
  grid or a list. One collection view, its cells those of Home and Live TV.
- As Android since today: changes of the account's lists go one after the other, and a provider that is not known
  leaves the maps per provider alone.
- **Not compiled yet.**

## 2026-12-22: My List and the title menu

- Four sections; a title's menu (hold OK) on Home, in "See all", Search and My List: My List, watched, not interested,
  and off Continue Watching. After a change Home and My List read again.
- A favourite is set to what the viewer chose, not turned over, as on Android since today.
- **Not compiled yet.**

## 2026-12-22: Settings

- Server, account, theme, direct live streams, subtitle accounts, sign out, version. Not the choice of a player:
  tvOS cannot hand a stream to another app.
- A theme shows at once; the pages under Settings are made anew when it closes.
- plan.md says in one place what waits for the owner: to decide, to get, to try.
- **Not compiled yet.**

## 2026-12-22: focus after a series' page, second attempt

- kiln job 2016 (tvos, 78fb5b6): focus still had to be brought back after a series, so the table was not the
  reason, or not the only one. A film from the same row comes back by itself.
- What only the series page has: focus guides that are aimed anew as focus moves. As focus leaves the page they
  were switched on again, leading into it. A closing page switches them off now and takes no focus. Not proven.
- Should this not settle it, bringing focus back stays, as a known deviation (the lead's decision).

## 2026-12-22: Sports

- kiln job 2022 (core, d9ff1a6), as the lead reports it, passes whole: all 89 scenarios.
- Games by the viewer's day, a chip per sport, the game's channels or a search among Live TV, and the choice of
  leagues. Rows of one height on the list Live TV was measured with.
- **Not compiled yet.**

## 2026-12-22: the same words as web and Android

- From portalcast-tv-android f2d54ac: PortalCast's name in the sign-in texts, what a series says when there is no
  episode to go on with, one version picker.
- With them: focus on a series waits 3 s at most for the account's progress; a star's answer does not take back
  one that was set after it; a subtitle file is told by its address, not its label.
- **Not compiled yet.**

## 2026-12-22: a page that comes while the last one is put in

- kiln job 2028 (tvos, e15cf4f): My List and the title menu pass. Search ended the app: a card coming on screen
  asked for the next page, the model changed at once, and a list was changed while UIKit was still changing it.
  Home's rows could do the same with a real server. All five lists of cards have one source now, `ListSource`,
  where the newest change waits; a test asks for pages from within the change.
- Down from the search field went to the filter under its middle, Live TV, and not to the one in use.
- Key paths into tuples do compile with this Swift; the change made for that was not needed.

## 2026-12-22: people

- The Cast page and a person's page; the stand-ins for pages to come are gone.
- **Not compiled yet.**

## 2026-12-22: categories

- The provider's categories and My library: the list at the left makes room once a title has focus, five columns,
  14 a page, Latest or A-Z. Reached from Filters, which comes next. **Not compiled yet.**

## 2026-12-22: Filters

- The panel with its kinds, their values and the sources; the titles that pass, over the rows. Set on one of Home,
  Movies and Series, they hold on all three.
- Found on the way, by reading: Up from the first titles of "See all" was led back to them, so the chips could not be
  reached, and the hero's picture went back to the first row's when more of them came. **Not compiled yet.**
- Cast and the categories open before their list is there. Focus goes into the list once it is, as on Android; until
  then it stayed where it had fallen, on a chip or the tabs.

## 2026-12-22: the channel in the hero

- Its logo, or its name, before the facts; one view for the hero and the posters, which had their own.
  **Not compiled yet.**

## 2026-12-22: Settings from the last tab, and focus after a series page

- kiln job 2043 (tvos, d0a1827): Sports passes. Right from My List did not reach Settings. The picture shows both in one
  row at one height, with a wide gap between them; a guide fills it now, both ways. That the gap is the cause is not
  proven until the test passes.
- The second try for the series page (525e1c5) did not help: focus is still gone when it closes. The tabs keep bringing
  it back, and the test only tells of it (parity.md).
- Home's Filters button lies as far from its chips as Settings from the tabs: the same guide.

## 2026-12-22: the last Home at start

- Home, Movies and Series keep their last rows and Continue Watching in a file each, in Caches (tvOS lets an app keep
  nothing larger elsewhere), and show them until the new ones are there. Written only when something changed. Signing out
  deletes them, and a file of another viewer or server is not used. **Not compiled yet.**

## 2026-12-22: the line over filtered titles

- Every kind that is set, by name, as on the web and Android (shared cases filter-line.json). Android had left out mood,
  channel and rating and shown "hi" for Hindi, and so had this app. **Not compiled yet.**

## 2026-12-22: Live TV and Sports fetched ahead

- Three seconds after Home: channels, groups, guide, Sports, one after another and with low priority (Android asks for all
  at once). Leaving the app ends it. Sports is shown as it was last while the new answer is on its way.
  **Not compiled yet.**

## 2026-12-22: a title grows out of its card

- 380 ms open, 260 ms closed, the curves of the web and Android apps; only size and opacity move. The card is the one with
  focus when the page opens. With Reduce Motion tvOS changes the page its own way. To watch in the next run: whether focus
  comes back as before when a page closes, as the closing is another one now. **Not compiled yet.**

## 2026-12-22: the intro

- The same logo, times and tone as on Android and the web, moved by Core Animation. The app is built once the logo is
  still (1.3 s); any key skips the rest. The tone is the project's own (portalcast-tv-android tools/gen_intro_tone.py).
  With Reduce Motion the app opens at once. **Not compiled yet.**

## 2026-12-22: start and memory, measured

- Two lines in every tvos job's log, found by "MEASURED": the start to Home's rows with canned answers (from the process's
  start, without the intro, three times) with the memory after it, and Live TV with 10,000 channels: time to open and
  memory. A debug build in the simulator: good for comparing builds, not for what an Apple TV does. No limits are set, as
  no numbers are there yet. **Not compiled yet.**

## 2026-12-22: no password?

- After a refused email sign-in the page says that the code works without one, and focus is on Sign in, right above the
  code's button. Not for other errors. **Not compiled yet.**

## 2026-12-22: IPTV is offline

- The banner under the tabs and the provider's posters at 35 %, as the server's answers say (`X-IPTV`). The server is asked
  only after five quiet minutes with the tabs on screen. **Not compiled yet.**
- "No password?" as Android has it since 7920dc2: smaller, close under the error, and focus is not moved for it.
  **Not compiled yet.**

## 2026-12-22: what kiln 2090 (tvos, 12fdfa8) showed

- 71 app tests and 18 focus tests, two failures each. Search and the way to Settings are right now. Closing the series page
  still leaves focus nowhere for a moment (printed as KNOWN).
- Categories never came: the server answers with an envelope, and a bare list was expected.
- Focus did not come back to Settings: its button was switched off while its page was open.
- In the pictures: Cast, My List, Search, Sports, the person page and categories lay 80 points too far right and ran over the
  right edge, as the layout added tvOS's safe area to the page's own distance; a test looks at the cards' places now. The
  first row of Filters was cut off at its top with focus. Beside Android's code: distances of Cast and My List, two lines
  for titles in My List and on a person's page, and Cast's count right after its chips. **Not compiled yet.**

## 2026-12-22: builds stay warm

- What is built goes to `$CARGO_TARGET_DIR` (2ea1105, kiln.toml), the only folder kiln keeps between jobs. The earlier entry
  that `target/` stays between jobs was wrong: kiln 2090 built everything again, 220 s. Expected is under a minute after a
  change; not measured yet.

## 2026-12-22: public

- The repo is on GitHub, with a README, the Android repo's licence (MIT) and logo. All commits up to 7d05348 were searched for
  private details (gitleaks, addresses, names, devices): none.

## 2026-12-22: the last two focus tests, and faster ones

- kiln 2143 (tvos, 7d05348): 79 app tests and core pass, 17 of 19 focus tests. Cast, My List and Filters look right now.
- Back from the categories was on Filters by chance; it is meant now. After another theme focus was on the tab in place of
  the Settings button; it is on the button now. The button for the order of categories was stretched over the header.
- First numbers (debug, simulator): start to Home 1.03 to 1.09 s and 33.5 MB; Live TV with 10,000 channels open after
  0.15 s, 81.6 MB, 25.2 MB of them for it.
- The focus tests took 388 s: 161 checks that each waited a second before the first look, 270 presses with 0.3 s after
  each, 12 starts with the intro. They look twenty times a second now, press as fast as a thumb, wait for a sign in
  place of a second, start without the intro (it has its own tests), and six walks more hand the app on. No check was
  taken out. Expected around 130 s, not measured. **Not compiled yet.**

## 2026-12-22: focus after a series page, and Sports over a restart

- Focus was gone after a series page in kiln 2028, 2043 and 2090, and not in 2143. Of what changed between the last two only
  the title pages' own page change (724095f) touches it: tvOS's change was the condition for the fault, with a page that
  gives up its focus as it closes. Why tvOS then leaves it nowhere is not known. With Reduce Motion tvOS's change was still
  used, so the fault was still there for those viewers: title pages use ours always now, there with opacity alone. The
  focus test fails on it again. Seen gone in one run only.
- Sports keeps its last answer in Caches, as Android does: per viewer and server, at most 4 MB, gone at sign-out, not
  while the server still loads. The store of the last Home does it (`SavedAnswers`, before `SavedHomes`).
- parity.md: Android puts focus back on the opening button now, keeps it on a busy form and names holding OK: no
  differences any more. **Not compiled yet.**

## 2026-12-22: focus after a series page was a wrong alarm

- The entry above is wrong: tvOS's page change is not the condition. kiln 2174 (f55a119) said "focus had to be brought back"
  with our own change too. The note for it was made whenever the tabs appeared without focus after 0.15 s, so also at a
  start, and stayed until the test looked. That fits every run: noted in 2028, 2043, 2090 and 2174, where the app started
  without an intro; not in 2143, the one run in which the intro held the focus at the start. There a film and the series
  were closed as well, and nothing was noted. The note is made only for a return now.
- The walk prints what the focus system does from Back on (`App/Debug/FocusTrace.swift`; "FOCUS" in the log), so the next run
  shows it and does not only infer it.
- With Reduce Motion a title's page did not fade in: nothing changed its size, so the change ended at once and cut the
  fade. The test of f55a119 found it.
- kiln 2174: the focus tests take 150 s (388 s before). **Not compiled yet.**

## 2026-12-22: two quick presses up

- kiln 2191 (tvos, 9fbe9ed): 80 app tests, 17 of 18 walks. After a series page focus goes from its episode to nothing at
  432 ms and to the card at 450 ms, the end of the page change: it was a wrong alarm.
- My List: two quick presses up from the second row ended on the chip straight above, not on the picked one. The list was
  still scrolling, its card higher than the strip that leads to the picked chip. A person can do that, on every page with a
  list under chips. Up out of a list ends on the intended place now, wherever the card is: My List, Search, Sports,
  Cast, categories, Home's grids. The walk through My List presses that fast. **Not compiled yet.**

## 2026-12-22: all 49 pictures looked through

- kiln 2211 (tvos-all, ccb2be1) passes whole. Seen in its pictures and corrected: "Choose sports" stretched, its gear an
  emoji; categories 33 px from the edge, Live TV and a person's page outside the safe area too; form fields with white
  words on tvOS's white shape inside a second frame, the hint of Search dark on dark; "…" after an overview that fitted
  (empty lines were added to keep its height); subtitles across the player's buttons; a channel's badge over the
  rating; the card with focus close to the right edge of a row. The hero's title comes close to the chips when a title has
  a channel and three lines of overview; Android's sizes give the same, left as it is.
- The thin outline of an episode without focus was the picture taken during the change: the Settings and Filters buttons
  had it too, always what lost the focus last. The walks wait 0.3 s before a picture.
- Every picture of the app tests is checked now (`LayoutCheck`): no button wider than its words need, nothing to read or
  press outside the safe area. SwiftUI's parts have no views and are not covered. **Not compiled yet.**

## 2026-12-22: the layout check sees stretched buttons

- kiln 2271 (tvos-all, 70744d5): 19 walks and 79 of 81 app tests. The check for stretched buttons was blind: it asked for the
  button's fitting size, which counts the width that stretched it; its own test said so. It measures the words now.
- The picture "categories-open" was the same as "categories": the test asked for focus and did not get it. It calls the
  page's own function now. **Not compiled yet.**

## 2026-12-22: channels, films and episodes after a restart of the server

- Every place a kept address is played from was read in both TV apps, as the web app had failed there. One refused channel
  renews the addresses of all of them now, whichever page they are picked on (before, each was refused once and fetched the
  whole list), and Live TV takes the new list over when it shows again.
- A failed refresh no longer drops the kept channels, groups and guide. Groups that could not be read come the next time.
- A server that is not reached is tried again for half a minute, as on Android; before, the error came at once.
- A paused stream that gets a new address stays paused. Retry after "Start over" starts over.
- A server that cannot renew the token at a start (503, 429) no longer signs the viewer out.
- Tests: `PlaybackTests`, `PlayerTests`, `LiveTests`, each with "server restarted, channel pressed, new link plays" or its part
  of it. **Not compiled yet.** What AVPlayer reports when a playing stream is refused needs a real device.

## 2026-12-22: after the review of the restart work

- Closing the player ends the search for the next episode; its late answer started one with no player on screen.
- A stream that opens and is refused each time was asked for without end, a channel that ends at once was opened again without
  a pause. Both start anew only after a minute of playing now (`StreamTries`); the player says that it tries again.
- Wound back to the beginning, a stream that fails starts there again. An account's late answer leaves a newer session alone.
- The system's error text, which can hold an address, is no longer logged: only its domain and number.
- Tests for each but the log in `PlayerTests`, `PlaybackTests`, `ApiTests`. **Not compiled yet.**

## 2026-12-22: where the time of `tvos` goes

- kiln 2513 (17f4726), 353 s: build 88; to the first test 24; 89 app tests 75, of it up to 31 in fixed waits; between the two
  2; 18 walks 138 (280 key presses 81, looking and page changes 37, four starts of the app about 13); writing the result 14; 12
  around it. 1.1 GB written. 34 of 37 ran, as in 2467 (328 s).
- The simulator starts beside the build and is stopped by the script. Pictures are encoded once, as files, and no longer
  kept in the result too. 16 waits before a picture end when nothing moves. Only the last result stays in the target.
- `tvos-all` runs through the same script (`--all`), which prints the time of every part and the size of the result.
- Tried and dropped: choosing by the members of a type. Over the last 16 commits it left out at most three more test classes
  in a round and no walk, as most of these commits change Home, the tabs or what every page uses.
- **Not run yet.**

## 2026-12-22: the checks on two simulators

- kiln 2891 (tvos-all, 8421aa1), 110 of 110, 376 s: build 114, check 262. App tests 50 s (75 before the waits), but still 31 s
  to the first one, though the simulator was ready after 1; walks 154, of it 14 the measurement of a start; the result 18 s for
  39 MB. 848 MB were written in the check.
- Neither the result nor the pictures explain those. Xcode films UI tests by default and throws the film away when they pass; the
  scheme asks for no film and no pictures of its own now. A walk that fails keeps its own picture.
- Tests and walks are shared over two simulators by their last times. The intro, the title's page change, Live TV and the
  measurement of a start run afterwards, alone. xcodebuild gets the `.xctestrun`, not the project.
- The script prints the time of each part per simulator, and what the disk wrote in each, to see where the rest goes.
- **Not run yet.**

## 2026-12-22: ready for TestFlight but for the account, and lighter

- Icon in three layers, App Store icon and both Top Shelf pictures, drawn from the brand kit by `scripts/brand-assets.mjs`. Sizes
  from Apple's Asset Catalog reference and Human Interface Guidelines. The layers put together were looked at on a PC.
- `PrivacyInfo.xcprivacy`: nothing collected, no tracking; user defaults (CA92.1) are the only API with a required reason in
  the code. The encryption answer is in Info.plist. All of `App/Debug` and every call of it is inside `#if DEBUG`.
- kiln platform `archive`: an unsigned release for a real Apple TV; its script checks icon, manifest, version, architecture and
  that no debug code is in it, and prints the sizes. [testflight.md](testflight.md) has the steps that need the account.
- The logo was decoded at 1592x384 (2.4 MB) and is shown 80 points high at most: two sizes now, 0.1 or 0.4 MB. Decoded pictures
  are let go of when memory is short. The formatter for the date of every answer was made twice per answer, now once per start.
  Live TV ends its clock before it starts another.
- Tests: `BundleTests`, `testTheDateOfAnAnswer`. **Not compiled yet**, and the archive not built.

## 2026-12-22: Top Shelf

- Continue Watching on the Top Shelf, in an extension of its own (`TopShelf/`). It shows a file the app writes into a shared
  App Group container: titles, picture addresses and ids, no token. A shared Keychain group was the other way; then two
  processes could renew one refresh token, which has one successor, and the viewer would be signed out.
- `PortalCastShelf` is a small target beside PortalCastCore, so the extension links Foundation, TVServices and two files of ours.
- The server signs picture addresses without an end date and serves them without a session, so the shelf uses them as they are.
- A title opened from outside waits for the account's look: Home is drawn again when that is another one, which would have
  taken the page away.
- The project file's references resolve, and the plists parse. Tests: `TopShelfTests` (core and app), one each in `MovieTests`
  and `SeriesTests`. **Not compiled yet.**

## 2026-12-22: Top Shelf, after a second reading

- The flag that loads AVKit is the app target's own now; the extension keeps the linker flags Xcode gives it, with its entry point.
- The time asked for when the app is left is handed back by the work itself, however it ends, and it waits at most 5 s for
  places on their way. Before, a newer update could leave it open.
- A second file marks who is signed in; the extension shows a shelf only of that viewer, also when deleting the old one failed.
- `archive` checks that the extension is in the app and has its entry point, and prints its size.
- `testARowSavedWhileTheOldOnesAreRead` failed once on a busy Mac (kiln 3074): it counted on 10 ms being over before 50 ms. Both rows had
  been kept. The test now says itself when reading goes on.
- 117 of 118 passed (kiln 3081), with the Top Shelf, the icon and the archive for the device (3075: 5.5 MB, of it 112 KB for the shelf).
  `testMyList` failed: the second of two quick presses of Up, 0.28 s after the first, left the focus on the card. The walk presses that fast
  on purpose (above, "two quick presses up"), so this is a fault of the app that shows only sometimes.

## 2026-12-22: the second of two quick presses up, again

- kiln 3081, `testMyList`. Likely cause, by the sizes: the first press moves focus to the first row at once, but the list has
  scrolled some 500 pixels and still has to come back. On a slow Mac the card is then above the chips and above the tabs, Up finds
  nothing, and tvOS does not ask `shouldUpdateFocus`, where the rule was. Not seen in a trace.
- The rule is in one place now, `ListUnderChips`, for My List, Search, Sports, Cast, categories and Home's grids: the tabs hear of a
  press that found nothing, and from the top row it ends on the intended chip. The move is also done at once instead of only
  asked for, so nothing can come between.
- Test: `testUpFromACardAboveTheChipsEndsOnThePickedOne` puts the list in that state. It calls the rule itself, as a test in the
  app cannot press the remote; that tvOS reports the failed press is for the walk to show. **Not compiled yet.**

## 2026-12-22: two tests that did not set up what they look at

- kiln 3120 (b8693d3): 117 passed, `testMyList` among them; two app tests failed.
- `testUpFromACardAboveTheChipsEndsOnThePickedOne`: focus never came to the card the test asked for, so it said nothing about the
  rule. The row check is tested on the cards themselves now, and focus enters the list the way it does for a viewer.
- `testContinueWatchingIsFirstAlsoWhenItComesLast`: Continue Watching came 400 ms late, and the test had to look in between; a busy
  Mac took longer to show the page. The answer is held until the test has seen the rows now, also in `testTheLastHomeIsShownAtOnce`.
  **Not run yet.**

## 2026-12-22: Up out of a scrolled list really moves

- kiln 3146 (c97d5f2): 118 passed. `testUpFromACardAboveTheChipsEndsOnThePickedOne` has the focus on a card now and showed that
  the rule had no effect. Likely cause: `requestFocusUpdate(to:)` was given the chip, which does not hold the focus; in 3120 the
  same call for a card had no effect either.
- The page asks for the update itself and names the chip as its preferred place meanwhile, the way Home moves focus. Should it
  still be on the card, the list goes to its top first. Otherwise the list scrolls to its top afterwards.
- A wait that fails in that test says where focus is and what `UIFocusDebugger` thinks of the chip. **Not compiled yet.**

## 2026-12-23: a stream that stops is tried again by one rule

- Asked: is a live stream that ends at once opened again without a pause? No, since the day before (1 to 30 s), but without end.
  Without a pause was something else: a stream that opened and then lost the server. Each opening set the count of failures back,
  and the first pause for the network was 0, so it went round as fast as the server answered. One that sent nothing was waited
  for without end.
- One rule now for whatever stops, the same as on Android and the web: `StreamTries`, cases in `stream-tries.json`. The count starts
  anew only after a minute of playing; before the first picture it gives up after 18 s. 30 s in which nothing more is loaded
  count as a failure, counted by the tick that is there anyway.
- The engine forgets its position when it stops: the model keeps the place, also while the first seek is under way. Pause and
  seek count while it waits.
- A film's link is also asked for again while the server is away. The panel's button says "Try again".
- Tests: the shared cases; a channel that ends each time, a film that opens and fails each time, a film that sends nothing.
  **Not compiled, no test has run.** Not known: which errors Apple's player reports for each case with a real provider.

## 2026-12-23: the app's id

- `stream.portalcast.tv` instead of `com.portalcast.tv`: from the domain portalcast.stream. Nothing had been uploaded. The Top Shelf's id and the
  shared group follow from the one setting in `Config/Shared.xcconfig`. A simulator with the old id keeps that as an app of its own.

## 2026-12-24: themes draw their own parts

- From Android's 425281f and 001f9e8: `ThemeStyle` in PortalCastCore with Style.kt's fields and values, read where the Android
  composables read it. Classic keeps every value it had here, also where it differs from Android (heading sizes, Sports text).
- The pages are made anew after a theme change, as for the colours, so no view changes its theme while it is on screen.
- Console's glow is a layer shadow with a path under the card; focus only changes its opacity and size.
- Tests: the style cases of Android in the package; the tabs and the focus on Settings in every theme (`ShellTests`).
  **Not compiled, no test has run**: written on Windows.
