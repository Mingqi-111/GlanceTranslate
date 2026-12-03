import Foundation
import AppKit
import SwiftUI
import Combine
import Translation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings.shared
    private let hudController = HUDPanelController()
    private let coordinator = TranslationCoordinator()
    private let monitor = GlobalInteractionMonitor()

    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!

    private var settingsWindow: NSWindow?
    private let settingsUI = SettingsUIModel()
    private var packDownloadWindow: NSWindow?
    private let packDownloadState = PackDownloadState()

    private var selectionTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var lastSelection: PreparedSelection?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugLog.reset()
        // Pure menu bar app (no Dock icon)
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupStatusItem()
        setupMonitor()
        observeSettings()

        // Check Accessibility permission; if not yet trusted, watch for grant so user doesn't need to restart
        let trusted = SelectionExtractor.isAccessibilityTrusted(prompt: true)
        DebugLog.write("launched bundlePath=\(Bundle.main.bundlePath) axTrusted=\(trusted)")
        settingsUI.isAccessibilityGranted = trusted
        if !trusted {
            startPermissionWatcher()
        }

        // Start global monitors and register global mute shortcut
        monitor.start()
        monitor.registerMuteHotKey(settings.muteShortcut)
        refreshOfflinePackStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        coordinator.cancelActive()
        permissionPollTask?.cancel()
    }

    // MARK: - Main Menu (required for Cmd+V / Cmd+C / Cmd+X / Cmd+A / Cmd+Z in Settings TextFields)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "GlanceTranslate")
        appMenu.addItem(withTitle: "退出 GlanceTranslate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu — enables native Cmd+C / Cmd+V / Cmd+X / Cmd+A / Cmd+Z in all text inputs
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window menu — enables Cmd+W to close Settings window
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar Setup

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusMenu = NSMenu()
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        if settings.isMuted {
            let img = NSImage(systemSymbolName: "speaker.slash.fill", accessibilityDescription: "GlanceTranslate 已静音")
                ?? NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "GlanceTranslate 已静音")
            img?.isTemplate = true
            button.image = img
            button.appearsDisabled = true
            button.toolTip = "GlanceTranslate（已静音，按 \(settings.muteShortcut.shortLabel) 恢复）"
        } else {
            let img = NSImage(systemSymbolName: "translate", accessibilityDescription: "GlanceTranslate")
                ?? NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "GlanceTranslate")
            img?.isTemplate = true
            button.image = img
            button.appearsDisabled = false
            button.toolTip = "GlanceTranslate（运行中，按 \(settings.muteShortcut.shortLabel) 一键静音）"
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        statusMenu.removeAllItems()

        // 1. One-click mute toggle
        let muteTitle = settings.isMuted
            ? "恢复划词翻译（当前已静音）"
            : "一键静音（暂停划词翻译）"
        let muteItem = NSMenuItem(title: muteTitle, action: #selector(toggleMuteAction), keyEquivalent: "")
        muteItem.target = self
        if let sym = NSImage(systemSymbolName: settings.isMuted ? "play.circle" : "speaker.slash", accessibilityDescription: nil) {
            muteItem.image = sym
        }
        statusMenu.addItem(muteItem)

        let shortcutHint = NSMenuItem(title: "快捷键：\(settings.muteShortcut.shortLabel)", action: nil, keyEquivalent: "")
        shortcutHint.isEnabled = false
        statusMenu.addItem(shortcutHint)

        statusMenu.addItem(.separator())

        // 2. Current engine & language status (read-only info)
        let engineInfo = NSMenuItem(title: "引擎：\(settings.statusSummary)", action: nil, keyEquivalent: "")
        engineInfo.isEnabled = false
        statusMenu.addItem(engineInfo)

        let langInfo = NSMenuItem(title: "方向：\(settings.sourceLanguage.title) → \(settings.targetLanguage.title)", action: nil, keyEquivalent: "")
        langInfo.isEnabled = false
        statusMenu.addItem(langInfo)

        // 3. Accessibility warning if not granted yet
        let trusted = SelectionExtractor.isAccessibilityTrusted(prompt: false)
        settingsUI.isAccessibilityGranted = trusted
        if !trusted {
            statusMenu.addItem(.separator())
            let permItem = NSMenuItem(title: "⚠️ 尚未授权「辅助功能」— 点击前往开启", action: #selector(openAccessibilitySettingsAction), keyEquivalent: "")
            permItem.target = self
            statusMenu.addItem(permItem)
        }

        statusMenu.addItem(.separator())

        // 4. Recall last translation & quick preview
        let recallItem = NSMenuItem(title: "重新显示上次翻译", action: #selector(showLastTranslationAction), keyEquivalent: "")
        recallItem.target = self
        recallItem.isEnabled = (lastSelection != nil)
        statusMenu.addItem(recallItem)

        let previewItem = NSMenuItem(title: "测试右上角 HUD 显示效果", action: #selector(previewHUDAction), keyEquivalent: "")
        previewItem.target = self
        statusMenu.addItem(previewItem)

        statusMenu.addItem(.separator())

        // 5. Settings & Quit
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        statusMenu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "退出 GlanceTranslate", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        statusMenu.addItem(quitItem)
    }

    // MARK: - Interaction Monitor Wiring

    private func setupMonitor() {
        hudController.onClosed = { [weak self] in
            self?.coordinator.cancelActive()
        }

        monitor.isHUDVisible = { [weak self] in
            self?.hudController.isVisible ?? false
        }

        monitor.isPointInsideHUD = { [weak self] pt in
            self?.hudController.contains(screenPoint: pt) ?? false
        }

        monitor.isMuted = { [weak self] in
            self?.settings.isMuted ?? false
        }

        monitor.isAppExcluded = { [weak self] bundleID in
            guard let self, let bid = bundleID else { return false }
            return self.settings.excludedBundleIDs.contains(bid)
        }

        monitor.onDismissHUD = { [weak self] in
            self?.hudController.hide()
        }

        monitor.onToggleMuteHotkey = { [weak self] in
            self?.toggleMuteAction()
        }

        monitor.onSelectionGestureCompleted = { [weak self] ctx in
            self?.handleSelectionGesture(ctx)
        }
    }

    private func observeSettings() {
        settings.$isMuted
            .receive(on: RunLoop.main)
            .sink { [weak self] muted in
                self?.updateStatusIcon()
                if muted {
                    self?.hudController.hide()
                }
            }
            .store(in: &cancellables)
    }

    private func handleSelectionGesture(_ ctx: SelectionGestureContext) {
        selectionTask?.cancel()
        selectionTask = Task { [weak self] in
            // Let target app (VS Code / Chrome / PDF) finish updating its selection state
            try? await Task.sleep(nanoseconds: 75_000_000) // 75ms
            guard !Task.isCancelled, let self, !self.settings.isMuted else { return }

            guard let rawText = await SelectionExtractor.shared.extractSelectedText(context: ctx) else {
                return
            }
            guard !Task.isCancelled else { return }

            guard let prepared = LanguageFilter.prepare(
                rawText: rawText,
                sourceMode: self.settings.sourceLanguage,
                targetLanguage: self.settings.targetLanguage,
                maxCharacters: AppSettings.maxInputCharacters
            ) else {
                DebugLog.write("filtered out rawText=\(String(rawText.prefix(40)))")
                return
            }

            DebugLog.write("translating len=\(prepared.text.count) preview=\(String(prepared.text.prefix(40)))")

            // Skip redundant re-trigger if HUD is already open displaying this exact text
            if self.hudController.isVisible && self.hudController.viewModel.sourceText == prepared.text {
                return
            }

            self.lastSelection = prepared
            self.hudController.showOrUpdate(onScreenContaining: ctx.mouseUpPoint)

            self.coordinator.translate(
                selection: prepared,
                settings: self.settings,
                hudModel: self.hudController.viewModel
            ) { [weak self] in
                self?.hudController.updateLayoutIfVisible()
            }
        }
    }

    // MARK: - Actions

    @objc private func toggleMuteAction() {
        settings.isMuted.toggle()
        updateStatusIcon()
        if settings.isMuted {
            selectionTask?.cancel()
            coordinator.cancelActive()
            hudController.hide()
        }
    }

    @objc private func showLastTranslationAction() {
        guard let last = lastSelection else { return }
        hudController.showOrUpdate(onScreenContaining: NSEvent.mouseLocation)
        coordinator.translate(
            selection: last,
            settings: settings,
            hudModel: hudController.viewModel
        ) { [weak self] in
            self?.hudController.updateLayoutIfVisible()
        }
    }

    @objc private func previewHUDAction() {
        let sample = PreparedSelection(
            text: "TypeError: Cannot read properties of undefined (reading 'map'). Make sure the upstream response is hydrated before rendering.",
            wasTruncated: false,
            originalCharCount: 122
        )
        lastSelection = sample
        hudController.showOrUpdate(onScreenContaining: NSEvent.mouseLocation)
        coordinator.translate(
            selection: sample,
            settings: settings,
            hudModel: hudController.viewModel
        ) { [weak self] in
            self?.hudController.updateLayoutIfVisible()
        }
    }

    @objc private func openSettingsAction() {
        hudController.hide()
        refreshPermissionStatus()
        refreshOfflinePackStatus()

        if settingsWindow == nil {
            let root = SettingsRootView(
                settings: settings,
                ui: settingsUI,
                onShortcutChanged: { [weak self] newShortcut in
                    self?.monitor.registerMuteHotKey(newShortcut)
                    self?.updateStatusIcon()
                },
                onTestConnection: { [weak self] in
                    self?.runConnectionSpeedTest()
                },
                onRefreshPackStatus: { [weak self] in
                    self?.refreshOfflinePackStatus()
                },
                onDownloadPack: { [weak self] in
                    self?.openPackDownloader()
                },
                onOpenAccessibilitySettings: { [weak self] in
                    self?.openAccessibilitySettingsAction()
                },
                onRefreshPermission: { [weak self] in
                    self?.refreshPermissionStatus()
                }
            )
            let hosting = NSHostingView(rootView: root)
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 470),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "GlanceTranslate 设置"
            win.contentView = hosting
            win.center()
            win.isReleasedWhenClosed = false
            self.settingsWindow = win
        }

        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openAccessibilitySettingsAction() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startPermissionWatcher()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Helpers

    private func runConnectionSpeedTest() {
        settingsUI.isTestingConnection = true
        settingsUI.testOutput = "正在发送流式测速请求…"
        settingsUI.testSuccess = false

        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.coordinator.testOnlineConnection(settings: self.settings)
                self.settingsUI.isTestingConnection = false
                self.settingsUI.testSuccess = true
                self.settingsUI.testOutput = String(
                    format: "✅ 成功！首字耗时 %.0f ms，总耗时 %.0f ms\n实测译文：%@",
                    res.ttftMs, res.totalMs, res.translatedText
                )
            } catch {
                self.settingsUI.isTestingConnection = false
                self.settingsUI.testSuccess = false
                self.settingsUI.testOutput = "❌ 失败：\(error.localizedDescription)"
            }
        }
    }

    private func refreshOfflinePackStatus() {
        let src = settings.sourceLanguage.localeIdentifier
        let tgt = settings.targetLanguage.localeIdentifier
        Task { [weak self] in
            guard let self else { return }
            if src == tgt {
                self.settingsUI.offlinePackInstalled = false
                self.settingsUI.offlinePackStatusText = "源语言与目标语言相同"
                return
            }
            let status = await self.coordinator.appleTranslator.checkStatus(source: src, target: tgt)
            switch status {
            case .installed:
                self.settingsUI.offlinePackInstalled = true
                self.settingsUI.offlinePackStatusText = "已安装（\(src) → \(tgt) 可离线使用）"
            case .supported:
                self.settingsUI.offlinePackInstalled = false
                self.settingsUI.offlinePackStatusText = "支持但未下载（\(src) → \(tgt)）"
            case .unsupported:
                self.settingsUI.offlinePackInstalled = false
                self.settingsUI.offlinePackStatusText = "系统暂不支持此语言对"
            @unknown default:
                self.settingsUI.offlinePackInstalled = false
                self.settingsUI.offlinePackStatusText = "未知状态"
            }
        }
    }

    private func openPackDownloader() {
        let src = settings.sourceLanguage.localeIdentifier
        let tgt = settings.targetLanguage.localeIdentifier
        packDownloadState.start(source: src, target: tgt)

        if packDownloadWindow == nil {
            let view = PackDownloaderSheetView(state: packDownloadState) { [weak self] in
                self?.packDownloadWindow?.orderOut(nil)
                self?.refreshOfflinePackStatus()
            }
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 340, height: 150),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "下载 Apple 离线语言包"
            win.contentView = NSHostingView(rootView: view)
            win.center()
            win.isReleasedWhenClosed = false
            packDownloadWindow = win
        }
        packDownloadWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshPermissionStatus() {
        let trusted = SelectionExtractor.isAccessibilityTrusted(prompt: false)
        let wasUntrusted = !settingsUI.isAccessibilityGranted
        settingsUI.isAccessibilityGranted = trusted
        if trusted && wasUntrusted {
            monitor.start()
            monitor.registerMuteHotKey(settings.muteShortcut)
        }
    }

    private func startPermissionWatcher() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { [weak self] in
            for _ in 0..<180 { // watch for up to 6 minutes
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if SelectionExtractor.isAccessibilityTrusted(prompt: false) {
                    DebugLog.write("permission granted! restarting monitor")
                    self.settingsUI.isAccessibilityGranted = true
                    self.monitor.start()
                    self.monitor.registerMuteHotKey(self.settings.muteShortcut)
                    return
                }
            }
        }
    }
}

@main
struct GlanceTranslateMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
