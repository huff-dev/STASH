# Stash

A native iOS music player written in Swift and SwiftUI, built for **iOS 26** with Apple's **Liquid Glass** design language. It plays directly from your **Apple Music library** using Apple's built-in MediaPlayer framework — no bundled demo tracks, no placeholder artists, no radio, no backend.

## Requirements

- macOS with **Xcode 26 or newer** (iOS 26 SDK), or the cloud workflows below
- iPhone / iOS Simulator running **iOS 26 or newer**
- An Apple Music library with songs added or downloaded (Apple Music subscription required for DRM/streaming tracks)

## Run with Xcode (on a Mac or cloud Mac)

1. Open `kHzLite.xcodeproj` in Xcode 26+.
2. Select the **kHzLite** scheme and an iPhone simulator or device.
3. Press **⌘R**.
4. Tap **Connect Apple Music** and allow Media & Apple Music access. Your songs, albums, artists and playlists load from the library.

For a physical device, choose your team under **Signing & Capabilities** and change `com.khzlite.app` if needed. The app declares `NSAppleMusicUsageDescription` and the `audio` background mode.

## Features

### Liquid Glass UI (iOS 26)

- Native SwiftUI `TabView` with the iOS 26 floating tab bar, **`tabViewBottomAccessory`** mini player and `.tabBarMinimizeBehavior(.onScrollDown)`.
- `.glassEffect(...)`, `GlassEffectContainer`, `.buttonStyle(.glass)` and `.buttonStyle(.glassProminent)` on Play/Shuffle buttons, top-bar controls, transport controls, search fields and filters — real system glass with lensing, specular highlights, interactive press response and automatic accessibility adaptation.
- Now Playing sheet uses the current song's artwork as a blurred, full-screen backdrop, with glass transport and utility controls.
- Large-title typography, artwork-forward grids and album/artist/playlist detail pages.

### Apple Music library (MediaPlayer)

- Requests Media & Apple Music permission via `MPMediaLibrary.requestAuthorization`; never ships placeholder songs.
- Reads the user's real library with `MPMediaQuery`:
  - Songs (`MPMediaQuery.songs()`)
  - Albums grouped by album persistent ID
  - Artists grouped by artist persistent ID, with top songs by play count
  - Playlists from Apple Music (`MPMediaQuery.playlists()`)
- Reacts to `MPMediaLibraryDidChange` notifications and refreshes when the app becomes active.
- Full library search across songs, albums, artists and playlists.
- Embedded artwork loaded asynchronously and cached (`MPMediaItemArtwork` → `UIImage` → `NSCache`).

### Playback

- Playback through `MPMusicPlayerController.systemMusicPlayer`, so DRM-protected Apple Music tracks stream correctly and continue in the background / lock screen.
- Play a song in context, Play All, Shuffle All, Play Next, Add to Queue, jump to any Up Next item.
- Previous / next, scrubbing, shuffle, repeat (off / all / one).
- System volume slider (`MPVolumeView`), AirPlay route picker (`AVRoutePickerView`), favorites stored locally.
- Menu bar playlists are read-only mirrors of the user's Apple Music playlists; edits are done in Apple Music.

### Screens

- **Home**: greeting, featured album from your library, recently added songs, albums, artists and playlists.
- **Library** (default tab, opens on Albums): searchable library, category tiles, recently added albums, playlists, plus Albums / Songs / Artists / Playlists pages and album / artist / playlist detail pages.
- **Search**: browse categories, quick picks, scope chips (All / Songs / Albums / Artists / Playlists) and live library filtering.
- **Now Playing**: large artwork, title/artist, favorite, ••• menu, scrubber, glass transport controls, system volume, lyrics info panel, AirPlay and Up Next queue.
- **Apple Music gate**: Connect Apple Music, Open Settings (if denied), loading state, and an empty-library state with "Open Apple Music" + "Refresh Library".

## Project layout

