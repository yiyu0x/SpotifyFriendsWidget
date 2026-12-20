import Foundation

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case zhHant = "zh-Hant"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }
}

enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .system: return language == .en ? "System" : "跟隨系統"
        case .light: return language == .en ? "Light" : "淺色"
        case .dark: return language == .en ? "Dark" : "深色"
        }
    }
}

struct NowPlayingTrack: Equatable {
    let title: String
    let artist: String
    let album: String
    let trackURI: String
    let artworkURL: String?
    let isPlaying: Bool

    var openURL: URL? {
        if let url = URL(string: trackURI), !trackURI.isEmpty {
            return url
        }
        return nil
    }
}

struct FriendActivity: Identifiable, Hashable {
    let id: String
    let userName: String
    let userURI: String
    let avatarURL: String?
    let trackName: String
    let trackURI: String
    let artistName: String
    let albumName: String
    let albumImageURL: String?
    let timestampMs: Int64
    var isPlayingOverride: Bool? = nil
    var contextName: String = ""
    var contextURI: String? = nil

    var isListeningNow: Bool {
        if let override = isPlayingOverride {
            return override
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return (nowMs - timestampMs) < 5 * 60 * 1000
    }

    func relativeTimeText(language: AppLanguage, now: Date = Date()) -> String {
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let diffSec = max(0, (nowMs - timestampMs) / 1000)
        switch language {
        case .zhHant:
            if diffSec < 180 { return "正在聽" }
            if diffSec < 3600 { return "\(diffSec / 60) 分鐘前" }
            if diffSec < 86400 { return "\(diffSec / 3600) 小時前" }
            let days = max(1, Int((Double(diffSec) / 86400.0).rounded()))
            return "\(days) 天前"
        case .en:
            if diffSec < 180 { return "Listening" }
            if diffSec < 3600 { return "\(diffSec / 60)m ago" }
            if diffSec < 86400 { return "\(diffSec / 3600)h ago" }
            let days = max(1, Int((Double(diffSec) / 86400.0).rounded()))
            return "\(days)d ago"
        }
    }

    func lastPlayedStatusText(language: AppLanguage, now: Date = Date()) -> String {
        if isListeningNow {
            return language == .en ? "Listening" : "正在聽"
        }
        let rel = relativeTimeText(language: language, now: now)
        return language == .en ? rel : "\(rel)播放"
    }

    var trackOpenURL: URL? {
        if trackURI.hasPrefix("spotify:track:") {
            let trackId = String(trackURI.dropFirst("spotify:track:".count))
            return URL(string: "spotify:track:\(trackId)")
        }
        return URL(string: trackURI)
    }

    var trackShareURL: URL? {
        if trackURI.hasPrefix("spotify:track:") {
            let trackId = String(trackURI.dropFirst("spotify:track:".count))
            var comps = URLComponents()
            comps.scheme = "https"
            comps.host = "open.spotify.com"
            comps.path = "/track/\(trackId)"
            return comps.url
        }
        return nil
    }

    var contextOpenURL: URL? {
        guard let uri = contextURI, !uri.isEmpty else { return nil }
        return URL(string: uri)
    }

    var userInitials: String {
        let parts = userName.split(separator: " ").filter { !$0.isEmpty }
        if parts.count >= 2 {
            return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
        }
        return String(userName.prefix(2)).uppercased()
    }
}

struct SpotifyBuddylistResponse: Decodable {
    let friends: [BuddyEntry]

    struct BuddyEntry: Decodable {
        let timestamp: Int64
        let user: BuddyUser
        let track: BuddyTrack
    }

    struct BuddyUser: Decodable {
        let uri: String
        let name: String
        let imageUrl: String?
    }

    struct BuddyTrack: Decodable {
        let uri: String
        let name: String
        let imageUrl: String?
        let album: NamedRef?
        let artist: NamedRef?
        let context: ContextRef?
    }

    struct NamedRef: Decodable {
        let uri: String?
        let name: String
    }

    struct ContextRef: Decodable {
        let uri: String?
        let name: String?
    }
}

struct ListeningActivityFeedResponse: Decodable {
    let entities: [FeedEntity]

    struct FeedEntity: Decodable {
        let userEntity: EntityPayload?
        let followEntity: EntityPayload?
    }

    struct EntityPayload: Decodable {
        let uri: String
        let activity: ActivityPayload?
    }

    struct ActivityPayload: Decodable {
        let entityUri: String?
        let contextUri: String?
        let isPlaying: Bool?
        let timestamp: String?
    }
}

struct AppConfig: Codable {
    var spDcCookie: String
    var refreshIntervalSeconds: Int
    var alwaysOnTop: Bool
    var useDemoMode: Bool
    var showOfflineHistory: Bool
    var language: AppLanguage
    var favoriteFriendURI: String?
    var showCompanionInMenuBar: Bool
    var favoriteOnlyMode: Bool
    var appearance: AppAppearance
    var notifyOnFavoriteStart: Bool
    var widgetOpacity: Double

    static let `default` = AppConfig(
        spDcCookie: "",
        refreshIntervalSeconds: 60,
        alwaysOnTop: true,
        useDemoMode: true,
        showOfflineHistory: true,
        language: .zhHant,
        favoriteFriendURI: nil,
        showCompanionInMenuBar: true,
        favoriteOnlyMode: false,
        appearance: .system,
        notifyOnFavoriteStart: true,
        widgetOpacity: 1.0
    )

