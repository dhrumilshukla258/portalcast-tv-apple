# TestFlight

What is left to do once there is an Apple Developer account. Everything else is in the repo: icon and Top Shelf pictures,
privacy manifest, encryption answer, release settings. It needs a Mac with Xcode; kiln builds the release without a signature only.

## Before the first upload

1. **The bundle id is `stream.portalcast.tv`** (`Config/Shared.xcconfig`), from our domain portalcast.stream. It cannot be changed after the first upload.
2. **Check the release**: kiln's platforms `core`, `tvos-all` and `archive` pass on the commit to be uploaded.
3. **Create `Config/Signing.xcconfig`** (not in git) with the team id from the account's Membership page:
   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   ```
4. **Sign in to Xcode**: Settings › Accounts. The project signs automatically; Xcode makes certificate, bundle ids (the app's and its
   Top Shelf's, `.topshelf`), the App Group they share (`group.` and the bundle id) and the profiles.
5. **Create the app** in [App Store Connect](https://appstoreconnect.apple.com): Apps › + › New App; platform tvOS, name PortalCast,
   language English, the bundle id of step 1, any SKU (`portalcast-tv`).

## Every upload

1. **Raise the build number**: `CURRENT_PROJECT_VERSION` in `Config/Shared.xcconfig`; no number is taken twice for a version.
   `MARKETING_VERSION` is the version people see. Commit.
2. In Xcode choose the scheme PortalCast and "Any tvOS Device", then **Product › Archive**.
3. In the Organizer: **Distribute App › App Store Connect**. Not "TestFlight Internal Only" if the build may go to others later.
4. Wait for Apple's mail that the build is processed; it also names what is missing.

## Testers

1. App Store Connect › TestFlight › Internal Testing › + : a group with people of the team (up to 100). No review.
2. On the Apple TV: install TestFlight, sign in with the invited Apple Account, install PortalCast.
3. Go through "Try on it" in [plan.md](plan.md).

People outside the team need an external group, and Apple reviews its first build: fill in the texts below.

## Texts and answers for Apple

- **Category:** Entertainment.
- **Privacy:** "Data Not Collected". What the app sends goes to the server the viewer chose. This stops being true if you run
  a server for others: then you do get their e-mail address, what they watch and what they search, and have to say so here and
  in `App/PrivacyInfo.xcprivacy`. A privacy policy address is needed for external testers and the App Store.
- **Encryption:** answered in the app (`ITSAppUsesNonExemptEncryption` = NO): only the system's own https and Keychain.
- **Why `NSAllowsArbitraryLoads`:** "PortalCast is a client for a media server that users run themselves and whose address they
  enter. Many of these servers are reached by plain http, on the home network or by a host name, and the streams they
  hand out can come from other http hosts. The addresses are not known in advance, so no exception domains can be named."
- **Review notes:** "PortalCast plays media from a server the user runs. The app contains no content, no channel list and no server.
  For the review, choose 'Use email and password instead' and sign in to our demo server, which has films in the public domain:"
  then its address, e-mail and password. The demo server is still to be made ([plan.md](plan.md), App Review).