```
kHzLite/
  App/            kHzLiteApp, RootView (TabView + bottom accessory + Now Playing sheet)
  Models/         Song, Album, Artist, Playlist (MediaPlayer-backed) + formatting
  Data/           LibraryStore (authorization, Apple Music library queries, search, favorites)
  Services/       PlayerEngine (system Music player, queue, shuffle/repeat), ArtworkLoader
  Navigation/     AppRouter, RouteDestination
  Theme/          Liquid Glass helpers, color tokens, content card surface
  Components/     ArtworkView, BlurredArtwork, Buttons (glass controls), MiniPlayerBar,
                  SongRow/SongList, SystemVolumeSlider
  Views/
    Home/         HomeView
    Library/      LibraryAccessView, LibraryView, AlbumsView, SongsView, ArtistsView,
                  PlaylistsView, AlbumDetailView, ArtistDetailView, PlaylistDetailView
    Search/       SearchView
    NowPlaying/   NowPlayingView, QueueView, LyricsPanelView, AirPlayRoutePicker
  Resources/
    Assets.xcassets  App icon and accent color only
kHzLite.xcodeproj/  Generated Xcode project and shared scheme
.github/workflows/
  ios-build.yml                 Simulator build + screenshot (push / PR / manual)
  ios-device-ipa.yml            Unsigned device IPA for Sideloadly (manual only)
Scripts/
  generate_xcodeproj.py         Regenerates project.pbxproj + shared scheme
Reference Images/               Original supplied UI references
```

## Developing on Windows without a MacBook

### Simulator build + screenshot (free)

Push to GitHub, then open **Actions → iOS Simulator Build → Run workflow** (or push to `main`). The macOS runner builds `kHzLite.xcodeproj`, boots a simulator, launches the app and uploads `kHzLite-simulator` containing `albums.png` and `kHzLite-simulator-app.zip`. With no Apple Music permission granted in CI, the screenshot shows the Connect Apple Music screen.

For interactive taps in a browser on Windows, upload the zipped simulator app to **Appetize.io** or **Expo EAS Simulator** (accepts any simulator build).

### Install on a physical iPhone (free Apple ID + Sideloadly)

The simulator artifact cannot be installed on an iPhone. A separate manual-only workflow at `.github/workflows/ios-device-ipa.yml` builds a real device `.ipa`:

1. Open **Actions → iOS Device IPA (Unsigned) → Run workflow**.
2. Download artifact **`kHzLite-unsigned-ipa`** and unzip `kHzLite-unsigned.ipa`.
3. On Windows install **Sideloadly** and **Apple Devices** (Microsoft Store, for USB drivers).
4. On iPhone enable **Settings → Privacy & Security → Developer Mode**, connect USB, trust the computer.
5. Drag the IPA into Sideloadly, select the iPhone, enter a normal Apple ID and complete 2FA.
6. Trust the developer under **Settings → General → VPN & Device Management**, then launch Stash and allow Apple Music access.

Free-account builds expire after 7 days; re-sideload to refresh. Sideloadly runs on the PC, not the iPhone.

### Paid route: TestFlight

With the Apple Developer Program ($99/year), a release workflow can archive, sign and upload to App Store Connect using an App Store Connect API key. Install via TestFlight on the iPhone — no cable, no 7-day expiry.

## Regenerating the Xcode project

```bash
python Scripts/generate_xcodeproj.py
```

Re-run after adding or removing Swift files. The project lists sources explicitly.

## Notes and limitations

- Requires iOS 26+ because the UI uses Liquid Glass APIs (`.glassEffect`, `.tabBarMinimizeBehavior`, `tabViewBottomAccessory`, glass button styles).
- Apple Music library access is read-only for playlists; create/edit playlists in Apple Music.
- MediaPlayer does not expose lyrics, so the lyrics panel explains where to view them in Apple Music.
- DRM-protected Apple Music songs need an active Apple Music subscription; locally matched/purchased tracks in the library can play without one.
- Remote Apple Music catalog search, social features and downloadable offline playback are out of scope.
