import Foundation
import Combine
import AppKit

@MainActor
final class SpotifyFriendsStore: ObservableObject {
    @Published var friends: [FriendActivity] = DemoData.makeFriends()
    @Published var myNowPlaying: NowPlayingTrack? = nil
    @Published var config: AppConfig
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil
    @Published var lastUpdated: Date? = nil
    @Published var isUsingLiveData: Bool = false

    private var cachedAccessToken: String?
    private var cachedTokenExpiryMs: Int64 = 0
    private var cachedSecretDict: [String: [Int]]?
    private var cachedSecretFetchedAt: Date?
    private var profileCache: [String: (name: String, avatarURL: String?)] = [:]
    private var trackCache: [String: (name: String, artist: String, album: String, imageURL: String?)] = [:]
    private var contextCache: [String: String] = [:]
    private var timer: Timer?
    private var nowPlayingTimer: Timer?

    var activeListenerCount: Int {
        friends.filter { $0.isListeningNow }.count
    }

    var favoriteFriend: FriendActivity? {
        guard let uri = config.favoriteFriendURI, !uri.isEmpty else { return nil }
        return friends.first { $0.userURI == uri }
    }

    var displayedFriends: [FriendActivity] {
        if config.favoriteOnlyMode, let uri = config.favoriteFriendURI, !uri.isEmpty {
            let matched = friends.filter { $0.userURI == uri }
            if !matched.isEmpty {
                return matched
            }
        }
        if config.showOfflineHistory {
            return friends
        }
        return friends.filter { $0.isListeningNow }
    }