    init(
        spDcCookie: String,
        refreshIntervalSeconds: Int,
        alwaysOnTop: Bool,
        useDemoMode: Bool,
        showOfflineHistory: Bool = true,
        language: AppLanguage = .zhHant,
        favoriteFriendURI: String? = nil,
        showCompanionInMenuBar: Bool = true,
        favoriteOnlyMode: Bool = false,
        appearance: AppAppearance = .system,
        notifyOnFavoriteStart: Bool = true,
        widgetOpacity: Double = 1.0
    ) {
        self.spDcCookie = spDcCookie
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.alwaysOnTop = alwaysOnTop
        self.useDemoMode = useDemoMode
        self.showOfflineHistory = showOfflineHistory
        self.language = language
        self.favoriteFriendURI = favoriteFriendURI
        self.showCompanionInMenuBar = showCompanionInMenuBar
        self.favoriteOnlyMode = favoriteOnlyMode
        self.appearance = appearance
        self.notifyOnFavoriteStart = notifyOnFavoriteStart
        self.widgetOpacity = min(max(widgetOpacity, 0.25), 1.0)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.spDcCookie = try container.decodeIfPresent(String.self, forKey: .spDcCookie) ?? ""
        self.refreshIntervalSeconds = try container.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds) ?? 60
        self.alwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? true
        self.useDemoMode = try container.decodeIfPresent(Bool.self, forKey: .useDemoMode) ?? true
        self.showOfflineHistory = try container.decodeIfPresent(Bool.self, forKey: .showOfflineHistory) ?? true
        self.language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .zhHant
        self.favoriteFriendURI = try container.decodeIfPresent(String.self, forKey: .favoriteFriendURI)
        self.showCompanionInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showCompanionInMenuBar) ?? true
        self.favoriteOnlyMode = try container.decodeIfPresent(Bool.self, forKey: .favoriteOnlyMode) ?? false
        self.appearance = try container.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        self.notifyOnFavoriteStart = try container.decodeIfPresent(Bool.self, forKey: .notifyOnFavoriteStart) ?? true
        let decodedOpacity = try container.decodeIfPresent(Double.self, forKey: .widgetOpacity) ?? 1.0
        self.widgetOpacity = min(max(decodedOpacity, 0.25), 1.0)
    }
}

enum DemoData {
    static func makeMyNowPlaying() -> NowPlayingTrack {
        NowPlayingTrack(
            title: "晴天",
            artist: "周杰倫 Jay Chou",
            album: "葉惠美",
            trackURI: "spotify:search:周杰倫%20晴天",
            artworkURL: nil,
            isPlaying: true
        )
    }

    static func makeFriends() -> [FriendActivity] {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return [
            FriendActivity(
                id: "demo-1",
                userName: "Yu-Ting Lin",
                userURI: "spotify:user:demo1",
                avatarURL: nil,
                trackName: "如果可以",
                trackURI: "spotify:search:如果可以",
                artistName: "韋禮安 WeiBird",
                albumName: "如果可以",
                albumImageURL: nil,
                timestampMs: nowMs - 45_000,
                isPlayingOverride: true,
                contextName: "華語深夜單曲循環",
                contextURI: "spotify:search:華語深夜單曲循環"
            ),
            FriendActivity(
                id: "demo-2",
                userName: "Kevin Chen",
                userURI: "spotify:user:demo2",
                avatarURL: nil,
                trackName: "アイドル (Idol)",
                trackURI: "spotify:search:YOASOBI%20Idol",
                artistName: "YOASOBI",
                albumName: "THE BOOK 3",
                albumImageURL: nil,
                timestampMs: nowMs - 110_000,
                isPlayingOverride: true,
                contextName: "J-Pop Hits 2026",
                contextURI: "spotify:search:J-Pop%20Hits"
            ),
            FriendActivity(
                id: "demo-3",
                userName: "Mina Wu",
                userURI: "spotify:user:demo3",
                avatarURL: nil,
                trackName: "Die With A Smile",
                trackURI: "spotify:search:Die%20With%20A%20Smile",
                artistName: "Lady Gaga, Bruno Mars",
                albumName: "Die With A Smile",
                albumImageURL: nil,
                timestampMs: nowMs - 8 * 60 * 1000,
                isPlayingOverride: false
            ),
            FriendActivity(
                id: "demo-4",
                userName: "Jason Chang",
                userURI: "spotify:user:demo4",
                avatarURL: nil,
                trackName: "帶你去找夜生活",
                trackURI: "spotify:search:告五人%20帶你去找夜生活",
                artistName: "告五人 Accusefive",
                albumName: "運氣來得若有似無",
                albumImageURL: nil,
                timestampMs: nowMs - 24 * 60 * 1000,
                isPlayingOverride: false
            ),
            FriendActivity(
                id: "demo-5",
                userName: "Chloe Hsu",
                userURI: "spotify:user:demo5",
                avatarURL: nil,
                trackName: "APT.",
                trackURI: "spotify:search:ROSÉ%20APT",
                artistName: "ROSÉ & Bruno Mars",
                albumName: "rosie",
                albumImageURL: nil,
                timestampMs: nowMs - 2 * 3600 * 1000,
                isPlayingOverride: false
            )
        ]
    }
}
