# SpotifyFriendsWidget

A lightweight native macOS floating desktop widget (SwiftUI + AppKit) that shows your Spotify friends' listening activity, their last-played timestamps, and your own currently playing track from the macOS Spotify app.

## Installation

### Option 1: Prebuilt App (Recommended for Non-Developers)

1. Go to the **Releases** page and download `SpotifyFriendsWidget-macOS.zip`.
2. Unzip it and drag `SpotifyFriendsWidget.app` into `/Applications/`.
3. Because this build uses ad-hoc signing (not notarized with an Apple Developer ID), macOS may block it on first launch. Run this once in Terminal to remove the quarantine flag:
   ```bash
   xattr -dr com.apple.quarantine /Applications/SpotifyFriendsWidget.app
   ```
4. Open `SpotifyFriendsWidget.app`, click the gear icon (Settings), and press **Sign in with Spotify**.

### Option 2: Build from Source

Requirements: macOS 13.0+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
chmod +x build.sh
./build.sh
cp -R ./SpotifyFriendsWidget.app /Applications/
open /Applications/SpotifyFriendsWidget.app
```

## Privacy & Configuration

- Your Spotify `sp_dc` cookie and preferences are stored strictly on your machine at `~/.config/spotify-friends-widget/config.json` with `0600` permissions.
- To sign out and clear stored credentials, click **Sign Out** in Settings or delete `~/.config/spotify-friends-widget/config.json`.
- On first launch with Spotify desktop open, macOS will ask permission to let `SpotifyFriendsWidget` control Spotify — click **Allow** to enable the Now Playing card.
