<div align="center">

# SpotifyFriendsWidget

A lightweight native macOS floating widget and menu bar companion for **Spotify Friend Activity**.

![macOS](https://img.shields.io/badge/macOS-13%2B-111827?style=flat-square&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/SwiftUI_%2B_AppKit-F05138?style=flat-square&logo=swift&logoColor=white)
![Release](https://img.shields.io/github/v/release/yiyu0x/SpotifyFriendsWidget?style=flat-square&color=1DB954)
![Local Only](https://img.shields.io/badge/Privacy-Local_Only-1DB954?style=flat-square)

[Product Page](https://yiyu0x.github.io/SpotifyFriendsWidget/) · [Download Latest](https://github.com/yiyu0x/SpotifyFriendsWidget/releases/latest) · [Report Issue](https://github.com/yiyu0x/SpotifyFriendsWidget/issues)

</div>

## Installation

### Prebuilt App *(Recommended)*

1. Download **`SpotifyFriendsWidget-macOS.zip`** from the [latest release](https://github.com/yiyu0x/SpotifyFriendsWidget/releases/latest).
2. Unzip it and drag **`SpotifyFriendsWidget.app`** into `/Applications/`.
3. Because this build uses ad-hoc signing (not notarized with an Apple Developer ID), clear the quarantine flag once in Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/SpotifyFriendsWidget.app
   ```
4. Launch the app, open **Settings**, and click **Sign in with Spotify**.

<details>
<summary><strong>Build from Source</strong> (requires macOS 13.0+ & Xcode Command Line Tools)</summary>

<br />

```bash
chmod +x build.sh
./build.sh
cp -R ./SpotifyFriendsWidget.app /Applications/
open /Applications/SpotifyFriendsWidget.app
```

</details>

## Privacy & Configuration

> [!NOTE]
> Your Spotify `sp_dc` cookie and preferences are stored strictly on your Mac at `~/.config/spotify-friends-widget/config.json` with `0600` permissions — no analytics, no backend server.

- To sign out and clear stored credentials, click **Sign Out** in Settings or delete `~/.config/spotify-friends-widget/config.json`.
- On first launch with Spotify desktop open, macOS will ask permission to let `SpotifyFriendsWidget` control Spotify — click **Allow** to enable **Listen Along** and the Now Playing card.
