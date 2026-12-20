import Cocoa
import SwiftUI
import Combine
import CoreImage
import UserNotifications

final class DraggableWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var widgetPanel: DraggableWidgetPanel!
    private var settingsWindow: NSWindow?
    private var loginController: SpotifyLoginWindowController?
    private var statusItem: NSStatusItem!
    private var statusPopover: NSPopover!
    private let store = SpotifyFriendsStore()
    private let updateChecker = UpdateChecker()
    private var cancellables = Set<AnyCancellable>()
    private var imageCache: [String: NSImage] = [:]
    private var inFlightURLs = Set<String>()

    private var lastFavoriteOnlyMode: Bool = false
    private var isProgrammaticResizing: Bool = false
    private var lastCompanionSignature: String?
    private var lastCompanionImage: NSImage?
    private var statusFadeTask: Task<Void, Never>?
    private var lastFavoriteState: (userURI: String, isPlaying: Bool)?

    private let positionKeyX = "widgetOriginX"
    private let positionKeyY = "widgetOriginY"
    private let sizeKeyW = "widgetWidth"
    private let sizeKeyH = "widgetHeight"
    private let savedFullHeightKey = "widgetFullHeight"
    private let compactFavoriteHeight: CGFloat = 228

    func applicationDidFinishLaunching(_ notification: Notification) {
        lastFavoriteOnlyMode = store.config.favoriteOnlyMode
        UNUserNotificationCenter.current().delegate = self
        if store.config.notifyOnFavoriteStart {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        setupMainMenu()
        applyAppearance(store.config.appearance)
        setupWidgetPanel()
        setupStatusBar()
        bindStoreUpdates()
        updateChecker.startAutomaticChecks()
        widgetPanel.orderFrontRegardless()
    }

    private func bindStoreUpdates() {
        Publishers.CombineLatest3(store.$friends, store.$config, store.$lastUpdated)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, config, _ in
                guard let self = self else { return }
                self.applyAppearance(config.appearance)
                self.applyOpacity(config.widgetOpacity)
                self.updatePanelHeightForMode(config: config)
                self.updateStatusBarCompanion()
                self.checkFavoriteStartNotification(config: config)
            }
            .store(in: &cancellables)
    }

    private func updatePanelHeightForMode(config: AppConfig) {
        guard let panel = widgetPanel else { return }
        let isCompact = config.favoriteOnlyMode && config.favoriteFriendURI != nil
        guard isCompact != lastFavoriteOnlyMode else { return }
        lastFavoriteOnlyMode = isCompact

        let currentFrame = panel.frame
        let targetHeight: CGFloat
        if isCompact {
            // Save the user's current expanded height before shrinking
            if currentFrame.height > compactFavoriteHeight + 20 {
                UserDefaults.standard.set(currentFrame.height, forKey: savedFullHeightKey)
            }
            targetHeight = compactFavoriteHeight
        } else {
            let stored = UserDefaults.standard.double(forKey: savedFullHeightKey)
            targetHeight = stored >= 280 ? stored : 468
        }

        let topY = currentFrame.origin.y + currentFrame.height
        let newFrame = NSRect(
            x: currentFrame.origin.x,
            y: topY - targetHeight,
            width: currentFrame.width,
            height: targetHeight
        )

        isProgrammaticResizing = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(newFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isProgrammaticResizing = false
            }
        })
    }

    private func applyAppearance(_ appearance: AppAppearance) {
        let nsAppearance: NSAppearance?
        switch appearance {
        case .system: nsAppearance = nil
        case .light: nsAppearance = NSAppearance(named: .aqua)
        case .dark: nsAppearance = NSAppearance(named: .darkAqua)
        }
        NSApp.appearance = nsAppearance
        widgetPanel?.appearance = nsAppearance
        settingsWindow?.appearance = nsAppearance
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Spotify Friend Activity", action: #selector(quitApp), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupWidgetPanel() {
        let initialRect = restoredFrame()
        let panel = DraggableWidgetPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 260, height: 196)
        panel.maxSize = NSSize(width: 680, height: 960)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.level = store.config.alwaysOnTop ? .floating : .normal

        let hostingView = NSHostingView(
            rootView: WidgetView(
                store: store,
                onOpenSettings: { [weak self] in self?.openSettings() },
                onTogglePin: { [weak self] in self?.toggleAlwaysOnTop() }
            )
        )
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(panelFrameDidChange),
            name: NSWindow.didMoveNotification,
            object: panel
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(panelFrameDidChange),
            name: NSWindow.didResizeNotification,
            object: panel
        )

        self.widgetPanel = panel
        applyAppearance(store.config.appearance)
        applyOpacity(store.config.widgetOpacity)
    }

    private func restoredFrame() -> NSRect {
        let defaults = UserDefaults.standard
        let defaultSize = NSSize(width: 318, height: 468)
        let width = defaults.object(forKey: sizeKeyW) != nil ? max(260, defaults.double(forKey: sizeKeyW)) : defaultSize.width
        let isCompact = store.config.favoriteOnlyMode && store.config.favoriteFriendURI != nil
        let height: CGFloat
        if isCompact {
            height = compactFavoriteHeight
        } else {
            height = defaults.object(forKey: sizeKeyH) != nil ? max(196, defaults.double(forKey: sizeKeyH)) : defaultSize.height
        }
        let size = NSSize(width: width, height: height)

        if defaults.object(forKey: positionKeyX) != nil,
           defaults.object(forKey: positionKeyY) != nil {
            let x = defaults.double(forKey: positionKeyX)
            let y = defaults.double(forKey: positionKeyY)
            return NSRect(origin: NSPoint(x: x, y: y), size: size)
        }
        if let screen = NSScreen.main?.visibleFrame {
            let x = screen.maxX - size.width - 28
            let y = screen.maxY - size.height - 28
            return NSRect(origin: NSPoint(x: x, y: y), size: size)
        }
        return NSRect(origin: NSPoint(x: 900, y: 400), size: size)
    }

    @objc private func panelFrameDidChange(_ notification: Notification) {
        guard let frame = widgetPanel?.frame else { return }
        UserDefaults.standard.set(frame.origin.x, forKey: positionKeyX)
        UserDefaults.standard.set(frame.origin.y, forKey: positionKeyY)
        UserDefaults.standard.set(frame.size.width, forKey: sizeKeyW)
        UserDefaults.standard.set(frame.size.height, forKey: sizeKeyH)
        if !isProgrammaticResizing && !(store.config.favoriteOnlyMode && store.config.favoriteFriendURI != nil) {
            UserDefaults.standard.set(frame.size.height, forKey: savedFullHeightKey)
        }
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hostingController = NSHostingController(
            rootView: CompanionPopoverView(
                store: store,
                updateChecker: updateChecker,
                onToggleWidget: { [weak self] in self?.toggleWidgetVisibility() },
                onRefresh: { [weak self] in self?.refreshNow() },
                onTogglePin: { [weak self] in self?.toggleAlwaysOnTop() },
                onOpenSettings: { [weak self] in self?.openSettings() },
                onCheckUpdates: { [weak self] in self?.checkForUpdatesManually() },
                onInstallUpdate: { [weak self] in self?.installAvailableUpdate() },
                onQuit: { [weak self] in self?.quitApp() },
                onClosePopover: { [weak self] in self?.statusPopover?.performClose(nil) }
            )
        )
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
        self.statusPopover = popover

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggleStatusPopover(_:))
        }
        updateStatusBarCompanion()
    }

    @objc private func toggleStatusPopover(_ sender: Any?) {
        guard let button = statusItem?.button, let popover = statusPopover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.appearance = NSApp.appearance
            if let vc = popover.contentViewController {
                vc.view.layoutSubtreeIfNeeded()
                let size = vc.view.fittingSize
                if size.width > 0 && size.height > 0 {
                    popover.contentSize = size
                }
            }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func updateStatusBarCompanion() {
        guard let button = statusItem?.button else { return }

        guard store.config.showCompanionInMenuBar, let friend = store.favoriteFriend else {
            statusFadeTask?.cancel()
            lastCompanionSignature = nil
            lastCompanionImage = nil
            statusItem.length = NSStatusItem.squareLength
            let fallback = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "Spotify Friend Activity")
            fallback?.isTemplate = true
            button.image = fallback
            button.title = ""
            button.toolTip = "Spotify Friend Activity"
            return
        }

        let isPlaying = friend.isListeningNow
        let statusText = friend.lastPlayedStatusText(language: store.config.language, now: store.lastUpdated ?? Date())
        let details = [friend.trackName, friend.artistName, friend.albumName]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        button.toolTip = "\(friend.userName) — \(statusText)\n\(details)"
        button.title = ""

        if let avatarURL = friend.avatarURL {
            prefetchImageIfNeeded(avatarURL)
        }
        if isPlaying, let albumURL = friend.albumImageURL {
            prefetchImageIfNeeded(albumURL)
        }

        let avatarImage = friend.avatarURL.flatMap { imageCache[$0] }
        let albumImage = isPlaying ? friend.albumImageURL.flatMap { imageCache[$0] } : nil

        let signature = "\(friend.userURI)|\(isPlaying)|\(friend.trackURI)|\(avatarImage != nil)|\(albumImage != nil)"
        if signature == lastCompanionSignature {
            return
        }

        let composite = Self.renderCompanionImage(
            friend: friend,
            avatar: avatarImage,
            album: albumImage,
            isPlaying: isPlaying
        )
        composite.isTemplate = false

        let targetLength = composite.size.width + 6
        if let previous = lastCompanionImage {
            animateStatusImageCrossfade(from: previous, to: composite, targetLength: targetLength)
        } else {
            statusItem.length = targetLength
            button.image = composite
        }

        lastCompanionSignature = signature
        lastCompanionImage = composite
    }

    private func animateStatusImageCrossfade(from oldImg: NSImage, to newImg: NSImage, targetLength: CGFloat) {
        statusFadeTask?.cancel()
        statusFadeTask = Task { @MainActor [weak self] in
            guard let self = self, let button = self.statusItem?.button else { return }
            let steps = 10
            let startLength = self.statusItem.length
            let canvasSize = NSSize(
                width: max(oldImg.size.width, newImg.size.width),
                height: max(oldImg.size.height, newImg.size.height)
            )
            for step in 1...steps {
                if Task.isCancelled { return }
                let t = CGFloat(step) / CGFloat(steps)
                let eased = t * t * (3 - 2 * t) // smoothstep easing

                let blended = NSImage(size: canvasSize)
                blended.lockFocus()
                oldImg.draw(
                    in: NSRect(x: 0, y: (canvasSize.height - oldImg.size.height) / 2, width: oldImg.size.width, height: oldImg.size.height),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0 - eased
                )
                newImg.draw(
                    in: NSRect(x: 0, y: (canvasSize.height - newImg.size.height) / 2, width: newImg.size.width, height: newImg.size.height),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: eased
                )
                blended.unlockFocus()
                blended.isTemplate = false

                self.statusItem.length = startLength + (targetLength - startLength) * eased
                button.image = blended
                try? await Task.sleep(nanoseconds: 28_000_000) // ~0.28s total
            }
            if !Task.isCancelled {
                self.statusItem.length = targetLength
                button.image = newImg
            }
        }
    }

    private func prefetchImageIfNeeded(_ urlString: String) {
        if imageCache[urlString] != nil || inFlightURLs.contains(urlString) {
            return
        }
        guard let url = URL(string: urlString) else { return }
        inFlightURLs.insert(urlString)

        Task.detached(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.inFlightURLs.remove(urlString)
                }
            }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let img = NSImage(data: data) else {
                return
            }
            await MainActor.run { [weak self] in
                self?.imageCache[urlString] = img
                self?.updateStatusBarCompanion()
            }
        }
    }

    private static func renderCompanionImage(
        friend: FriendActivity,
        avatar: NSImage?,
        album: NSImage?,
        isPlaying: Bool
    ) -> NSImage {
        let iconSize: CGFloat = 15
        let height: CGFloat = 24
        let paddingX: CGFloat = isPlaying ? 9.5 : (height - iconSize) / 2
        let spacing: CGFloat = 10
        let width: CGFloat = isPlaying
            ? (paddingX + iconSize + spacing + iconSize + paddingX) // 59pt (matches native macOS 27 pill)
            : height
        let yOffset = (height - iconSize) / 2

        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        defer { image.unlockFocus() }

        // Exact match for native macOS 27 Spotify Now Playing dark capsule pill (borderless, 59×24pt)
        let pillRect = NSRect(x: 0, y: 0, width: width, height: height)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillRect.height / 2, yRadius: pillRect.height / 2)
        NSColor(srgbRed: 16.0 / 255.0, green: 21.0 / 255.0, blue: 34.0 / 255.0, alpha: 0.96).setFill()
        pillPath.fill()

        let avatarRect = NSRect(x: paddingX, y: yOffset, width: iconSize, height: iconSize)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: avatarRect).addClip()
        if let rawAvatar = avatar {
            let drawImg = isPlaying ? rawAvatar : (makeGrayscale(rawAvatar) ?? rawAvatar)
            drawAspectFill(drawImg, in: avatarRect)
        } else {
            let bgColor: NSColor = isPlaying
                ? NSColor(calibratedRed: 0.16, green: 0.62, blue: 0.45, alpha: 1.0)
                : NSColor(calibratedWhite: 0.42, alpha: 1.0)
            bgColor.setFill()
            avatarRect.fill()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let initials = friend.userInitials as NSString
            let textSize = initials.size(withAttributes: attrs)
            let textOrigin = NSPoint(
                x: avatarRect.midX - textSize.width / 2,
                y: avatarRect.midY - textSize.height / 2
            )
            initials.draw(at: textOrigin, withAttributes: attrs)
        }
        NSGraphicsContext.restoreGraphicsState()

        if isPlaying {
            let albumRect = NSRect(x: paddingX + iconSize + spacing, y: yOffset, width: iconSize, height: iconSize)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: albumRect, xRadius: 4, yRadius: 4).addClip()
            if let rawAlbum = album {
                drawAspectFill(rawAlbum, in: albumRect)
            } else {
                NSColor(calibratedRed: 0.114, green: 0.725, blue: 0.329, alpha: 1.0).setFill()
                albumRect.fill()
                if let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil) {
                    let noteRect = albumRect.insetBy(dx: 3.5, dy: 3.5)
                    note.draw(in: noteRect)
                }
            }
            NSGraphicsContext.restoreGraphicsState()

            let albumBorder = NSBezierPath(roundedRect: albumRect.insetBy(dx: 0.25, dy: 0.25), xRadius: 4, yRadius: 4)
            NSColor.white.withAlphaComponent(0.18).setStroke()
            albumBorder.lineWidth = 0.5
            albumBorder.stroke()
        }

        return image
    }

    private static func drawAspectFill(_ image: NSImage, in target: NSRect) {
        let imgSize = image.size
        guard imgSize.width > 0 && imgSize.height > 0 else {
            image.draw(in: target)
            return
        }
        let scale = max(target.width / imgSize.width, target.height / imgSize.height)
        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let drawRect = NSRect(
            x: target.midX - drawW / 2,
            y: target.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    private static func makeGrayscale(_ image: NSImage) -> NSImage? {
        guard let tiff = image.tiffRepresentation,
              let ciInput = CIImage(data: tiff),
              let filter = CIFilter(name: "CIColorControls") else {
            return nil
        }
        filter.setValue(ciInput, forKey: kCIInputImageKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        guard let output = filter.outputImage else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let result = NSImage(size: image.size)
        result.addRepresentation(rep)
        return result
    }

    private func checkFavoriteStartNotification(config: AppConfig) {
        guard let friend = store.favoriteFriend else {
            lastFavoriteState = nil
            return
        }
        let isPlaying = friend.isListeningNow
        defer {
            lastFavoriteState = (userURI: friend.userURI, isPlaying: isPlaying)
        }
        guard config.notifyOnFavoriteStart,
              let previous = lastFavoriteState,
              previous.userURI == friend.userURI,
              !previous.isPlaying,
              isPlaying else {
            return
        }

        let isEN = config.language == .en
        let content = UNMutableNotificationContent()
        content.title = isEN
            ? "\(friend.userName) started listening"
            : "\(friend.userName) 開始聽歌了"
        let artistPart = friend.artistName.isEmpty ? "" : " · \(friend.artistName)"
        content.body = "♫ \(friend.trackName)\(artistPart)"
        content.sound = .default
        content.userInfo = ["trackURI": friend.trackURI]

        let req = UNNotificationRequest(
            identifier: "fav-start-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let uri = response.notification.request.content.userInfo["trackURI"] as? String,
           let url = URL(string: uri) {
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
        completionHandler()
    }

    @objc private func openFavoriteTrack() {
        if let url = store.favoriteFriend?.trackOpenURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func installAvailableUpdate() {
        guard let update = updateChecker.availableUpdate else { return }
        let isEN = store.config.language == .en
        updateChecker.installUpdate(update, isEN: isEN)
    }

    @objc private func checkForUpdatesManually() {
        let isEN = store.config.language == .en
        Task { await updateChecker.checkForUpdates(userInitiated: true, isEN: isEN) }
    }

    @objc private func toggleWidgetVisibility() {
        if widgetPanel.isVisible {
            widgetPanel.orderOut(nil)
        } else {
            widgetPanel.orderFrontRegardless()
        }
    }

    @objc private func refreshNow() {
        Task { await store.refresh() }
    }

    @objc private func toggleAlwaysOnTop() {
        var newConfig = store.config
        newConfig.alwaysOnTop.toggle()
        store.updateConfig(newConfig, forceRefresh: false)
        applyPinState(newConfig.alwaysOnTop)
    }

    private func applyPinState(_ pinned: Bool) {
        widgetPanel.level = pinned ? .floating : .normal
    }

    private func applyOpacity(_ opacity: Double) {
        let clamped = min(max(opacity, 0.25), 1.0)
        widgetPanel?.alphaValue = CGFloat(clamped)
    }

    @objc private func openSettings() {
        let isEN = store.config.language == .en
        if let existing = settingsWindow {
            existing.title = isEN ? "Spotify Friend Activity — Settings" : "Spotify 好友動態 — 設定"
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 610),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = isEN ? "Spotify Friend Activity — Settings" : "Spotify 好友動態 — 設定"
        window.center()
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = NSHostingView(
            rootView: SettingsView(
                store: store,
                onClose: { [weak self, weak window] in
                    if let self = self {
                        self.applyOpacity(self.store.config.widgetOpacity)
                    }
                    window?.close()
                },
                onApplyPin: { [weak self] pinned in self?.applyPinState(pinned) },
                onApplyAppearance: { [weak self] appearance in self?.applyAppearance(appearance) },
                onPreviewOpacity: { [weak self] opacity in self?.applyOpacity(opacity) },
                onLanguageChange: { [weak self] lang in
                    self?.updateStatusBarCompanion()
                    self?.settingsWindow?.title = lang == .en ? "Spotify Friend Activity — Settings" : "Spotify 好友動態 — 設定"
                },
                onOpenSpotifyLogin: { [weak self] lang, onCaptured in
                    guard let self = self else { return }
                    let controller = SpotifyLoginWindowController(language: lang, onCaptured: onCaptured)
                    self.loginController = controller
                    controller.show()
                }
            )
        )
        self.settingsWindow = window
        applyAppearance(store.config.appearance)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}
