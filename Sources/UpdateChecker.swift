import Foundation
import AppKit

struct AvailableUpdate: Equatable {
    let version: String
    let downloadURL: URL
    let releaseURL: URL
}

@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var availableUpdate: AvailableUpdate?
    @Published private(set) var isChecking: Bool = false
    @Published private(set) var isUpdating: Bool = false

    private let repoOwner = "yiyu0x"
    private let repoName = "SpotifyFriendsWidget"
    private let assetName = "SpotifyFriendsWidget-macOS.zip"
    private var periodicTimer: Timer?

    var currentVersion: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        return raw.trimmingCharacters(in: CharacterSet(charactersIn: "vV \n\t"))
    }

    private func latestReleaseEndpoint() -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.path = "/repos/\(repoOwner)/\(repoName)/releases/latest"
        return components.url
    }

    func startAutomaticChecks() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await self?.checkForUpdates(userInitiated: false)
        }
        periodicTimer?.invalidate()
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.checkForUpdates(userInitiated: false)
            }
        }
    }

    func checkForUpdates(userInitiated: Bool, isEN: Bool = false) async {
        guard !isChecking && !isUpdating else { return }
        isChecking = true
        defer { isChecking = false }

        guard let url = latestReleaseEndpoint() else { return }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SpotifyFriendsWidget/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                if userInitiated {
                    showInfoAlert(
                        title: isEN ? "Update Check Failed" : "無法檢查更新",
                        message: isEN ? "Could not reach GitHub Releases right now." : "目前無法連線至 GitHub Releases，請稍後再試。"
                    )
                }
                return
            }

            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remoteVersion = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV \n\t"))
            guard let asset = release.assets.first(where: { $0.name == assetName }),
                  let downloadURL = URL(string: asset.browserDownloadURL),
                  let releaseURL = URL(string: release.htmlURL) else {
                if userInitiated {
                    showInfoAlert(
                        title: isEN ? "No Update Package Found" : "找不到更新檔案",
                        message: isEN ? "The latest release does not contain \(assetName)." : "最新版本中找不到 \(assetName)。"
                    )
                }
                return
            }

            if Self.isVersion(remoteVersion, newerThan: currentVersion) {
                let update = AvailableUpdate(
                    version: remoteVersion,
                    downloadURL: downloadURL,
                    releaseURL: releaseURL
                )
                availableUpdate = update
                if userInitiated {
                    promptAndInstall(update, isEN: isEN)
                }
            } else {
                availableUpdate = nil
                if userInitiated {
                    showInfoAlert(
                        title: isEN ? "You're Up to Date" : "目前已是最新版本",
                        message: isEN ? "Spotify Friend Activity v\(currentVersion) is the latest version." : "目前使用的 v\(currentVersion) 已經是最新版本。"
                    )
                }
            }
        } catch {
            if userInitiated {
                showInfoAlert(
                    title: isEN ? "Update Check Failed" : "無法檢查更新",
                    message: error.localizedDescription
                )
            }
        }
    }

    func installUpdate(_ update: AvailableUpdate, isEN: Bool) {
        guard !isUpdating else { return }
        isUpdating = true

        Task { [weak self] in
            guard let self = self else { return }
            do {
                let (tempDownloadedURL, response) = try await URLSession.shared.download(from: update.downloadURL)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw UpdateError.downloadFailed
                }

                let workDir = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("sfw-update-\(UUID().uuidString)", isDirectory: true)
                let fm = FileManager.default
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

                let zipURL = workDir.appendingPathComponent(assetName)
                try fm.moveItem(at: tempDownloadedURL, to: zipURL)

                let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
                try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-x", "-k", zipURL.path, extractDir.path]
                try ditto.run()
                ditto.waitUntilExit()
                guard ditto.terminationStatus == 0 else {
                    throw UpdateError.extractFailed
                }

                let newAppURL = extractDir.appendingPathComponent("SpotifyFriendsWidget.app", isDirectory: true)
                guard fm.fileExists(atPath: newAppURL.path) else {
                    throw UpdateError.bundleMissing
                }

                let currentAppPath = Bundle.main.bundlePath
                guard currentAppPath.hasSuffix(".app") else {
                    throw UpdateError.invalidInstallPath
                }

                let pid = ProcessInfo.processInfo.processIdentifier
                let script = """
                #!/bin/sh
                while kill -0 \(pid) 2>/dev/null; do
                    sleep 0.2
                done
                rm -rf "\(Self.shellEscape(currentAppPath))"
                mv "\(Self.shellEscape(newAppURL.path))" "\(Self.shellEscape(currentAppPath))"
                xattr -dr com.apple.quarantine "\(Self.shellEscape(currentAppPath))" 2>/dev/null || true
                rm -rf "\(Self.shellEscape(workDir.path))"
                open -n "\(Self.shellEscape(currentAppPath))"
                """

                let scriptURL = workDir.appendingPathComponent("apply_update.sh")
                try script.write(to: scriptURL, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
                launcher.arguments = [scriptURL.path]
                try launcher.run()

                NSApp.terminate(nil)
            } catch {
                await MainActor.run {
                    self.isUpdating = false
                    let alert = NSAlert()
                    alert.messageText = isEN ? "Update Failed" : "自動更新失敗"
                    alert.informativeText = isEN
                        ? "Could not install v\(update.version) automatically (\(error.localizedDescription)). Open the release page to download manually?"
                        : "無法自動安裝 v\(update.version)（\(error.localizedDescription)）。要開啟 GitHub Releases 頁面手動下載嗎？"
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: isEN ? "Open Release Page" : "開啟下載頁面")
                    alert.addButton(withTitle: isEN ? "Cancel" : "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(update.releaseURL)
                    }
                }
            }
        }
    }

    private func promptAndInstall(_ update: AvailableUpdate, isEN: Bool) {
        let alert = NSAlert()
        alert.messageText = isEN ? "New Version Available (v\(update.version))" : "發現新版本 v\(update.version)"
        alert.informativeText = isEN
            ? "You're currently on v\(currentVersion). Download, install, and relaunch automatically?"
            : "目前版本為 v\(currentVersion)。要立即下載更新並自動重新啟動嗎？"
        alert.alertStyle = .informational
        alert.addButton(withTitle: isEN ? "Update & Relaunch" : "立即更新並重啟")
        alert.addButton(withTitle: isEN ? "Later" : "稍後再說")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            installUpdate(update, isEN: isEN)
        }
    }

    private func showInfoAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator: ".").compactMap { Int($0) }
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private static func shellEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\\\"")
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let htmlURL: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case assets
        }

        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }
    }

    private enum UpdateError: LocalizedError {
        case downloadFailed
        case extractFailed
        case bundleMissing
        case invalidInstallPath

        var errorDescription: String? {
            switch self {
            case .downloadFailed: return "Download failed"
            case .extractFailed: return "Failed to unzip update package"
            case .bundleMissing: return "App bundle missing in archive"
            case .invalidInstallPath: return "Invalid installation path"
            }
        }
    }
}
