import SwiftUI
import AppKit

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

final class WindowDragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        WindowDragNSView()
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

final class WindowResizeNSView: NSView {
    private var initialMouseLocation: NSPoint = .zero
    private var initialFrame: NSRect = .zero
    private let minSize = NSSize(width: 260, height: 196)
    private let maxSize = NSSize(width: 680, height: 960)

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window = self.window else { return }
        initialMouseLocation = NSEvent.mouseLocation
        initialFrame = window.frame
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window = self.window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - initialMouseLocation.x
        let dy = current.y - initialMouseLocation.y

        let newWidth = min(max(initialFrame.width + dx, minSize.width), maxSize.width)
        let newHeight = min(max(initialFrame.height - dy, minSize.height), maxSize.height)
        let topY = initialFrame.origin.y + initialFrame.height
        let newFrame = NSRect(
            x: initialFrame.origin.x,
            y: topY - newHeight,
            width: newWidth,
            height: newHeight
        )
        window.setFrame(newFrame, display: true)
    }
}

struct WindowResizeCorner: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowResizeNSView {
        WindowResizeNSView()
    }

    func updateNSView(_ nsView: WindowResizeNSView, context: Context) {}
}

struct ResizeGripIcon: View {
    var isDark: Bool

    var body: some View {
        Canvas { context, size in
            var p = Path()
            let strokeColor = (isDark ? Color.white : Color.black).opacity(0.42)
            p.move(to: CGPoint(x: size.width - 3, y: size.height - 9))
            p.addLine(to: CGPoint(x: size.width - 9, y: size.height - 3))
            p.move(to: CGPoint(x: size.width - 3, y: size.height - 5))
            p.addLine(to: CGPoint(x: size.width - 5, y: size.height - 3))
            p.move(to: CGPoint(x: size.width - 3, y: size.height - 13))
            p.addLine(to: CGPoint(x: size.width - 13, y: size.height - 3))
            context.stroke(p, with: .color(strokeColor), lineWidth: 1.25)
        }
        .frame(width: 16, height: 16)
        .allowsHitTesting(false)
    }
}

final class HoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

struct WidgetView: View {
    @ObservedObject var store: SpotifyFriendsStore
    @Environment(\.colorScheme) private var colorScheme
    var onOpenSettings: () -> Void
    var onTogglePin: () -> Void

