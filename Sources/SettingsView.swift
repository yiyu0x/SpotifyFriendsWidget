import SwiftUI
import AppKit
import ServiceManagement
import UserNotifications

final class SettingsDraft: ObservableObject {
    @Published var cookieInput: String
    @Published var refreshInterval: Int
    @Published var alwaysOnTop: Bool
    @Published var useDemoMode: Bool
    @Published var showCompanionInMenuBar: Bool
    @Published var favoriteOnlyMode: Bool
    @Published var notifyOnFavoriteStart: Bool
    @Published var launchAtLogin: Bool
    @Published var appearance: AppAppearance
    @Published var widgetOpacity: Double
    @Published var language: AppLanguage
    @Published var showCookie: Bool = false
    @Published var showAdvanced: Bool = false
    @Published var helperMessage: String? = nil

    init(config: AppConfig) {
        self.cookieInput = config.spDcCookie
        self.refreshInterval = config.refreshIntervalSeconds
        self.alwaysOnTop = config.alwaysOnTop
        self.useDemoMode = config.useDemoMode
        self.showCompanionInMenuBar = config.showCompanionInMenuBar
        self.favoriteOnlyMode = config.favoriteOnlyMode
        self.notifyOnFavoriteStart = config.notifyOnFavoriteStart
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        self.appearance = config.appearance
        self.widgetOpacity = config.widgetOpacity
        self.language = config.language
    }

    static func cleanSpDc(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = value.range(of: "sp_dc=") {
            value = String(value[range.upperBound...])
        }
        if let semi = value.firstIndex(of: ";") {
            value = String(value[..<semi])
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'\n\r\t"))
    }
}

struct SettingsView: View {
    @ObservedObject var store: SpotifyFriendsStore
    @ObservedObject private var draft: SettingsDraft
    var onClose: () -> Void
    var onApplyPin: (Bool) -> Void
    var onApplyAppearance: (AppAppearance) -> Void
    var onPreviewOpacity: (Double) -> Void
    var onLanguageChange: (AppLanguage) -> Void
    var onOpenSpotifyLogin: (AppLanguage, @escaping (String) -> Void) -> Void

    private let spotifyGreen = Color(red: 0.114, green: 0.725, blue: 0.329)
    private var isEN: Bool { draft.language == .en }