    private static let configURL: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/spotify-friends-widget/config.json")
    }()

    private static let secretDictURLs: [URL] = {
        let specs: [(String, String)] = [
            ("raw.githubusercontent.com", "/xyloflake/spot-secrets-go/refs/heads/main/secrets/secretDict.json"),
            ("code.thetadev.de", "/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json"),
            ("git.gay", "/thereallo/totp-secrets/raw/branch/main/secrets/secretDict.json")
        ]
        return specs.compactMap { host, path in
            var c = URLComponents()
            c.scheme = "https"
            c.host = host
            c.path = path
            return c.url
        }
    }()
    private static let secretCacheURL: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/spotify-friends-widget/secretDict.json")
    }()
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    init() {
        self.config = Self.loadConfig()
        if !config.useDemoMode && !config.spDcCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await refresh() }
        } else {
            self.friends = DemoData.makeFriends()
            self.lastUpdated = Date()
            self.isUsingLiveData = false
        }
        startTimer()
        startNowPlayingTimer()
        Task { await refreshLocalNowPlaying() }
    }

    func setShowOfflineHistory(_ show: Bool) {
        var newConfig = config
        newConfig.showOfflineHistory = show
        updateConfig(newConfig, forceRefresh: false)
    }

    func setFavoriteOnlyMode(_ enabled: Bool) {
        var newConfig = config
        newConfig.favoriteOnlyMode = enabled
        updateConfig(newConfig, forceRefresh: false)
    }

    func toggleFavoriteFriend(_ userURI: String) {
        var newConfig = config
        if newConfig.favoriteFriendURI == userURI {
            newConfig.favoriteFriendURI = nil
            newConfig.favoriteOnlyMode = false
        } else {
            newConfig.favoriteFriendURI = userURI
        }
        updateConfig(newConfig, forceRefresh: false)
    }

    func startNowPlayingTimer() {
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshLocalNowPlaying()
            }
        }
    }

    func refreshLocalNowPlaying() async {
        if config.useDemoMode {
            let local = await Task.detached(priority: .utility) {
                Self.querySpotifyDesktopNowPlaying()
            }.value
            self.myNowPlaying = local ?? DemoData.makeMyNowPlaying()
            return
        }

        let local = await Task.detached(priority: .utility) {
            Self.querySpotifyDesktopNowPlaying()
        }.value
        self.myNowPlaying = local
    }

    func toggleLocalPlayPause() {
        Task.detached(priority: .userInitiated) {
            guard Self.isSpotifyAppRunning() else { return }
            _ = Self.runOsascript("tell application \"Spotify\" to playpause")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            Task { await self?.refreshLocalNowPlaying() }
        }
    }

    func playTrackOnSpotify(uri: String) {
        guard !uri.isEmpty else { return }
        if uri.hasPrefix("spotify:track:") {
            let escaped = uri.replacingOccurrences(of: "\"", with: "\\\"")
            Task.detached(priority: .userInitiated) {
                if !Self.isSpotifyAppRunning() {
                    let openProc = Process()
                    openProc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    openProc.arguments = ["-a", "Spotify"]
                    try? openProc.run()
                    openProc.waitUntilExit()
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
                _ = Self.runOsascript("tell application \"Spotify\" to play track \"\(escaped)\"")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                Task { await self?.refreshLocalNowPlaying() }
            }
        } else if let url = URL(string: uri) {
            NSWorkspace.shared.open(url)
        }
    }

    private nonisolated static func isSpotifyAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.spotify.client" || $0.localizedName == "Spotify"
        }
    }

    private nonisolated static func runOsascript(_ script: String) -> (output: String?, error: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
            process.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let outStr = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let errStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if process.terminationStatus == 0 {
                return (outStr, nil)
            }
            return (nil, errStr)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    private nonisolated static func querySpotifyDesktopNowPlaying() -> NowPlayingTrack? {
        guard isSpotifyAppRunning() else { return nil }
        let source = """
        tell application "Spotify"
            set pState to player state as string
            if pState is "stopped" then
                return "STOPPED"
            end if
            set tName to name of current track
            set tArtist to artist of current track
            set tAlbum to album of current track
            set tUrl to spotify url of current track
            set tArt to artwork url of current track
            return pState & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & tUrl & "|||" & tArt
        end tell
        """
        let result = runOsascript(source)
        guard let raw = result.output, !raw.isEmpty, raw != "STOPPED" else {
            return nil
        }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 5 else { return nil }
        let isPlaying = (parts[0].lowercased() == "playing")
        let art = parts.count >= 6 && !parts[5].isEmpty ? parts[5] : nil
        return NowPlayingTrack(
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            trackURI: parts[4],
            artworkURL: art,
            isPlaying: isPlaying
        )
    }

    func startTimer() {
        timer?.invalidate()
        let interval = TimeInterval(max(20, config.refreshIntervalSeconds))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    func updateConfig(_ newConfig: AppConfig, forceRefresh: Bool = true) {
        let cookieChanged = newConfig.spDcCookie != config.spDcCookie
        self.config = newConfig
        Self.saveConfig(newConfig)
        if cookieChanged {
            cachedAccessToken = nil
            cachedTokenExpiryMs = 0
        }
        startTimer()
        if forceRefresh {
            Task { await refresh() }
        }
    }

    func refresh() async {
        let cookie = config.spDcCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.useDemoMode || cookie.isEmpty {
            self.friends = DemoData.makeFriends()
            self.lastUpdated = Date()
            self.isUsingLiveData = false
            self.errorMessage = nil
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let token = try await fetchAccessTokenIfNeeded(spDc: cookie)
            let fetched = try await fetchBuddylist(accessToken: token)
            self.friends = fetched.sorted { $0.timestampMs > $1.timestampMs }
            self.lastUpdated = Date()
            self.isUsingLiveData = true
        } catch let err as SpotifyError {
            self.errorMessage = err.localizedDescription
            self.isUsingLiveData = false
        } catch {
            self.errorMessage = "無法連線至 Spotify：\(error.localizedDescription)"
            self.isUsingLiveData = false
        }
    }

    private func fetchAccessTokenIfNeeded(spDc: String) async throws -> String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let token = cachedAccessToken, nowMs + 60_000 < cachedTokenExpiryMs {
            return token
        }

        let (version, cipherBytes) = try await fetchLatestSecret()
        let serverTime = try await fetchServerTime()
        let localTime = Date().timeIntervalSince1970

        let secretBytes = SpotifyTOTP.deriveSecretBytes(from: cipherBytes)
        let totp = SpotifyTOTP.generateCode(secretBytes: secretBytes, unixTimestampSeconds: localTime)
        let totpServer = SpotifyTOTP.generateCode(secretBytes: secretBytes, unixTimestampSeconds: serverTime)

        var components = URLComponents(string: "https://open.spotify.com/api/token")!
        components.queryItems = [
            URLQueryItem(name: "reason", value: "init"),
            URLQueryItem(name: "productType", value: "web-player"),
            URLQueryItem(name: "totp", value: totp),
            URLQueryItem(name: "totpServer", value: totpServer),
            URLQueryItem(name: "totpVer", value: version)
        ]

        var request = URLRequest(url: components.url!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("sp_dc=\(spDc)", forHTTPHeaderField: "Cookie")
        request.setValue("https://open.spotify.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw SpotifyError.tokenFailed(statusCode: code)
        }

        struct TokenResponse: Decodable {
            let accessToken: String
            let accessTokenExpirationTimestampMs: Int64
            let isAnonymous: Bool?
        }

        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        if decoded.isAnonymous == true {
            throw SpotifyError.invalidCookie
        }
        self.cachedAccessToken = decoded.accessToken
        self.cachedTokenExpiryMs = decoded.accessTokenExpirationTimestampMs
        return decoded.accessToken
    }

    private func fetchServerTime() async throws -> TimeInterval {
        var request = URLRequest(url: URL(string: "https://open.spotify.com/api/server-time")!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return Date().timeIntervalSince1970
        }
        struct ServerTimeResponse: Decodable {
            let serverTime: TimeInterval
        }
        if let decoded = try? JSONDecoder().decode(ServerTimeResponse.self, from: data) {
            return decoded.serverTime
        }
        return Date().timeIntervalSince1970
    }

    private func fetchLatestSecret() async throws -> (version: String, bytes: [Int]) {
        if let dict = cachedSecretDict,
           let fetchedAt = cachedSecretFetchedAt,
           Date().timeIntervalSince(fetchedAt) < 6 * 3600,
           let best = Self.pickLatestSecret(from: dict) {
            return best
        }

        for url in Self.secretDictURLs {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let dict = try? JSONDecoder().decode([String: [Int]].self, from: data),
               let best = Self.pickLatestSecret(from: dict) {
                cachedSecretDict = dict
                cachedSecretFetchedAt = Date()
                try? data.write(to: Self.secretCacheURL, options: .atomic)
                return best
            }
        }

        // Offline/mirror-outage fallback: reuse last cached secretDict from disk
        if let data = try? Data(contentsOf: Self.secretCacheURL),
           let dict = try? JSONDecoder().decode([String: [Int]].self, from: data),
           let best = Self.pickLatestSecret(from: dict) {
            cachedSecretDict = dict
            cachedSecretFetchedAt = Date()
            return best
        }

        throw SpotifyError.secretUnavailable
    }

    private static func pickLatestSecret(from dict: [String: [Int]]) -> (String, [Int])? {
        let sorted = dict.compactMap { key, value -> (Int, String, [Int])? in
            guard let num = Int(key) else { return nil }
            return (num, key, value)
        }.sorted { $0.0 > $1.0 }
        guard let latest = sorted.first else { return nil }
        return (latest.1, latest.2)
    }

    private func fetchBuddylist(accessToken: String) async throws -> [FriendActivity] {
        // Primary: Spotify's newer listening-activity/v1/feed endpoint (POST)
        if let feedFriends = try? await fetchListeningActivityFeed(accessToken: accessToken),
           !feedFriends.isEmpty {
            return feedFriends
        }

        // Fallback: legacy presence-view/v1/buddylist endpoint (GET)
        var request = URLRequest(url: URL(string: "https://guc-spclient.spotify.com/presence-view/v1/buddylist")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://open.spotify.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SpotifyError.buddylistFailed(statusCode: -1)
        }
        if http.statusCode == 401 {
            cachedAccessToken = nil
            cachedTokenExpiryMs = 0
            throw SpotifyError.invalidCookie
        }
        guard http.statusCode == 200 else {
            throw SpotifyError.buddylistFailed(statusCode: http.statusCode)
        }

        let decoded = try JSONDecoder().decode(SpotifyBuddylistResponse.self, from: data)
        return decoded.friends.map { entry in
            FriendActivity(
                id: "\(entry.user.uri)-\(entry.timestamp)",
                userName: entry.user.name,
                userURI: entry.user.uri,
                avatarURL: entry.user.imageUrl,
                trackName: entry.track.name,
                trackURI: entry.track.uri,
                artistName: entry.track.artist?.name ?? "未知演出者",
                albumName: entry.track.album?.name ?? "",
                albumImageURL: entry.track.imageUrl,
                timestampMs: entry.timestamp,
                contextName: entry.track.context?.name ?? "",
                contextURI: entry.track.context?.uri
            )
        }
    }

    private func fetchListeningActivityFeed(accessToken: String) async throws -> [FriendActivity] {
        let feedURL = URL(string: "https://spclient.wg.spotify.com/listening-activity/v1/feed")!
        var request = URLRequest(url: feedURL)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SpotifyError.buddylistFailed(statusCode: -1)
        }
        if http.statusCode == 401 {
            cachedAccessToken = nil
            cachedTokenExpiryMs = 0
            throw SpotifyError.invalidCookie
        }
        guard http.statusCode == 200 else {
            throw SpotifyError.buddylistFailed(statusCode: http.statusCode)
        }

        let decoded = try JSONDecoder().decode(ListeningActivityFeedResponse.self, from: data)
        let feedEntities: [ListeningActivityFeedResponse.EntityPayload] = decoded.entities.compactMap {
            $0.followEntity ?? $0.userEntity
        }
        if feedEntities.isEmpty {
            return []
        }

        var results: [FriendActivity] = []
        for entity in feedEntities {
            guard let activity = entity.activity,
                  let trackURI = activity.entityUri else { continue }

            let userId = entity.uri.replacingOccurrences(of: "spotify:user:", with: "")
            let profile = await fetchUserProfile(userId: userId, accessToken: accessToken)

            let trackId = trackURI.replacingOccurrences(of: "spotify:track:", with: "")
            let trackInfo = await fetchTrackInfo(trackId: trackId, accessToken: accessToken)
            let contextName = await fetchContextName(
                contextURI: activity.contextUri,
                trackInfo: trackInfo,
                accessToken: accessToken
            )

            let tsMs = Self.parseISO8601Ms(activity.timestamp) ?? Int64(Date().timeIntervalSince1970 * 1000)

            results.append(
                FriendActivity(
                    id: "\(entity.uri)-\(tsMs)",
                    userName: profile.name,
                    userURI: entity.uri,
                    avatarURL: profile.avatarURL,
                    trackName: trackInfo.name,
                    trackURI: trackURI,
                    artistName: trackInfo.artist,
                    albumName: trackInfo.album,
                    albumImageURL: trackInfo.imageURL,
                    timestampMs: tsMs,
                    isPlayingOverride: activity.isPlaying,
                    contextName: contextName,
                    contextURI: activity.contextUri
                )
            )
        }
        return results
    }

    private func fetchContextName(
        contextURI: String?,
        trackInfo: (name: String, artist: String, album: String, imageURL: String?),
        accessToken: String
    ) async -> String {
        guard let uri = contextURI, !uri.isEmpty else { return "" }
        if let cached = contextCache[uri] { return cached }

        if uri.hasPrefix("spotify:album:") {
            if !trackInfo.album.isEmpty {
                contextCache[uri] = trackInfo.album
                return trackInfo.album
            }
        } else if uri.hasPrefix("spotify:artist:") {
            if !trackInfo.artist.isEmpty {
                contextCache[uri] = trackInfo.artist
                return trackInfo.artist
            }
        } else if uri.hasPrefix("spotify:playlist:") {
            let playlistId = String(uri.dropFirst("spotify:playlist:".count))
            var apiComps = URLComponents()
            apiComps.scheme = "https"
            apiComps.host = "api.spotify.com"
            apiComps.path = "/v1/playlists/\(playlistId)"
            apiComps.queryItems = [URLQueryItem(name: "fields", value: "name")]
            if let apiURL = apiComps.url {
                var req = URLRequest(url: apiURL)
                req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.timeoutInterval = 10
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    struct PlaylistNameResponse: Decodable { let name: String? }
                    if let p = try? JSONDecoder().decode(PlaylistNameResponse.self, from: data),
                       let name = p.name, !name.isEmpty {
                        contextCache[uri] = name
                        return name
                    }
                }
            }
            var oeComps = URLComponents()
            oeComps.scheme = "https"
            oeComps.host = "open.spotify.com"
            oeComps.path = "/oembed"
            oeComps.queryItems = [URLQueryItem(name: "url", value: uri)]
            if let url = oeComps.url {
                var req = URLRequest(url: url)
                req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
                req.timeoutInterval = 10
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    struct OEmbedResponse: Decodable { let title: String? }
                    if let oe = try? JSONDecoder().decode(OEmbedResponse.self, from: data),
                       let title = oe.title, !title.isEmpty {
                        contextCache[uri] = title
                        return title
                    }
                }
            }
        }
        return ""
    }

    private func fetchUserProfile(userId: String, accessToken: String) async -> (name: String, avatarURL: String?) {
        if let cached = profileCache[userId] {
            return cached
        }
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "spclient.wg.spotify.com"
        comps.path = "/user-profile-view/v3/profile/\(userId)"
        if let url = comps.url {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 10
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                struct SpClientProfile: Decodable {
                    let name: String?
                    let image_url: String?
                }
                if let p = try? JSONDecoder().decode(SpClientProfile.self, from: data),
                   let name = p.name, !name.isEmpty {
                    let value = (name: name, avatarURL: p.image_url)
                    profileCache[userId] = value
                    return value
                }
            }
        }
        return (name: userId, avatarURL: nil)
    }

    private func fetchTrackInfo(trackId: String, accessToken: String) async -> (name: String, artist: String, album: String, imageURL: String?) {
        if let cached = trackCache[trackId], !cached.artist.isEmpty {
            return cached
        }

        // Primary: Spotify Web API track metadata (includes artist, album, and artwork)
        var apiComps = URLComponents()
        apiComps.scheme = "https"
        apiComps.host = "api.spotify.com"
        apiComps.path = "/v1/tracks/\(trackId)"
        if let apiURL = apiComps.url {
            var req = URLRequest(url: apiURL)
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 10
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                struct TrackAPIResponse: Decodable {
                    struct Artist: Decodable { let name: String }
                    struct AlbumImage: Decodable { let url: String; let width: Int? }
                    struct Album: Decodable { let name: String; let images: [AlbumImage]? }
                    let name: String
                    let artists: [Artist]
                    let album: Album
                }
                if let t = try? JSONDecoder().decode(TrackAPIResponse.self, from: data) {
                    let artistNames = t.artists.map(\.name).joined(separator: ", ")
                    let imageURL = t.album.images?.first?.url
                    let value = (name: t.name, artist: artistNames, album: t.album.name, imageURL: imageURL)
                    trackCache[trackId] = value
                    return value
                }
            }
        }

        if let cached = trackCache[trackId] {
            return cached
        }

        // Secondary: parse public Spotify track page OpenGraph metadata (artist · album · Song · year)
        if let ogInfo = await fetchTrackOpenGraph(trackId: trackId) {
            trackCache[trackId] = ogInfo
            return ogInfo
        }

        // Fallback: oEmbed (provides title and thumbnail without artist/album)
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "open.spotify.com"
        comps.path = "/oembed"
        comps.queryItems = [URLQueryItem(name: "url", value: "spotify:track:\(trackId)")]
        if let url = comps.url {
            var req = URLRequest(url: url)
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 10
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                struct OEmbedResponse: Decodable {
                    let title: String?
                    let thumbnail_url: String?
                }
                if let oe = try? JSONDecoder().decode(OEmbedResponse.self, from: data),
                   let title = oe.title, !title.isEmpty {
                    let value = (name: title, artist: "", album: "", imageURL: oe.thumbnail_url)
                    trackCache[trackId] = value
                    return value
                }
            }
        }
        return (name: "Spotify 歌曲", artist: "", album: "", imageURL: nil)
    }

    private func fetchTrackOpenGraph(trackId: String) async -> (name: String, artist: String, album: String, imageURL: String?)? {
        guard !trackId.isEmpty else { return nil }
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "open.spotify.com"
        comps.path = "/track/\(trackId)"
        guard let url = comps.url else { return nil }

        var req = URLRequest(url: url)
        // Minimal UA makes Spotify return SSR HTML containing og:title / og:description / og:image
        req.setValue("curl/8.4.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        guard let title = Self.extractMetaContent(in: html, property: "og:title"), !title.isEmpty else {
            return nil
        }
        let imageURL = Self.extractMetaContent(in: html, property: "og:image")
        var artist = ""
        var album = ""
        if let desc = Self.extractMetaContent(in: html, property: "og:description") {
            let parts = desc.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count >= 1 { artist = parts[0] }
            if parts.count >= 2 { album = parts[1] }
        }
        return (name: title, artist: artist, album: album, imageURL: imageURL)
    }

    private static func extractMetaContent(in html: String, property: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            "<meta[^>]*property=\"\(escaped)\"[^>]*content=\"([^\"]+)\"",
            "<meta[^>]*content=\"([^\"]+)\"[^>]*property=\"\(escaped)\""
        ]
        let range = NSRange(location: 0, length: html.utf16.count)
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, options: [], range: range),
               let contentRange = Range(match.range(at: 1), in: html) {
                return String(html[contentRange])
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .replacingOccurrences(of: "&quot;", with: "\"")
                    .replacingOccurrences(of: "&#39;", with: "'")
                    .replacingOccurrences(of: "&#x27;", with: "'")
                    .replacingOccurrences(of: "&lt;", with: "<")
                    .replacingOccurrences(of: "&gt;", with: ">")
            }
        }
        return nil
    }

    private static func parseISO8601Ms(_ raw: String?) -> Int64? {
        guard let raw = raw else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: raw) {
            return Int64(d.timeIntervalSince1970 * 1000)
        }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: raw) {
            return Int64(d.timeIntervalSince1970 * 1000)
        }
        return nil
    }

    private static func loadConfig() -> AppConfig {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    private static func saveConfig(_ config: AppConfig) {
        do {
            let dir = configURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(config)
            try data.write(to: configURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        } catch {
            print("Failed to save config: \(error)")
        }
    }

    enum SpotifyError: LocalizedError {
        case invalidCookie
        case secretUnavailable
        case tokenFailed(statusCode: Int)
        case buddylistFailed(statusCode: Int)

        var errorDescription: String? {
            switch self {
            case .invalidCookie:
                return "sp_dc Cookie 無效或已過期，請在設定中重新貼上。"
            case .secretUnavailable:
                return "無法取得 Spotify TOTP 金鑰，請確認網路連線。"
            case .tokenFailed(let code):
                return "取得存取權杖失敗 (HTTP \(code))，請檢查 sp_dc Cookie。"
            case .buddylistFailed(let code):
                return "讀取好友動態失敗 (HTTP \(code))。"
            }
        }
    }
}
