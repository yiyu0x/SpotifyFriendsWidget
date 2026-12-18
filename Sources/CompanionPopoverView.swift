import SwiftUI
import AppKit

struct CompanionPopoverView: View {
    @ObservedObject var store: SpotifyFriendsStore
    @ObservedObject var updateChecker: UpdateChecker

    var onToggleWidget: () -> Void
    var onRefresh: () -> Void
    var onTogglePin: () -> Void
    var onOpenSettings: () -> Void
    var onCheckUpdates: () -> Void
    var onInstallUpdate: () -> Void
    var onQuit: () -> Void
    var onClosePopover: () -> Void

    private let spotifyGreen = Color(red: 0.114, green: 0.725, blue: 0.329)
    private var isEN: Bool { store.config.language == .en }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let friend = store.favoriteFriend {
                favoriteHeader(friend)
                trackHeroCard(friend)
                Divider().opacity(0.6)
            }

            VStack(spacing: 2) {
                popoverMenuButton(
                    title: isEN ? "Show / Hide Widget" : "顯示 / 隱藏小工具",
                    systemImage: "macwindow",
                    shortcut: "⌘W"
                ) {
                    onClosePopover()
                    onToggleWidget()
                }

                popoverMenuButton(
                    title: isEN ? "Refresh Now" : "立即重新整理",
                    systemImage: "arrow.clockwise",
                    shortcut: "⌘R"
                ) {
                    onRefresh()
                }

                popoverMenuButton(
                    title: isEN ? "Always on Top" : "永遠置頂",
                    systemImage: store.config.alwaysOnTop ? "pin.fill" : "pin",
                    shortcut: "⌘P",
                    isActive: store.config.alwaysOnTop
                ) {
                    onTogglePin()
                }

                Divider().padding(.vertical, 4).opacity(0.6)

                popoverMenuButton(
                    title: isEN ? "Settings…" : "設定…",
                    systemImage: "gearshape",
                    shortcut: "⌘,"
                ) {
                    onClosePopover()
                    onOpenSettings()
                }

                updateButtonRow

                Divider().padding(.vertical, 4).opacity(0.6)

                popoverMenuButton(
                    title: isEN ? "Quit Spotify Friend Activity" : "結束 Spotify 好友動態",
                    systemImage: "power",
                    shortcut: "⌘Q"
                ) {
                    onQuit()
                }
            }
        }
        .padding(12)
        .frame(width: 308)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func favoriteHeader(_ friend: FriendActivity) -> some View {
        HStack(spacing: 8) {
            avatarView(friend, size: 24)
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10))
                    .foregroundColor(.pink)
                Text(friend.userName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 4) {
                if friend.isListeningNow {
                    Circle()
                        .fill(spotifyGreen)
                        .frame(width: 6, height: 6)
                }
                Text(friend.lastPlayedStatusText(language: store.config.language, now: store.lastUpdated ?? Date()))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(friend.isListeningNow ? spotifyGreen : .secondary)
            }
        }
    }

    private func trackHeroCard(_ friend: FriendActivity) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Button(action: { openTrack(friend) }) {
                albumArtworkView(friend, size: 58)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2.5) {
                Button(action: { openTrack(friend) }) {
                    Text(friend.trackName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(.plain)

                if !friend.artistName.isEmpty {
                    Text(friend.artistName)
                        .font(.system(size: 11.5))
                        .foregroundColor(.primary.opacity(0.85))
                        .lineLimit(1)
                }

                if !friend.albumName.isEmpty {
                    Label {
                        Text(friend.albumName)
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "square.stack")
                            .font(.system(size: 9.5))
                    }
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                }

                if !friend.contextName.isEmpty {
                    Button(action: { openContext(friend) }) {
                        Label {
                            Text(friend.contextName)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 9.5))
                        }
                        .font(.system(size: 10.5))
                        .foregroundColor(spotifyGreen)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: {
                store.playTrackOnSpotify(uri: friend.trackURI)
                onClosePopover()
            }) {
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(spotifyGreen))
            }
            .buttonStyle(.plain)
            .help(isEN ? "Listen Along" : "一起聽")
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    @ViewBuilder
    private var updateButtonRow: some View {
        if let update = updateChecker.availableUpdate {
            if updateChecker.isUpdating {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 16)
                    Text(isEN ? "Updating to v\(update.version)…" : "正在下載並更新至 v\(update.version)…")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            } else {
                popoverMenuButton(
                    title: isEN ? "Update to v\(update.version)…" : "更新至 v\(update.version)…",
                    systemImage: "arrow.up.circle.fill",
                    isActive: true,
                    accentColor: spotifyGreen
                ) {
                    onClosePopover()
                    onInstallUpdate()
                }
            }
        } else {
            popoverMenuButton(
                title: updateChecker.isChecking
                    ? (isEN ? "Checking for Updates…" : "正在檢查更新…")
                    : (isEN ? "Check for Updates… (v\(updateChecker.currentVersion))" : "檢查更新…（目前 v\(updateChecker.currentVersion)）"),
                systemImage: "arrow.triangle.2.circlepath",
                isDisabled: updateChecker.isChecking || updateChecker.isUpdating
            ) {
                onClosePopover()
                onCheckUpdates()
            }
        }
    }

    private func popoverMenuButton(
        title: String,
        systemImage: String,
        shortcut: String? = nil,
        isActive: Bool = false,
        isDisabled: Bool = false,
        accentColor: Color = .accentColor,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 12))
                    .foregroundColor(isActive ? accentColor : .secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                    .foregroundColor(isDisabled ? .secondary : (isActive ? accentColor : .primary))
                    .lineLimit(1)
                Spacer()
                if let shortcut = shortcut {
                    Text(shortcut)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PopoverRowButtonStyle())
        .disabled(isDisabled)
    }

    @ViewBuilder
    private func avatarView(_ friend: FriendActivity, size: CGFloat) -> some View {
        if let urlStr = friend.avatarURL, let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                if let img = phase.image {
                    img.resizable()
                        .aspectRatio(contentMode: .fill)
                        .saturation(friend.isListeningNow ? 1.0 : 0.0)
                } else {
                    initialsAvatar(friend, size: size)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            initialsAvatar(friend, size: size)
        }
    }

    private func initialsAvatar(_ friend: FriendActivity, size: CGFloat) -> some View {
        Circle()
            .fill(friend.isListeningNow ? spotifyGreen.opacity(0.85) : Color.secondary.opacity(0.45))
            .frame(width: size, height: size)
            .overlay(
                Text(friend.userInitials)
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundColor(.white)
            )
    }

    @ViewBuilder
    private func albumArtworkView(_ friend: FriendActivity, size: CGFloat) -> some View {
        if let urlStr = friend.albumImageURL, let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                if let img = phase.image {
                    img.resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    artworkPlaceholder(size: size)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            artworkPlaceholder(size: size)
        }
    }

    private func artworkPlaceholder(size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(spotifyGreen.opacity(0.22))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundColor(spotifyGreen)
            )
    }

    private func openTrack(_ friend: FriendActivity) {
        if let url = friend.trackOpenURL {
            NSWorkspace.shared.open(url)
            onClosePopover()
        }
    }

    private func openContext(_ friend: FriendActivity) {
        if let url = friend.contextOpenURL ?? friend.trackOpenURL {
            NSWorkspace.shared.open(url)
            onClosePopover()
        }
    }
}

private struct PopoverRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(configuration.isPressed ? Color.primary.opacity(0.12) : Color.clear)
            )
    }
}