    private let spotifyGreen = Color(red: 0.114, green: 0.725, blue: 0.329)
    private let heartColor = Color(red: 1.0, green: 0.35, blue: 0.48)
    private var isEN: Bool { store.config.language == .en }
    private var isDark: Bool {
        switch store.config.appearance {
        case .system: return colorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }
    private var primaryText: Color { isDark ? .white : Color(white: 0.10) }
    private var secondaryText: Color { isDark ? .white.opacity(0.58) : Color.black.opacity(0.58) }
    private var subtleFill: Color { isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05) }
    private var borderStroke: Color { isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.14) }
    private var dividerColor: Color { isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.10) }

    private var preferredScheme: ColorScheme? {
        switch store.config.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                VisualEffectBackground(
                    material: isDark ? .hudWindow : .underWindowBackground,
                    blendingMode: .behindWindow
                )

                LinearGradient(
                    colors: isDark
                        ? [Color.black.opacity(0.42), Color(red: 0.05, green: 0.10, blue: 0.07).opacity(0.48)]
                        : [Color.white.opacity(0.55), Color(red: 0.92, green: 0.97, blue: 0.94).opacity(0.50)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                VStack(spacing: 0) {
                    headerView
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    myNowPlayingCard
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .animation(.easeInOut(duration: 0.28), value: store.myNowPlaying)

                    Divider()
                        .background(dividerColor)

                    if let error = store.errorMessage {
                        errorBanner(error)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if store.displayedFriends.isEmpty {
                        emptyView
                            .transition(.opacity)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(store.displayedFriends.enumerated()), id: \.element.id) { index, friend in
                                    FriendRowView(
                                        friend: friend,
                                        index: index,
                                        accentColor: spotifyGreen,
                                        isDark: isDark,
                                        language: store.config.language,
                                        referenceDate: store.lastUpdated ?? Date(),
                                        isFavorite: store.config.favoriteFriendURI == friend.userURI,
                                        onToggleFavorite: { store.toggleFavoriteFriend(friend.userURI) }
                                    )
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .top)),
                                        removal: .opacity.combined(with: .scale(scale: 0.96))
                                    ))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .animation(.spring(response: 0.42, dampingFraction: 0.84), value: store.displayedFriends.map(\.id))
                        }
                    }

                    Divider()
                        .background(dividerColor)

                    footerView
                        .padding(.horizontal, 14)
                        .padding(.trailing, 14)
                        .padding(.vertical, 8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(borderStroke, lineWidth: 1)
            )

            // Bottom-right resize handle
            ZStack(alignment: .bottomTrailing) {
                WindowResizeCorner()
                ResizeGripIcon(isDark: isDark)
                    .padding(.trailing, 5)
                    .padding(.bottom, 5)
            }
            .frame(width: 24, height: 24)
            .help(isEN ? "Drag corner to resize" : "拖曳右下角以調整大小")
        }
        .frame(minWidth: 260, maxWidth: .infinity, minHeight: 196, maxHeight: .infinity)
        .preferredColorScheme(preferredScheme)
    }

    private var myNowPlayingCard: some View {
        Group {
            if let track = store.myNowPlaying {
                HStack(spacing: 9) {
                    ZStack {
                        if let urlStr = track.artworkURL, let url = URL(string: urlStr) {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let img):
                                    img.resizable().scaledToFill()
                                default:
                                    localArtworkPlaceholder
                                }
                            }
                        } else {
                            localArtworkPlaceholder
                        }
                    }
                    .id(track.trackURI)
                    .transition(.opacity)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            Image(systemName: track.isPlaying ? "waveform" : "pause.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(track.isPlaying ? spotifyGreen : secondaryText)
                            Text(track.isPlaying
                                 ? (isEN ? "Now Playing" : "我正在播放")
                                 : (isEN ? "Paused" : "已暫停"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(track.isPlaying ? spotifyGreen : secondaryText)
                        }

                        Text(track.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(primaryText)
                            .lineLimit(1)

                        Text(track.artist)
                            .font(.system(size: 10))
                            .foregroundColor(secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button(action: { store.toggleLocalPlayPause() }) {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(isDark ? .black : .white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(track.isPlaying ? spotifyGreen : primaryText.opacity(0.8)))
                    }
                    .buttonStyle(.plain)
                    .help(track.isPlaying ? (isEN ? "Pause" : "暫停播放") : (isEN ? "Play" : "繼續播放"))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    spotifyGreen.opacity(track.isPlaying ? (isDark ? 0.22 : 0.16) : 0.08),
                                    subtleFill
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(spotifyGreen.opacity(track.isPlaying ? 0.42 : 0.18), lineWidth: 0.9)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    if let url = track.openURL {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.slash")
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryText)
                    Text(isEN ? "Nothing playing right now" : "目前未在播放音樂")
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(subtleFill)
                )
            }
        }
    }

    private var localArtworkPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [spotifyGreen.opacity(0.75), Color.black.opacity(0.75)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
        }
    }

    private var headerView: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                WindowDragArea()
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(spotifyGreen)
                            .frame(width: 24, height: 24)
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.black)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(isEN ? "Friend Activity" : "Spotify 好友動態")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(primaryText)
                                .lineLimit(1)

                            Text(store.isUsingLiveData ? "\(store.displayedFriends.count)" : (isEN ? "Demo" : "預覽"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(store.isUsingLiveData ? spotifyGreen : .orange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule()
                                        .fill((store.isUsingLiveData ? spotifyGreen : Color.orange).opacity(0.18))
                                )
                        }

                        Text(subtitleText)
                            .font(.system(size: 10))
                            .foregroundColor(secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .allowsHitTesting(false)
            }
            .frame(height: 32)

            if store.config.favoriteFriendURI != nil {
                Button(action: { store.setFavoriteOnlyMode(!store.config.favoriteOnlyMode) }) {
                    Image(systemName: store.config.favoriteOnlyMode ? "heart.fill" : "heart")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(store.config.favoriteOnlyMode ? heartColor : primaryText.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(store.config.favoriteOnlyMode ? heartColor.opacity(0.16) : subtleFill)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(store.config.favoriteOnlyMode
                      ? (isEN ? "Show all friends" : "顯示全部好友")
                      : (isEN ? "Show favorite friend only" : "只顯示愛心好友"))
            }

            Button(action: { onTogglePin() }) {
                Image(systemName: store.config.alwaysOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(store.config.alwaysOnTop ? spotifyGreen : primaryText.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .background(store.config.alwaysOnTop ? spotifyGreen.opacity(0.16) : subtleFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(store.config.alwaysOnTop
                  ? (isEN ? "Unpin from top" : "取消永遠置頂")
                  : (isEN ? "Always on top" : "永遠置頂"))

            Button(action: {
                Task { await store.refresh() }
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(primaryText.opacity(0.75))
                    .rotationEffect(.degrees(store.isLoading ? 360 : 0))
                    .animation(store.isLoading ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.isLoading)
                    .frame(width: 24, height: 24)
                    .background(subtleFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(isEN ? "Refresh now" : "立即重新整理")

            Button(action: { onOpenSettings() }) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(primaryText.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .background(subtleFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(isEN ? "Settings" : "設定")
        }
    }

    private var subtitleText: String {
        if !store.isUsingLiveData {
            return isEN ? "Open Settings to connect sp_dc" : "點擊齒輪設定 sp_dc 以連線真實資料"
        }
        if store.config.favoriteOnlyMode, store.config.favoriteFriendURI != nil {
            return isEN ? "Favorite friend only" : "愛心好友模式（僅顯示置頂）"
        }
        return isEN ? "Synced with Spotify" : "即時同步好友播放狀態"
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(.orange)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundColor(primaryText.opacity(0.9))
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.18))
    }

    private var emptyView: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: store.config.favoriteOnlyMode ? "heart.slash" : "person.2.slash")
                .font(.system(size: 28))
                .foregroundColor(secondaryText.opacity(0.7))
            Text(store.config.favoriteOnlyMode
                 ? (isEN ? "No favorite friend pinned" : "尚未設定愛心好友")
                 : (isEN ? "No friend activity yet" : "目前沒有好友動態"))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(primaryText.opacity(0.85))
            Text(store.config.favoriteOnlyMode
                 ? (isEN ? "Disable Favorite-only mode to pick a friend" : "關閉愛心好友模式後，點選好友旁的愛心即可置頂")
                 : (isEN ? "Make sure listening activity sharing is enabled" : "請確認你與好友皆已開啟「分享聆聽動態」"))
                .font(.system(size: 11))
                .foregroundColor(secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var footerView: some View {
        HStack {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.isUsingLiveData ? spotifyGreen : Color.orange)
                    .frame(width: 6, height: 6)
                if let updated = store.lastUpdated {
                    Text(isEN
                         ? "Updated \(Self.timeFormatter.string(from: updated))"
                         : "更新於 \(Self.timeFormatter.string(from: updated))")
                        .font(.system(size: 10))
                        .foregroundColor(secondaryText)
                } else {
                    Text(isEN ? "Waiting..." : "等待更新")
                        .font(.system(size: 10))
                        .foregroundColor(secondaryText)
                }
            }

            Spacer()

            Text(isEN ? "Click a track to open" : "點擊歌曲以在 Spotify 開啟")
                .font(.system(size: 9.5))
                .foregroundColor(secondaryText.opacity(0.8))
                .lineLimit(1)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

struct FriendRowView: View {
    let friend: FriendActivity
    let index: Int
    let accentColor: Color
    let isDark: Bool
    let language: AppLanguage
    let referenceDate: Date
    let isFavorite: Bool
    let onToggleFavorite: () -> Void
    @ObservedObject private var hoverState = HoverState()

    private static let palette: [Color] = [
        Color(red: 0.16, green: 0.62, blue: 0.45),
        Color(red: 0.24, green: 0.45, blue: 0.85),
        Color(red: 0.72, green: 0.34, blue: 0.62),
        Color(red: 0.85, green: 0.46, blue: 0.22),
        Color(red: 0.32, green: 0.56, blue: 0.72)
    ]

    private let heartColor = Color(red: 1.0, green: 0.35, blue: 0.48)
    private var primaryText: Color { isDark ? .white : Color(white: 0.10) }
    private var secondaryText: Color { isDark ? .white.opacity(0.58) : Color.black.opacity(0.58) }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: {
                if let url = friend.trackOpenURL {
                    NSWorkspace.shared.open(url)
                }
            }) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        avatarView
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())

                        if friend.isListeningNow {
                            Circle()
                                .fill(accentColor)
                                .frame(width: 10, height: 10)
                                .overlay(
                                    Circle()
                                        .stroke(isDark ? Color.black.opacity(0.7) : Color.white, lineWidth: 1.5)
                                )
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: friend.isListeningNow)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(friend.userName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(primaryText)
                                .lineLimit(1)

                            Spacer()

                            if friend.isListeningNow {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 9, weight: .bold))
                                    Text(friend.lastPlayedStatusText(language: language, now: referenceDate))
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundColor(accentColor)
                                .transition(.opacity)
                            } else {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 8.5))
                                    Text(friend.lastPlayedStatusText(language: language, now: referenceDate))
                                        .font(.system(size: 9.5))
                                }
                                .foregroundColor(secondaryText)
                                .transition(.opacity)
                            }
                        }

                        Text(friend.trackName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(primaryText.opacity(friend.isListeningNow ? 0.95 : 0.84))
                            .lineLimit(1)
                            .id("track-\(friend.trackURI)")
                            .transition(.opacity)

                        if !friend.artistName.isEmpty || !friend.albumName.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 8.5))
                                    .foregroundColor(secondaryText.opacity(0.8))
                                Text(friend.albumName.isEmpty ? friend.artistName : "\(friend.artistName) • \(friend.albumName)")
                                    .font(.system(size: 10))
                                    .foregroundColor(secondaryText)
                                    .lineLimit(1)
                            }
                            .id("meta-\(friend.trackURI)")
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.28), value: friend.trackURI)

                    albumThumbnail
                        .id("art-\(friend.trackURI)")
                        .transition(.opacity)
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .animation(.easeInOut(duration: 0.28), value: friend.trackURI)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(isFavorite ? heartColor : primaryText.opacity(hoverState.isHovered ? 0.55 : 0.25))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(isFavorite
                  ? (language == .en ? "Unpin from menu bar" : "取消狀態列愛心好友")
                  : (language == .en ? "Pin to menu bar" : "設為狀態列愛心好友"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isDark
                      ? Color.white.opacity(hoverState.isHovered ? 0.13 : 0.055)
                      : Color.black.opacity(hoverState.isHovered ? 0.08 : 0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isFavorite
                        ? heartColor.opacity(0.40)
                        : (isDark
                           ? Color.white.opacity(hoverState.isHovered ? 0.18 : 0.05)
                           : Color.black.opacity(hoverState.isHovered ? 0.14 : 0.06)),
                    lineWidth: 0.75
                )
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoverState.isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        if let urlStr = friend.avatarURL, let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    initialsFallback
                }
            }
        } else {
            initialsFallback
        }
    }

    private var initialsFallback: some View {
        let color = Self.palette[index % Self.palette.count]
        return ZStack {
            LinearGradient(
                colors: [color, color.opacity(0.65)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(friend.userInitials)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
        }
    }

    @ViewBuilder
    private var albumThumbnail: some View {
        if let urlStr = friend.albumImageURL, let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    albumPlaceholder
                }
            }
        } else {
            albumPlaceholder
        }
    }

    private var albumPlaceholder: some View {
        let color = Self.palette[(index + 2) % Self.palette.count]
        return ZStack {
            LinearGradient(
                colors: [color.opacity(0.85), Color.black.opacity(0.75)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note.list")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.8))
        }
    }
}