    init(
        store: SpotifyFriendsStore,
        onClose: @escaping () -> Void,
        onApplyPin: @escaping (Bool) -> Void,
        onApplyAppearance: @escaping (AppAppearance) -> Void,
        onPreviewOpacity: @escaping (Double) -> Void,
        onLanguageChange: @escaping (AppLanguage) -> Void,
        onOpenSpotifyLogin: @escaping (AppLanguage, @escaping (String) -> Void) -> Void
    ) {
        self.store = store
        self.draft = SettingsDraft(config: store.config)
        self.onClose = onClose
        self.onApplyPin = onApplyPin
        self.onApplyAppearance = onApplyAppearance
        self.onPreviewOpacity = onPreviewOpacity
        self.onLanguageChange = onLanguageChange
        self.onOpenSpotifyLogin = onOpenSpotifyLogin
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Header (clean title only, no Done button)
                    Text(isEN ? "Settings" : "設定")
                        .font(.system(size: 18, weight: .bold))
                        .padding(.bottom, 2)

                    // Account / Connection section
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(hasCookie && !draft.useDemoMode ? spotifyGreen : Color.orange)
                                .frame(width: 8, height: 8)
                            Text(connectionStatusText)
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Button(action: startWebLogin) {
                                HStack(spacing: 6) {
                                    Image(systemName: "person.crop.circle.badge.checkmark")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(hasCookie
                                         ? (isEN ? "Re-login to Spotify" : "重新登入 Spotify")
                                         : (isEN ? "Sign in with Spotify" : "登入 Spotify"))
                                        .font(.system(size: 12.5, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(spotifyGreen)

                            if hasCookie {
                                Button(isEN ? "Sign Out" : "登出") {
                                    draft.cookieInput = ""
                                    draft.useDemoMode = true
                                    draft.helperMessage = isEN ? "Signed out and switched to Demo Mode" : "已登出並切回預覽模式"
                                    applyChanges(closeAfter: false)
                                }
                                .foregroundColor(.red)
                            }
                        }

                        Text(isEN
                             ? "Opens Spotify's official login window. Once signed in, your session connects automatically and is saved only on this Mac."
                             : "會開啟 Spotify 官方登入視窗，登入成功後自動連線好友動態並關閉視窗，憑證僅儲存在本機。")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let msg = draft.helperMessage {
                            Text(msg)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(spotifyGreen)
                        }
                    }
                    .padding(12)
                    .background(sectionBackground)

                    // General pickers section
                    VStack(spacing: 0) {
                        pickerRow(title: isEN ? "Appearance" : "外觀主題") {
                            Picker("", selection: $draft.appearance) {
                                ForEach(AppAppearance.allCases) { mode in
                                    Text(mode.displayName(language: draft.language)).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .fixedSize()
                        }

                        Divider().padding(.leading, 12)

                        HStack(spacing: 12) {
                            Text(isEN ? "Widget Opacity" : "Widget 透明度")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            Slider(value: $draft.widgetOpacity, in: 0.25...1.0, step: 0.25)
                                .frame(width: 150)
                                .onChange(of: draft.widgetOpacity) { newValue in
                                    onPreviewOpacity(newValue)
                                }
                            Text("\(Int((draft.widgetOpacity * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 38, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)

                        Divider().padding(.leading, 12)

                        pickerRow(title: isEN ? "Language" : "介面語言") {
                            Picker("", selection: $draft.language) {
                                ForEach(AppLanguage.allCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .fixedSize()
                        }

                        Divider().padding(.leading, 12)

                        pickerRow(title: isEN ? "Refresh Interval" : "自動更新頻率") {
                            Picker("", selection: $draft.refreshInterval) {
                                Text(isEN ? "30s" : "30 秒").tag(30)
                                Text(isEN ? "1 min" : "1 分鐘").tag(60)
                                Text(isEN ? "2 min" : "2 分鐘").tag(120)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .fixedSize()
                        }
                    }
                    .background(sectionBackground)

                    // Behavior toggles section (labels left, switches right)
                    VStack(spacing: 0) {
                        toggleRow(
                            title: isEN ? "Always on top" : "永遠置頂",
                            subtitle: isEN ? "Keep widget above other windows" : "不被其他視窗遮擋",
                            isOn: $draft.alwaysOnTop
                        )

                        Divider().padding(.leading, 12)

                        toggleRow(
                            title: isEN ? "Menu bar companion" : "狀態列愛心好友動態",
                            subtitle: isEN ? "Show favorite friend's avatar & album art" : "顯示置頂好友的頭貼與正在播放專輯封面",
                            isOn: $draft.showCompanionInMenuBar
                        )

                        Divider().padding(.leading, 12)

                        toggleRow(
                            title: isEN ? "Favorite-only mode" : "愛心好友模式",
                            subtitle: isEN ? "Hide other friends and shrink widget" : "只顯示愛心好友並自動縮放成精巧尺寸",
                            isOn: $draft.favoriteOnlyMode
                        )

                        Divider().padding(.leading, 12)

                        VStack(alignment: .leading, spacing: 4) {
                            toggleRow(
                                title: isEN ? "Notify when favorite starts listening" : "愛心好友開始聽歌時通知",
                                subtitle: isEN ? "Send a macOS notification when they go from idle to playing (default: On)" : "當置頂好友從待機切換成正在聽時跳出通知（預設開啟）",
                                isOn: $draft.notifyOnFavoriteStart
                            )
                            HStack {
                                Button(isEN ? "Send Test Notification" : "發送測試通知") {
                                    sendTestNotification()
                                }
                                .font(.system(size: 11))
                                .buttonStyle(.link)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                        }

                        Divider().padding(.leading, 12)

                        toggleRow(
                            title: isEN ? "Launch at Login" : "開機自動啟動",
                            subtitle: launchAtLoginStatusText,
                            isOn: $draft.launchAtLogin
                        )

                        Divider().padding(.leading, 12)

                        toggleRow(
                            title: isEN ? "Demo Mode" : "預覽模式",
                            subtitle: isEN ? "Show sample friends for testing" : "顯示範例好友資料（方便測試狀態列膠囊）",
                            isOn: $draft.useDemoMode
                        )
                    }
                    .background(sectionBackground)

                    // Advanced manual cookie section
                    DisclosureGroup(
                        isEN ? "Advanced (manual sp_dc cookie)" : "進階設定（手動貼上 sp_dc）",
                        isExpanded: $draft.showAdvanced
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("sp_dc Cookie")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Spacer()
                                Button(draft.showCookie ? (isEN ? "Hide" : "隱藏") : (isEN ? "Show" : "顯示")) {
                                    draft.showCookie.toggle()
                                }
                                .font(.system(size: 11))
                                .buttonStyle(.link)
                            }

                            HStack(spacing: 6) {
                                if draft.showCookie {
                                    TextField(isEN ? "Paste sp_dc value..." : "在此貼上 sp_dc 值...", text: $draft.cookieInput)
                                        .textFieldStyle(.roundedBorder)
                                } else {
                                    SecureField(isEN ? "Paste sp_dc value..." : "在此貼上 sp_dc 值...", text: $draft.cookieInput)
                                        .textFieldStyle(.roundedBorder)
                                }

                                Button(isEN ? "Paste" : "貼上") {
                                    pasteFromClipboard()
                                }
                                .buttonStyle(.bordered)
                            }

                            Button(action: copyQuickSetupCommand) {
                                Label(isEN ? "Copy Terminal Setup Command" : "複製終端機設定指令", systemImage: "terminal")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.link)
                        }
                        .padding(.top, 8)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 4)
                }
                .padding(18)
            }

            Divider()

            // Footer action bar: Cancel + Apply aligned right
            HStack(spacing: 10) {
                Spacer()
                Button(isEN ? "Cancel" : "取消") {
                    onPreviewOpacity(store.config.widgetOpacity)
                    onClose()
                }
                .keyboardShortcut(.cancelAction)

                Button(isEN ? "Apply" : "套用") {
                    applyChanges(closeAfter: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(spotifyGreen)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 470, height: 560)
    }

    private var sectionBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(NSColor.controlBackgroundColor))
    }

    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var hasCookie: Bool {
        !SettingsDraft.cleanSpDc(draft.cookieInput).isEmpty
    }

    private var connectionStatusText: String {
        if draft.useDemoMode {
            return isEN ? "Demo Mode (sample data)" : "目前為預覽模式（範例資料）"
        }
        if hasCookie {
            return isEN ? "Connected to Spotify" : "已連線至 Spotify"
        }
        return isEN ? "Not signed in yet" : "尚未登入 Spotify"
    }

    private func startWebLogin() {
        onOpenSpotifyLogin(draft.language) { captured in
            draft.cookieInput = captured
            draft.useDemoMode = false
            draft.helperMessage = isEN
                ? "Signed in successfully! Syncing Friend Activity…"
                : "登入成功！正在同步好友動態…"
            applyChanges(closeAfter: false)
        }
    }

    private var launchAtLoginStatusText: String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return isEN ? "Currently enabled — starts automatically at login" : "目前狀態：已開啟（登入 macOS 時自動啟動）"
        case .requiresApproval:
            return isEN ? "Approval required in System Settings → General → Login Items" : "需前往「系統設定 → 一般 → 登入項目」允許"
        default:
            return isEN ? "Currently off (default) — turn on to launch at login" : "目前狀態：已關閉（預設）"
        }
    }

    private func sendTestNotification() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            DispatchQueue.main.async {
                guard granted else {
                    self.draft.helperMessage = self.isEN
                        ? "Notification permission denied. Enable it in System Settings → Notifications."
                        : "未取得通知權限，請到「系統設定 → 通知」開啟。"
                    return
                }
                let friend = self.store.favoriteFriend ?? DemoData.makeFriends().first!
                let content = UNMutableNotificationContent()
                content.title = self.isEN
                    ? "\(friend.userName) started listening"
                    : "\(friend.userName) 開始聽歌了"
                let artistPart = friend.artistName.isEmpty ? "" : " · \(friend.artistName)"
                content.body = "♫ \(friend.trackName)\(artistPart)"
                content.sound = .default
                content.userInfo = ["trackURI": friend.trackURI]
                let req = UNNotificationRequest(
                    identifier: "test-\(UUID().uuidString)",
                    content: content,
                    trigger: nil
                )
                UNUserNotificationCenter.current().add(req) { err in
                    DispatchQueue.main.async {
                        if let err = err {
                            self.draft.helperMessage = self.isEN ? "Failed: \(err.localizedDescription)" : "發送失敗：\(err.localizedDescription)"
                        } else {
                            self.draft.helperMessage = self.isEN ? "Test notification sent!" : "已發送測試通知！"
                        }
                    }
                }
            }
        }
    }

    private func applyChanges(closeAfter: Bool) {
        let cleaned = SettingsDraft.cleanSpDc(draft.cookieInput)
        let updated = AppConfig(
            spDcCookie: cleaned,
            refreshIntervalSeconds: draft.refreshInterval,
            alwaysOnTop: draft.alwaysOnTop,
            useDemoMode: cleaned.isEmpty ? true : draft.useDemoMode,
            showOfflineHistory: true,
            language: draft.language,
            favoriteFriendURI: store.config.favoriteFriendURI,
            showCompanionInMenuBar: draft.showCompanionInMenuBar,
            favoriteOnlyMode: draft.favoriteOnlyMode,
            appearance: draft.appearance,
            notifyOnFavoriteStart: draft.notifyOnFavoriteStart,
            widgetOpacity: draft.widgetOpacity
        )

        if draft.notifyOnFavoriteStart {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }

        do {
            if draft.launchAtLogin {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            print("Launch at Login update failed: \(error)")
        }

        store.updateConfig(updated, forceRefresh: true)
        onApplyPin(draft.alwaysOnTop)
        onApplyAppearance(draft.appearance)
        onLanguageChange(draft.language)
        if closeAfter {
            onClose()
        }
    }

    private func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else {
            draft.helperMessage = isEN ? "Clipboard is empty" : "剪貼簿目前是空的"
            return
        }
        let cleaned = SettingsDraft.cleanSpDc(raw)
        guard !cleaned.isEmpty else {
            draft.helperMessage = isEN ? "Clipboard text is empty" : "剪貼簿內容無法識別"
            return
        }
        draft.cookieInput = cleaned
        draft.useDemoMode = false
        draft.helperMessage = isEN ? "Pasted sp_dc (\(cleaned.count) chars)" : "已貼上 sp_dc（共 \(cleaned.count) 字元）"
    }

    private func copyQuickSetupCommand() {
        let cmd = """
        mkdir -p ~/.config/spotify-friends-widget && printf "Paste sp_dc: " && read -rs SP && echo && python3 -c 'import json,sys,os; p=os.path.expanduser("~/.config/spotify-friends-widget/config.json"); cfg=json.load(open(p)) if os.path.exists(p) else {"refreshIntervalSeconds":60,"alwaysOnTop":True,"showOfflineHistory":True,"language":"zh-Hant"}; raw=sys.argv[1].strip(); raw=raw.split("sp_dc=",1)[1] if "sp_dc=" in raw else raw; raw=raw.split(";",1)[0].strip(" \\"'"); cfg["spDcCookie"]=raw; cfg["useDemoMode"]=False; json.dump(cfg,open(p,"w"),indent=2); os.chmod(p,0o600)' "$SP" && killall SpotifyFriendsWidget 2>/dev/null; open /Applications/SpotifyFriendsWidget.app
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        draft.helperMessage = isEN
            ? "Copied command! Paste it into Terminal."
            : "已複製設定指令！直接貼到終端機執行即可。"
    }
}
