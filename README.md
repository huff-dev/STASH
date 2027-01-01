# Stash

A native iOS music player for iOS 26+ built with SwiftUI, MediaPlayer, and AVFoundation. Stash combines your Apple Music library, local audio files in the app's Stash folder, and optional Navidrome/Jellyfin libraries in one interface.

## Requirements

- macOS with Xcode 26 or newer (iOS 26 SDK), or the GitHub Actions workflows
- iPhone/iPad running iOS 26 or newer
- Apple Music subscription required for DRM-protected Apple Music playback

## Features

- Apple Music library browsing and playback through MediaPlayer
- Local Stash folder playback, file import, favorites, search, and custom playlists
- Optional Navidrome (Subsonic API) and Jellyfin library import and streaming
- Source badges, footer source descriptions, source filters, and connection status indicators
- Full-bleed album/playlist artwork, animated album artwork, Now Playing, lyrics, queue, AirPlay, and system volume controls
- Local HTTPS WebDAV transfer server with browser upload page, plus AirDrop audio import
- Privacy manifest (`kHzLite/PrivacyInfo.xcprivacy`) declaring no tracking, no collected data, and required-reason API usage

## Server setup

In Library, tap the plus button to open Sources:

- **Apple Music** / **Stash Folder**: toggle local sources
- **Navidrome**: tap the row or gear icon to enter server URL, username, and password
- **Jellyfin**: tap the row or gear icon to enter server URL, username, and optional password

Use the **Test Connection** button in either modal to verify the details. Official test servers:

- Navidrome: `https://demo.navidrome.org` — `demo` / `demo`
- Jellyfin: `https://demo.jellyfin.org/stable` — `demo`, blank password

Remote streaming requires a reachable server and compatible audio format; offline caching and server playlist import are not included.

## Privacy

See [PRIVACY.md](PRIVACY.md). Stash stores credentials in the iOS Keychain and does not include analytics or tracking.

## Project generation

Run after adding or removing Swift/resource files:

```bash
python Scripts/generate_xcodeproj.py
```

The included GitHub Actions workflow produces an unsigned IPA for sideloading. App Store distribution requires signing with an Apple Developer account and App Store Connect setup.

## Licensing and attribution

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
