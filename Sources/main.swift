import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

private final class MenuClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", perform: @escaping () -> Void) {
        self.handler = perform
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }
    @objc private func invoke() { handler() }
    required init(coder: NSCoder) { fatalError() }
}

private final class ClosurePopUpButton: NSPopUpButton {
    var onSelectionChange: ((Int) -> Void)?
    override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
        super.init(frame: buttonFrame, pullsDown: flag)
        target = self
        action = #selector(selectionChanged)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func selectionChanged() {
        onSelectionChange?(indexOfSelectedItem)
    }
}

private final class ClosureSmallButton: NSButton {
    var onClick: (() -> Void)?
    init(title: String = "", symbol: String? = nil, toolTip: String? = nil, action: @escaping () -> Void) {
        self.onClick = action
        super.init(frame: .zero)
        bezelStyle = .rounded
        controlSize = .small
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title.isEmpty ? toolTip : title) {
            image = img.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        self.title = title
        font = .systemFont(ofSize: 11.5, weight: .medium)
        self.toolTip = toolTip
        target = self
        self.action = #selector(handleClick)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func handleClick() { onClick?() }
}

private final class ClosureCheckBox: NSButton {
    var onToggle: ((Bool) -> Void)?
    init(title: String, on: Bool) {
        super.init(frame: .zero)
        setButtonType(.switch)
        self.title = title
        controlSize = .small
        font = .systemFont(ofSize: 12)
        state = on ? .on : .off
        target = self
        action = #selector(handleToggle)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func handleToggle() { onToggle?(state == .on) }
}

private final class BridgeEndpointDelegate: NSObject, NSTextFieldDelegate {
    var onChange: ((NSTextField) -> Void)?
    var onClose: (() -> Void)?
    deinit { onClose?() }
    func controlTextDidChange(_ obj: Notification) {
        if let field = obj.object as? NSTextField {
            onChange?(field)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let surface = LaunchpadBackdropView(frame: NSRect(x: 0, y: 0, width: 700, height: 396))
    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private var modalFieldDelegate: BridgeEndpointDelegate?
    private let manualDoneKey = "manualCompletedStepsV11"
    private let preferredAssistantKey = "preferredAITargetV12"
    private let legacyPreferredAssistantKey = "preferredAssistantV11"
    private let customAIAppPathKey = "customAIAppPathV12"
    private let autoPasteKey = "autoPasteAfterLaunchV12"
    private let lastPCCRefreshKey = "lastPCCRefreshTimestamp"
    private let hasStarredKey = "hasStarredAuthorV11"
    private let seenAIPendingKey = "seenAIPendingV12"
    private let seenAnyPendingKey = "seenAnyPendingV12"
    private let promptedAIUnlockedKey = "promptedAIUnlockedV12"
    private let promptedAllUnlockedKey = "promptedAllUnlockedV12"
    private let seenAIRouteGuideKey = "seenAIRouteGuideV13"
    private let windowFrameName = "MacOverseasLaunchpadWindowV11"

    private var starFlags: StarPromptFlags {
        get {
            StarPromptFlags(
                hasStarred: defaults.bool(forKey: hasStarredKey),
                seenAIPending: defaults.bool(forKey: seenAIPendingKey),
                seenAnyPending: defaults.bool(forKey: seenAnyPendingKey),
                promptedAIUnlocked: defaults.bool(forKey: promptedAIUnlockedKey),
                promptedAllUnlocked: defaults.bool(forKey: promptedAllUnlockedKey)
            )
        }
        set {
            defaults.set(newValue.hasStarred, forKey: hasStarredKey)
            defaults.set(newValue.seenAIPending, forKey: seenAIPendingKey)
            defaults.set(newValue.seenAnyPending, forKey: seenAnyPendingKey)
            defaults.set(newValue.promptedAIUnlocked, forKey: promptedAIUnlockedKey)
            defaults.set(newValue.promptedAllUnlocked, forKey: promptedAllUnlockedKey)
        }
    }

    private var starButtonTitle: String {
        L("鼓励作者", ja: "Starで応援", en: "Star Repo")
    }

    private var customDesktopTarget: ResolvedAITarget? {
        AIAssistantCatalog.customDesktopTarget(appPath: defaults.string(forKey: customAIAppPathKey))
    }

    private func resolveSelectedTarget(desktopApps: [ResolvedAITarget]) -> ResolvedAITarget? {
        guard let id = selectedTargetID else { return nil }
        if id == .customDesktop { return customDesktopTarget }
        return AIAssistantCatalog.resolveTarget(id: id, desktopTargets: desktopApps)
    }

    private var isAutoPasteEnabled: Bool {
        defaults.bool(forKey: autoPasteKey) && AutoPasteHelper.isAccessibilityGranted
    }

    private func toggleAutoPaste(feedbackLabel: NSTextField? = nil, button: NSButton? = nil) {
        if isAutoPasteEnabled {
            defaults.set(false, forKey: autoPasteKey)
            button?.title = L("自动 ⌘V：关", ja: "自動 ⌘V：OFF", en: "Auto ⌘V: Off")
            feedbackLabel?.stringValue = L(
                "已关闭自动粘贴；打开 T3 Code / ChatGPT 等应用后手动按 ⌘V 即可。",
                ja: "自動貼り付けをオフにしました。対象アプリを開いた後に ⌘V で貼り付けてください。",
                en: "Auto-paste disabled. Press ⌘V manually after opening T3 Code, ChatGPT, or another AI app."
            )
            return
        }
        if AutoPasteHelper.isAccessibilityGranted {
            defaults.set(true, forKey: autoPasteKey)
            button?.title = L("自动 ⌘V：开", ja: "自動 ⌘V：ON", en: "Auto ⌘V: On")
            feedbackLabel?.stringValue = L(
                "已开启自动粘贴：点击桌面 AI 后将自动 ⌘V 粘贴（不会自动发送）。",
                ja: "自動貼り付けをオンにしました。デスクトップ AI 起動後に自動で ⌘V します（自動送信はしません）。",
                en: "Auto-paste enabled. Clicking a desktop AI app will paste with ⌘V automatically (never auto-sends)."
            )
            return
        }
        defaults.set(true, forKey: autoPasteKey)
        _ = AutoPasteHelper.requestAccessibilityPrompt()
        showNotice(
            title: L("需要开启一次「辅助功能」权限", ja: "「アクセシビリティ」権限の許可が必要です", en: "Accessibility Permission Needed"),
            details: L(
                "因为 T3 Code、ChatGPT 桌面版、DeepSeek、Kimi、MiniMax、豆包等软件本身不支持链接写入提示词，开启系统「隐私与安全性 → 辅助功能」勾选 Mac解锁助手后，点开它们就能自动帮你 ⌘V 粘贴进去（绝不自动发送）。",
                ja: "T3 Code や ChatGPT デスクトップ版などは URL 経由のプロンプト入力に非対応のため、「プライバシーとセキュリティ → アクセシビリティ」で MacOverseas を許可すると自動で ⌘V 貼り付けできます（自動送信は行いません）。",
                en: "Desktop AI apps like T3 Code and ChatGPT don't support URL prompt prefill. Enable MacOverseas in System Settings → Privacy & Security → Accessibility to auto-paste with ⌘V (never auto-sends)."
            ),
            glyph: "hand.raised.fill",
            tint: .controlAccentColor,
            primaryTitle: L("打开辅助功能设置", ja: "アクセシビリティを開く", en: "Open Accessibility"),
            primaryAction: { [weak self] in
                self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                self?.dismissOverlay()
            },
            secondaryTitle: L("暂不开，手动 ⌘V", ja: "今は手動で ⌘V", en: "Manual ⌘V for Now"),
            secondaryAction: { [weak self] in
                self?.defaults.set(false, forKey: self?.autoPasteKey ?? "")
                self?.dismissOverlay()
            }
        )
    }

    private var selectedTargetID: AITargetID? {
        if let raw = defaults.string(forKey: preferredAssistantKey),
           let id = AITargetID(rawValue: raw) {
            return id
        }
        // Seamless one-way fallback from v1.1 legacy preference names
        switch defaults.string(forKey: legacyPreferredAssistantKey) {
        case "ChatGPT", "Codex": return .chatgptDesktop
        case "Claude": return .claudeDesktop
        case "Cursor": return .cursor
        default: return nil
        }
    }

    private func setSelectedTargetID(_ id: AITargetID?) {
        defaults.removeObject(forKey: legacyPreferredAssistantKey)
        if let id {
            defaults.set(id.rawValue, forKey: preferredAssistantKey)
        } else {
            defaults.removeObject(forKey: preferredAssistantKey)
        }
    }

    private var heading: NSTextField!
    private var statusBadge: GlassBadgePill!
    private var routeGuideButton: LaunchActionButton!
    private var updatePillButton: LaunchActionButton!
    private var recoveryButton: LaunchActionButton!
    private var batchAIButton: LaunchActionButton!
    private var macGPSButton: LaunchActionButton!
    private var cleanlinessButton: LaunchActionButton!
    private var feedbackButton: LaunchActionButton!
    private var starButton: LaunchActionButton!
    private var aboutButton: LaunchActionButton!
    private var moreButton: LaunchActionButton!
    private var tiles: [LaunchpadTileID: LaunchTileButton] = [:]
    private var cachedGitHubStars: Int?
    private var gitHubStatus: GitHubConnectivityStatus = .checking
    private var gitHubProbeToken = 0
    private weak var starRepoBadge: GlassBadgePill?
    private var starBadgeModalWidth: CGFloat = 456
    private var activeStarContext: StarPromptContext?

    private(set) var updater: AppUpdateCoordinator!
    private var updateModalActive = false
    private var updateModalRenderedKind: String?
    private weak var updateProgressBar: NSProgressIndicator?
    private weak var updateProgressStepLabel: NSTextField?
    private weak var updateProgressDetailLabel: NSTextField?
    private var lastStatusBadgeWidth: CGFloat = 110
    private var terminatingForUpdate = false

    private(set) var overlay: GlassModalOverlay?
    private(set) var window: NSWindow!
    private(set) var state: LaunchpadState?

    private var checking = false
    private var busyOperation = false
    private var recheckOnReturn: ScenarioID?
    private var recheckQwenBridgeOnReturn = false
    private var lastChecked = Date.distantPast
    private var refreshToken = 0
    #if LAUNCHPAD_TEST
    var lastLaunchedTarget: ScenarioLaunchTarget?
    var lastOpenedExternalURL: String?
    var lastLaunchedCommandScriptURL: URL?
    var testCommandScriptDirectory: URL?
    var testStuckReasonOverride: AppUpdateStuckReason?
    #endif

    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        AppLanguageManager.syncFromDefaults(defaults)
        LocalSystemInspector.expectedQwenBridgeHelperSHA256Provider = { expectedQwenBridgeHelperSHA256 }
        super.init()
        self.updater = AppUpdateCoordinator(defaults: defaults)
        self.updater.onStateChange = { [weak self] _ in
            self?.handleUpdateStateChanged()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareWindow()
        setupMainMenu()
        if GlassMotion.enabled {
            window.alphaValue = 0
            surface.layoutSubtreeIfNeeded()
            let controls: [NSView] = [macGPSButton, cleanlinessButton, feedbackButton, starButton, aboutButton, moreButton, heading, statusBadge, recoveryButton]
            for (index, control) in controls.enumerated() {
                GlassMotion.enter(control, delay: Double(index) * 0.012)
            }
            for (index, id) in LaunchpadTileID.allCases.enumerated() {
                if let tile = tiles[id] { GlassMotion.enter(tile, delay: 0.028 + Double(index) * 0.024) }
            }
        }
        window.makeKeyAndOrderFront(nil)
        if window.alphaValue < 1 {
            GlassMotion.animate(0.16) { self.window.animator().alphaValue = 1 }
        }
        NSApp.activate(ignoringOtherApps: true)
        refreshAll()
        #if !LAUNCHPAD_TEST
        probeGitHubConnectivity()
        AppBundleUpdater.cleanupRetiredBundlesOnLaunch()
        updater.startScheduledChecks()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busyOperation || updater.isBusyInstalling {
            NSSound.beep()
            return false
        }
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminatingForUpdate { return .terminateNow }
        if busyOperation || updater.isBusyInstalling { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !terminatingForUpdate {
            updater.installStagedQuietlyOnQuitIfWritable()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard state != nil, !checking, !busyOperation else { return }
        if let scene = recheckOnReturn {
            recheckOnReturn = nil
            refreshAll(resume: scene)
        } else if recheckQwenBridgeOnReturn {
            recheckQwenBridgeOnReturn = false
            refreshAll()
        } else if overlay == nil && Date().timeIntervalSince(lastChecked) > 45 {
            refreshAll()
        }
    }

    func prepareWindow() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        window = NSWindow(
            contentRect: surface.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("Mac解锁助手", ja: "MacOverseas", en: "MacOverseas")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = surface
        window.setFrameAutosaveName(windowFrameName)
        if window.setFrameUsingName(windowFrameName) {
            let currentContent = window.contentRect(forFrameRect: window.frame).size
            if abs(currentContent.width - surface.bounds.width) > 0.5 ||
               abs(currentContent.height - surface.bounds.height) > 0.5 {
                window.setContentSize(surface.bounds.size)
            }
        } else {
            window.center()
        }

        let grid = surface.grid
        macGPSButton = grid.place(
            LaunchActionButton(
                L("MacGPS 定位", ja: "MacGPS 位置", en: "MacGPS"),
                symbol: "location.fill",
                symbolTint: .systemBlue
            ) { [weak self] _ in
                self?.showMacGPSModal()
            },
            84, 8, 118, 29
        )
        macGPSButton.font = .systemFont(ofSize: 12, weight: .medium)
        macGPSButton.toolTip = L(
            "打开配套定位工具 MacGPS（自由选点、大陆/港澳台纠偏、与本软件备份互通，⌘L）",
            ja: "連携ツール MacGPS を開く（地図から自由指定・GCJ-02 補正・バックアップ共通、⌘L）",
            en: "Open companion tool MacGPS (map picker, GCJ-02 offset fix, shared backup, ⌘L)"
        )

        cleanlinessButton = grid.place(
            LaunchActionButton(
                L("网络体检中…", ja: "回線診断中…", en: "Checking Net…"),
                symbol: "ellipsis.circle",
                symbolTint: .secondaryLabelColor
            ) { [weak self] _ in
                self?.showProxyCleanlinessModal()
            },
            206, 8, 150, 29
        )
        cleanlinessButton.font = .systemFont(ofSize: 12, weight: .medium)
        cleanlinessButton.toolTip = L(
            "查看网络纯净度评分、IP 属性、多出口一致性与防泄漏检测 (⌘K)",
            ja: "ネットワーク清浄度スコア・IP種別・出口一致・リーク診断を表示 (⌘K)",
            en: "View network cleanliness score, IP type, exit consistency, and leak checks (⌘K)"
        )
        cleanlinessButton.isEnabled = false
        cleanlinessButton.setLoading(true)

        feedbackButton = grid.place(
            LaunchActionButton(
                L("问题反馈", ja: "お問合せ", en: "Support"),
                symbol: "exclamationmark.bubble",
                symbolTint: .systemTeal
            ) { [weak self] _ in
                self?.showFeedbackModal()
            },
            360, 8, 90, 29
        )
        feedbackButton.font = .systemFont(ofSize: 12, weight: .medium)
        feedbackButton.toolTip = L(
            "遇到问题或建议？优先 GitHub 提交 Issue，也可通过 QQ 频道、公众号或 X 私信反馈 (⌘/)",
            ja: "不具合報告やご要望はこちら（GitHub Issue 推奨・X DM / QQ / WeChat 対応、⌘/）",
            en: "Report bugs or send feedback (GitHub Issues preferred; X DM, QQ, and WeChat available, ⌘/)"
        )

        let alreadyStarred = defaults.bool(forKey: hasStarredKey)
        starButton = grid.place(
            LaunchActionButton(
                starButtonTitle,
                symbol: alreadyStarred ? "star.fill" : "star",
                symbolTint: .systemOrange
            ) { [weak self] _ in
                self?.showStarSupportModal()
            },
            454, 8, 102, 29
        )
        starButton.font = .systemFont(ofSize: 12, weight: .medium)
        starButton.toolTip = L(
            "免费开源项目，去 GitHub 给作者点一颗 Star 支持持续更新",
            ja: "無料オープンソースです。GitHub で Star を押して継続開発を応援できます",
            en: "Free & open source — star on GitHub to support ongoing updates"
        )

        aboutButton = grid.place(
            LaunchActionButton(
                L("关于作者", ja: "作者紹介", en: "About"),
                symbol: "person.crop.circle.fill",
                symbolTint: .systemPurple
            ) { [weak self] _ in
                self?.showAbout()
            },
            560, 8, 92, 29
        )
        aboutButton.font = .systemFont(ofSize: 12, weight: .medium)
        aboutButton.toolTip = L(
            "关于作者小宇与宇数工作室（B 站 / 公众号 / 宇数小店 / 官网 yushu.ing）",
            ja: "作者・小宇と Yushu Studio について（SNS・Yushu ショップ・公式サイト）",
            en: "About Xiaoyu & Yushu Studio (social links, Yushu Shop & yushu.ing)"
        )

        moreButton = grid.place(
            LaunchActionButton(L("更多", ja: "その他", en: "More"), symbol: "ellipsis", iconOnly: true) { [weak self] sender in
                self?.showMoreMenu(sender)
            },
            659, 8, 29, 29
        )
        layoutTopbarPills()
        heading = grid.addText(L("你要解锁什么？", ja: "何を有効にしますか？", en: "What to unlock?"), 28, 46, 440, 34, size: 23, weight: .bold, alignment: .left)
        statusBadge = GlassBadgePill(text: L("正在体检…", ja: "診断中…", en: "Checking…"), tint: .secondaryLabelColor, fontSize: 10.5)
        grid.place(statusBadge, 28, 80, 110, 20)
        statusBadge.setLoading(true)

        routeGuideButton = grid.place(
            LaunchActionButton(
                L("路线怎么选？", ja: "ルート比較", en: "Compare Routes"),
                symbol: "arrow.triangle.branch",
                symbolTint: .controlAccentColor
            ) { [weak self] _ in
                self?.showAIRouteGuideModal(originScenario: nil)
            },
            146, 80, 108, 20
        )
        routeGuideButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        routeGuideButton.toolTip = L(
            "对比「免关 SIP 千问换任意模型」与「恢复模式全套海外解锁」两条路线，随时可互换",
            ja: "「SIP 不要 Qwen 橋」と「リカバリ海外フル解除」の 2 ルートを比較（いつでも切替可）",
            en: "Compare the Zero-SIP Qwen Bridge route vs. the Full Overseas Recovery route (switchable anytime)"
        )
        routeGuideButton.isHidden = true
        routeGuideButton.isEnabled = false

        updatePillButton = grid.place(
            LaunchActionButton(
                L("有新版本", ja: "新着あり", en: "Update"),
                symbol: "arrow.down.circle.fill",
                symbolTint: .systemBlue
            ) { [weak self] _ in
                self?.openUpdateModal(triggerCheck: false)
            },
            260, 80, 96, 20
        )
        updatePillButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        updatePillButton.isHidden = true
        updatePillButton.isEnabled = false

        recoveryButton = grid.place(
            LaunchActionButton(L("安全回退", ja: "安全な復元", en: "Restore"), symbol: "arrow.counterclockwise", symbolTint: .secondaryLabelColor) { [weak self] _ in
                self?.openRecoveryCard()
            },
            572, 48, 100, 36
        )
        recoveryButton.font = .systemFont(ofSize: 12.5, weight: .medium)
        recoveryButton.toolTip = L(
            "安全回退与系统升级准备：一键恢复定位与国家码、还原地区、清理千问桥接或卸载区码扩展 (⌘0)",
            ja: "安全な復元・OS 更新準備：位置・国コード復元、システム地域復元、Qwen ブリッジ／地域拡張の解除 (⌘0)",
            en: "Safe Restore & macOS Update Prep: restore location/country code, system region, Qwen Bridge, or RegionSpoof (⌘0)"
        )
        recoveryButton.isEnabled = false

        batchAIButton = grid.place(
            LaunchActionButton(L("交给 AI 全搞定", ja: "AI におまかせ", en: "Fix with AI"), symbol: "sparkles", primary: true) { [weak self] _ in
                self?.handoffToAI(nil)
            },
            538, 48, 134, 36
        )
        batchAIButton.font = .systemFont(ofSize: 12.5, weight: .semibold)
        batchAIButton.toolTip = L(
            "一键打包所有未完成待办，复制后发给电脑上的 AI 帮你全办完 (⇧⌘P)",
            ja: "未完了ステップをまとめてコピーし、PC 上の AI へワンクリックで依頼 (⇧⌘P)",
            en: "Bundle all remaining steps and hand off to your AI assistant in one click (⇧⌘P)"
        )
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)
        layoutHeaderActions(hasPending: false)

        for (i, tileID) in LaunchpadTileID.allCases.enumerated() {
            let tile = LaunchTileButton(tileID, index: i) { [weak self] in self?.openTile(tileID) }
            tile.toolTip = tileID.tileCaption
            grid.place(tile, 28 + CGFloat(i % 4) * 164, 114 + CGFloat(i / 4) * 134, 152, 122)
            tiles[tileID] = tile
        }
    }

    @objc private func motionPreferenceChanged() {
        for tile in tiles.values { tile.updateLoading() }
        statusBadge.setLoading(statusBadge.isLoading)
        cleanlinessButton.setLoading(cleanlinessButton.isLoading)
        overlay?.updateBusyIndicator()
        updateStarRepoBadgeUI()
    }

    func buildLanguageMenu() -> NSMenu {
        let currentPref = AppLanguageManager.loadPreference(from: defaults)
        let currentLang = AppLanguageManager.current
        let menu = NSMenu(title: L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language"))
        menu.autoenablesItems = false
        for pref in AppLanguagePreference.allCases {
            let item = MenuClosureItem(pref.menuTitle(current: currentLang)) { [weak self] in
                self?.setLanguagePreference(pref)
            }
            item.state = (currentPref == pref) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func setLanguagePreference(_ preference: AppLanguagePreference) {
        guard !busyOperation else { NSSound.beep(); return }
        let resolved = AppLanguageManager.apply(preference: preference, defaults: defaults)
        if overlay != nil {
            dismissOverlay()
        }
        window?.title = L("Mac解锁助手", ja: "MacOverseas", en: "MacOverseas")
        macGPSButton?.updateAppearance(title: L("MacGPS 定位", ja: "MacGPS 位置", en: "MacGPS"))
        macGPSButton?.toolTip = L(
            "打开配套定位工具 MacGPS（自由选点、大陆/港澳台纠偏、与本软件备份互通，⌘L）",
            ja: "連携ツール MacGPS を開く（地図から自由指定・GCJ-02 補正・バックアップ共通、⌘L）",
            en: "Open companion tool MacGPS (map picker, GCJ-02 offset fix, shared backup, ⌘L)"
        )
        cleanlinessButton?.toolTip = L(
            "查看网络纯净度评分、IP 属性、多出口一致性与防泄漏检测 (⌘K)",
            ja: "ネットワーク清浄度スコア・IP種別・出口一致・リーク診断を表示 (⌘K)",
            en: "View network cleanliness score, IP type, exit consistency, and leak checks (⌘K)"
        )
        feedbackButton?.updateAppearance(title: L("问题反馈", ja: "お問合せ", en: "Support"))
        feedbackButton?.toolTip = L(
            "遇到问题或建议？优先 GitHub 提交 Issue，也可通过 QQ 频道、公众号或 X 私信反馈 (⌘/)",
            ja: "不具合報告やご要望はこちら（GitHub Issue 推奨・X DM / QQ / WeChat 対応、⌘/）",
            en: "Report bugs or send feedback (GitHub Issues preferred; X DM, QQ, and WeChat available, ⌘/)"
        )
        let alreadyStarred = defaults.bool(forKey: hasStarredKey)
        starButton?.updateAppearance(
            title: starButtonTitle,
            symbol: alreadyStarred ? "star.fill" : "star",
            symbolTint: .systemOrange
        )
        starButton?.toolTip = L(
            "免费开源项目，去 GitHub 给作者点一颗 Star 支持持续更新",
            ja: "無料オープンソースです。GitHub で Star を押して継続開発を応援できます",
            en: "Free & open source — star on GitHub to support ongoing updates"
        )
        aboutButton?.updateAppearance(title: L("关于作者", ja: "作者紹介", en: "About"))
        aboutButton?.toolTip = L(
            "关于作者小宇与宇数工作室（B 站 / 公众号 / 宇数小店 / 官网 yushu.ing）",
            ja: "作者・小宇と Yushu Studio について（SNS・Yushu ショップ・公式サイト）",
            en: "About Xiaoyu & Yushu Studio (social links, Yushu Shop & yushu.ing)"
        )
        moreButton?.setAccessibilityLabel(L("更多", ja: "その他", en: "More"))
        moreButton?.toolTip = L("更多", ja: "その他", en: "More")
        layoutTopbarPills()
        recoveryButton?.updateAppearance(title: L("安全回退", ja: "安全な復元", en: "Restore"))
        recoveryButton?.toolTip = L(
            "安全回退与系统升级准备：一键恢复定位与国家码、还原地区、清理千问桥接或卸载区码扩展 (⌘0)",
            ja: "安全な復元・OS 更新準備：位置・国コード復元、システム地域復元、Qwen ブリッジ／地域拡張の解除 (⌘0)",
            en: "Safe Restore & macOS Update Prep: restore location/country code, system region, Qwen Bridge, or RegionSpoof (⌘0)"
        )
        batchAIButton?.updateAppearance(title: L("交给 AI 全搞定", ja: "AI におまかせ", en: "Fix with AI"))
        batchAIButton?.toolTip = L(
            "一键打包所有未完成待办，复制后发给电脑上的 AI 帮你全办完 (⇧⌘P)",
            ja: "未完了ステップをまとめてコピーし、PC 上の AI へワンクリックで依頼 (⇧⌘P)",
            en: "Bundle all remaining steps and hand off to your AI assistant in one click (⇧⌘P)"
        )
        routeGuideButton?.updateAppearance(title: L("路线怎么选？", ja: "ルート比較", en: "Compare Routes"))
        routeGuideButton?.toolTip = L(
            "对比「免关 SIP 千问换任意模型」与「恢复模式全套海外解锁」两条路线，随时可互换",
            ja: "「SIP 不要 Qwen 橋」と「リカバリ海外フル解除」の 2 ルートを比較（いつでも切替可）",
            en: "Compare the Zero-SIP Qwen Bridge route vs. the Full Overseas Recovery route (switchable anytime)"
        )
        for tile in tiles.values { tile.refreshLocalization() }
        setupMainMenu()

        if let currentState = state, !checking {
            apply(snapshot: currentState.snapshot, confirmed: currentState.manualConfirmed, preserveLastChecked: true)
        } else {
            heading?.stringValue = L("你要解锁什么？", ja: "何を有効にしますか？", en: "What to unlock?")
            layoutHeaderActions(hasPending: false)
            cleanlinessButton?.updateAppearance(title: L("网络体检中…", ja: "回線診断中…", en: "Checking Net…"), symbol: "ellipsis.circle", symbolTint: .secondaryLabelColor)
            lastStatusBadgeWidth = statusBadge?.update(text: L("正在体检…", ja: "診断中…", en: "Checking…"), tint: .secondaryLabelColor, width: 110...250) ?? 110
            layoutStatusRow()
        }
        let hudMessage: String
        switch resolved {
        case .zhHans: hudMessage = "已切换界面语言为简体中文"
        case .ja: hudMessage = "表示言語を日本語に切り替えました"
        case .en: hudMessage = "Switched language to English"
        }
        FloatingPasteHUD.shared.show(
            message: hudMessage,
            symbol: "globe",
            tint: .controlAccentColor
        )
    }

    private func setupMainMenu() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let m = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
            return m
        }
        let appName = L("Mac解锁助手", ja: "MacOverseas", en: "MacOverseas")
        let app = submenu(appName)
        app.addItem(MenuClosureItem(L("关于 Mac解锁助手", ja: "MacOverseas について", en: "About MacOverseas")) { [weak self] in self?.showAbout() })
        app.addItem(MenuClosureItem(L("检查更新…", ja: "アップデートを確認…", en: "Check for Updates…"), key: "u") { [weak self] in self?.openUpdateModal(triggerCheck: true) })
        app.addItem(.separator())
        app.addItem(withTitle: L("隐藏 Mac解锁助手", ja: "MacOverseas を隠す", en: "Hide MacOverseas"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("退出 Mac解锁助手", ja: "MacOverseas を終了", en: "Quit MacOverseas"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu(L("编辑", ja: "編集", en: "Edit"))
        edit.addItem(withTitle: L("剪切", ja: "カット", en: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制", ja: "コピー", en: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴", ja: "ペースト", en: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选", ja: "すべてを選択", en: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let launch = submenu(L("功能", ja: "機能", en: "Features"))
        for (i, tileID) in LaunchpadTileID.allCases.enumerated() {
            launch.addItem(MenuClosureItem(tileID.tileCaption, key: String(i + 1)) { [weak self] in self?.openTile(tileID) })
        }
        launch.addItem(.separator())
        launch.addItem(MenuClosureItem(L("安全回退与升级准备…", ja: "安全な復元・更新準備…", en: "Safe Restore & Update Prep…"), key: "0") { [weak self] in self?.openRecoveryCard() })

        let tools = submenu(L("操作", ja: "操作", en: "Actions"))
        tools.addItem(MenuClosureItem(L("重新检测", ja: "再診断", en: "Recheck"), key: "r") { [weak self] in self?.refreshAll() })
        tools.addItem(MenuClosureItem(L("网络纯净度体检", ja: "ネットワーク清浄度診断", en: "Network Cleanliness Check"), key: "k") { [weak self] in self?.showProxyCleanlinessModal() })
        let aiAll = MenuClosureItem(L("一键交给 AI 全搞定", ja: "AI にまとめておまかせ", en: "Fix All with AI"), key: "p") { [weak self] in self?.handoffToAI(nil) }
        aiAll.keyEquivalentModifierMask = [.command, .shift]
        tools.addItem(aiAll)
        tools.addItem(MenuClosureItem(L("MacGPS 定位工具", ja: "MacGPS 位置ツール", en: "MacGPS Location Tool"), key: "l") { [weak self] in self?.showMacGPSModal() })
        tools.addItem(MenuClosureItem(L("打开网页版指南", ja: "Web ガイドを開く", en: "Open Web Guide"), key: "g") { [weak self] in self?.openExternalURL(LocalSystemInspector.localizedWebGuideURL) })
        tools.addItem(.separator())
        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language")
        tools.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()
        tools.addItem(.separator())
        tools.addItem(MenuClosureItem(L("问题反馈…", ja: "不具合報告・お問合せ…", en: "Support & Feedback…"), key: "/") { [weak self] in self?.showFeedbackModal() })
        tools.addItem(MenuClosureItem(L("给作者加 Star（GitHub）", ja: "GitHub で Star 応援", en: "Star on GitHub")) { [weak self] in self?.showStarSupportModal() })

        let windows = submenu(L("窗口", ja: "ウインドウ", en: "Window"))
        windows.addItem(withTitle: L("最小化", ja: "しまう", en: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: L("关闭", ja: "閉じる", en: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let reload = MenuClosureItem(checking ? L("正在体检…", ja: "診断中…", en: "Checking…") : L("重新检测", ja: "再診断", en: "Recheck"), key: "r") { [weak self] in self?.refreshAll() }
        reload.isEnabled = !checking && !busyOperation
        menu.addItem(reload)

        let aiSub = buildPreferredAIMenu(onChange: nil)
        menu.addItem(withTitle: L("复制后自动打开 AI", ja: "コピー後に自動で開く AI", en: "Auto-Open AI After Copy"), action: nil, keyEquivalent: "").submenu = aiSub

        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language")
        menu.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()

        if let state, !checking {
            menu.addItem(.separator())
            menu.addItem(MenuClosureItem(L("安全回退与升级准备…", ja: "安全な復元・更新準備…", en: "Safe Restore & Update Prep…"), key: "0") { [weak self] in
                self?.openRecoveryCard()
            })
            menu.addItem(MenuClosureItem(L("网络纯净度体检…", ja: "ネットワーク清浄度診断…", en: "Network Cleanliness Check…"), key: "k") { [weak self] in
                self?.showProxyCleanlinessModal()
            })
            if state.supportsAppleIntelligenceVersionGuide {
                menu.addItem(MenuClosureItem(L("Apple 智能版本差异（27.3 / 非 27.3）…", ja: "Apple Intelligence OS 比較（27.3／他版）…", en: "Apple Intelligence OS Differences (27.3 vs. Others)…")) { [weak self] in
                    self?.showAppleIntelligenceVersionModal()
                })
            }
            if state.snapshot.isEligibleForQwenBridgeUI {
                menu.addItem(MenuClosureItem(L("千问借壳换大模型（免关 SIP · 27.3）…", ja: "Qwen ブリッジでモデル切替（SIP 不要 · 27.3）…", en: "Qwen Bridge: Any AI Model (No SIP · 27.3)…")) { [weak self] in
                    self?.showQwenBridgeModal()
                })
            }
            if state.shouldOfferAIRouteGuide {
                menu.addItem(MenuClosureItem(L("路线怎么选（免 SIP vs 全套海外）…", ja: "2つのAIルートの選び方…", en: "Compare AI Routes (No SIP vs. Full Overseas)…")) { [weak self] in
                    self?.showAIRouteGuideModal(originScenario: nil)
                })
            }
            menu.addItem(MenuClosureItem(L("查看脱敏体检详情", ja: "匿名化診断レポートを表示", en: "View Redacted Diagnostic Report")) { [weak self] in
                self?.showDocument(title: L("脱敏体检详情（不含坐标与 IP）", ja: "匿名化診断レポート（座標・実IPなし）", en: "Redacted Report (No Coordinates or IP)"), text: state.sanitizedReport)
            })
            menu.addItem(MenuClosureItem(L("代理规则…", ja: "プロキシルール…", en: "Proxy Rules…")) { [weak self] in
                self?.showProxyRules()
            })

            if !state.manualConfirmed.isEmpty {
                menu.addItem(MenuClosureItem(L("重置手动确认项", ja: "手動確認済み項目をリセット", en: "Reset Manual Confirmations")) { [weak self] in
                    guard let self else { return }
                    self.defaults.set([String](), forKey: self.manualDoneKey)
                    self.apply(snapshot: state.snapshot, confirmed: [])
                })
            }
        }
        menu.addItem(.separator())
        menu.addItem(MenuClosureItem(L("需要地图自由选点？打开 MacGPS", ja: "地図で自由に地点指定？ MacGPS を開く", en: "Need Free Map Picker? Open MacGPS")) { [weak self] in self?.openExternalMacGPS() })
        menu.addItem(MenuClosureItem(L("打开网页版指南", ja: "Web ガイドを開く", en: "Open Web Guide")) { [weak self] in self?.openExternalURL(LocalSystemInspector.localizedWebGuideURL) })
        menu.addItem(MenuClosureItem(L("问题反馈…", ja: "不具合報告・お問合せ…", en: "Support & Feedback…"), key: "/") { [weak self] in self?.showFeedbackModal() })
        menu.addItem(MenuClosureItem(L("给作者加 Star（GitHub）", ja: "GitHub で Star 応援", en: "Star on GitHub")) { [weak self] in self?.showStarSupportModal() })
        let updateMenuTitle: String = {
            switch updater.state {
            case .readyToInstall(let rel, _, _):
                return L("重启安装 v\(rel.version)…", ja: "再起動して v\(rel.version) を適用…", en: "Restart to Update v\(rel.version)…")
            case .available(let rel):
                return L("新版本 v\(rel.version) 可更新…", ja: "新バージョン v\(rel.version) を確認…", en: "Update Available (v\(rel.version))…")
            default:
                return L("检查更新…", ja: "アップデートを確認…", en: "Check for Updates…")
            }
        }()
        let updateMenuItem = MenuClosureItem(updateMenuTitle, key: "u") { [weak self] in
            guard let self else { return }
            let shouldCheck: Bool
            switch self.updater.state {
            case .available, .readyToInstall, .downloading, .installing: shouldCheck = false
            default: shouldCheck = true
            }
            self.openUpdateModal(triggerCheck: shouldCheck)
        }
        updateMenuItem.isEnabled = !busyOperation && !updater.isBusyInstalling
        menu.addItem(updateMenuItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    private func refreshAll(resume scenario: ScenarioID? = nil, openCleanliness: Bool = false) {
        guard !checking, !busyOperation else { return }
        recheckOnReturn = nil
        recheckQwenBridgeOnReturn = false
        refreshToken += 1
        let token = refreshToken
        dismissOverlay()
        checking = true
        recoveryButton.isEnabled = false
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)
        routeGuideButton.isEnabled = false
        routeGuideButton.isHidden = true
        layoutHeaderActions(hasPending: false)
        cleanlinessButton.isEnabled = false
        cleanlinessButton.setLoading(true)
        cleanlinessButton.updateAppearance(title: L("网络体检中…", ja: "回線診断中…", en: "Checking Net…"), symbol: "ellipsis.circle", symbolTint: .secondaryLabelColor)
        lastStatusBadgeWidth = statusBadge.update(text: L("正在体检…", ja: "診断中…", en: "Checking…"), tint: .secondaryLabelColor, width: 110...250)
        statusBadge.setLoading(true)
        layoutStatusRow()
        for tile in tiles.values { tile.setStatus(.checking) }

        LiveNetworkProber.runAllProbes { [weak self] probes in
            DispatchQueue.global(qos: .userInitiated).async {
                let snap = LocalSystemInspector.readSnapshot(probes: probes)
                DispatchQueue.main.async { [weak self] in
                    guard let self, token == self.refreshToken else { return }
                    let saved = self.defaults.stringArray(forKey: self.manualDoneKey) ?? []
                    let prev = self.state
                    self.apply(snapshot: snap, confirmed: Set(saved))
                    if openCleanliness {
                        self.showProxyCleanlinessModal()
                    } else if let scenario {
                        if self.state?.remainingSteps(for: scenario).isEmpty == true,
                           let milestone = self.consumeUnlockMilestone(previous: prev) {
                            self.showStarSupportModal(context: milestone)
                        } else {
                            self.openManualStep(scenario)
                        }
                    } else if self.overlay == nil,
                              let milestone = self.consumeUnlockMilestone(previous: prev) {
                        self.showStarSupportModal(context: milestone)
                    }
                }
            }
        }
    }

    private func consumeUnlockMilestone(previous: LaunchpadState?) -> StarPromptContext? {
        guard let current = self.state else { return nil }
        let (milestone, updated) = StarPromptCoordinator.evaluateUnlockMilestone(
            previous: previous,
            current: current,
            flags: starFlags
        )
        starFlags = updated
        return milestone
    }

    private func cleanlinessTint(for grade: ProxyCleanlinessGrade) -> NSColor {
        switch grade {
        case .excellent: return .systemGreen
        case .good: return .systemBlue
        case .fair: return .systemOrange
        case .poor: return .systemRed
        case .pending, .unavailable: return .secondaryLabelColor
        }
    }

    func apply(snapshot: SystemEnvironmentSnapshot, confirmed: Set<String>, preserveLastChecked: Bool = false) {
        let previousState = self.state
        checking = false
        if !preserveLastChecked {
            lastChecked = Date()
        }
        let nextState = LaunchpadState(snapshot: snapshot, manualConfirmed: confirmed)
        self.state = nextState

        // Passively record pending history (survives Mac reboot) without consuming one-time celebration prompts.
        let (_, observed) = StarPromptCoordinator.evaluateUnlockMilestone(
            previous: previousState,
            current: nextState,
            flags: starFlags
        )
        var passive = starFlags
        passive.seenAIPending = passive.seenAIPending || observed.seenAIPending
        passive.seenAnyPending = passive.seenAnyPending || observed.seenAnyPending
        starFlags = passive

        for (index, tileID) in LaunchpadTileID.allCases.enumerated() {
            tiles[tileID]?.setStatus(nextState.status(forTile: tileID), delay: Double(index) * 0.026)
        }
        if let qbTile = tiles[.qwenBridge] {
            if snapshot.qwenBridge.running && !snapshot.qwenBridge.model.isEmpty {
                qbTile.toolTip = "\(LaunchpadTileID.qwenBridge.tileCaption) · \(snapshot.qwenBridge.model)"
            } else {
                qbTile.toolTip = LaunchpadTileID.qwenBridge.tileCaption
            }
        }

        let clean = nextState.cleanlinessReport
        let wasLoading = cleanlinessButton.isLoading
        cleanlinessButton.setLoading(false)
        cleanlinessButton.updateAppearance(
            title: clean.topbarLabel,
            symbol: clean.grade.symbolName,
            symbolTint: cleanlinessTint(for: clean.grade)
        )
        layoutTopbarPills()
        cleanlinessButton.isEnabled = (overlay == nil)
        if wasLoading, let layer = cleanlinessButton.layer {
            GlassMotion.spring(layer, from: GlassMotion.centered(layer, scale: 0.97, offsetY: 3))
        }

        let badgeTint: NSColor = (snapshot.probes.pepGcc == "CN" || snapshot.probes.pepGcc == nil)
            ? .systemOrange
            : (snapshot.regionClass.isChinaMainland ? .controlAccentColor : .systemGreen)
        statusBadge.setLoading(false)
        let showRouteGuide = nextState.shouldOfferAIRouteGuide
        let showUpdatePill = updater.shouldShowHeaderPill
        let badgeUpperW = computeStatusBadgeMaxWidth(showRouteGuide: showRouteGuide, showUpdatePill: showUpdatePill)
        lastStatusBadgeWidth = statusBadge.update(text: nextState.compactStatusChipText, tint: badgeTint, width: 110...badgeUpperW)
        layoutStatusRow()

        let hasPending = !nextState.pendingScenarios.isEmpty
        batchAIButton.isEnabled = overlay == nil && hasPending
        batchAIButton.setVisible(hasPending)

        recoveryButton.isEnabled = (overlay == nil)
        layoutHeaderActions(hasPending: hasPending)

        let title = hasPending ? L("你要解锁什么？", ja: "何を有効にしますか？", en: "What to unlock?") : L("全部已就绪", ja: "すべて準備完了", en: "All Set")
        if heading.stringValue != title {
            GlassMotion.crossfade(heading)
            heading.stringValue = title
        }
    }

    private func openRecoveryCard() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        showRecoveryCard(state.snapshot)
    }

    private func layoutTopbarPills() {
        guard let macGPSButton, let cleanlinessButton, let feedbackButton, let starButton, let aboutButton, let moreButton else { return }
        let minLeft: CGFloat = 84
        let rightEdge: CGFloat = 688
        let gap: CGFloat = 4
        let moreW: CGFloat = 29
        let pillH: CGFloat = 29
        let pillY: CGFloat = 8

        let cleanlinessCandidates: [String] = {
            switch AppLanguageManager.current {
            case .zhHans: return ["纯净度 100 · 极纯净", "纯净度 25 · 风险高", "纯净度 25 · 高风险", "网络体检中…", "网络未检测"]
            case .ja: return ["清浄度 100 · 優秀", "清浄度 25 · 危険", "回線診断中…", "回線未診断"]
            case .en: return ["Purity 100 · Good", "Purity 100 · Pure", "Purity 25 · Risk", "Checking Net…", "Net Unchecked"]
            }
        }()

        func minWidth(for button: LaunchActionButton, candidates: [String], minIconW: CGFloat = 0) -> CGFloat {
            let font = button.font ?? NSFont.systemFont(ofSize: 12, weight: .medium)
            let maxTextW = candidates.reduce(CGFloat(0)) { best, label in
                max(best, ceil((label as NSString).size(withAttributes: [.font: font]).width))
            }
            let iconW = max(minIconW, ceil(button.image?.size.width ?? 0))
            // Matches LaunchActionButton.draw(_:) horizontalPad * 2 (20) + icon-title gap (5) + 1pt safety breathing
            return maxTextW + iconW + 26
        }

        let pills: [(LaunchActionButton, CGFloat)] = [
            (macGPSButton, minWidth(for: macGPSButton, candidates: [macGPSButton.title])),
            (cleanlinessButton, minWidth(for: cleanlinessButton, candidates: cleanlinessCandidates + [cleanlinessButton.title], minIconW: 16)),
            (feedbackButton, minWidth(for: feedbackButton, candidates: [feedbackButton.title])),
            (starButton, minWidth(for: starButton, candidates: [starButton.title])),
            (aboutButton, minWidth(for: aboutButton, candidates: [aboutButton.title])),
        ]

        let totalMinW = pills.reduce(CGFloat(0)) { $0 + $1.1 } + moreW + gap * CGFloat(pills.count)
        let slack = max(0, (rightEdge - minLeft) - totalMinW)
        let extraPerPill = min(6, floor(slack / CGFloat(pills.count)))
        let widths = pills.map { $0.1 + extraPerPill }
        let usedW = widths.reduce(0, +) + moreW + gap * CGFloat(pills.count)
        var x = max(minLeft, rightEdge - usedW)

        for (index, item) in pills.enumerated() {
            let w = widths[index]
            item.0.frame = NSRect(x: x, y: pillY, width: w, height: pillH)
            x += w + gap
        }
        moreButton.frame = NSRect(x: x, y: pillY, width: moreW, height: pillH)
    }

    private func layoutHeaderActions(hasPending: Bool) {
        let rightEdge: CGFloat = 672
        let gap: CGFloat = 6
        let batchW: CGFloat = 134
        let recW: CGFloat = AppLanguageManager.current == .ja ? 108 : 100

        var cursor = rightEdge
        if hasPending {
            batchAIButton.frame = NSRect(x: cursor - batchW, y: 48, width: batchW, height: 36)
            cursor -= (batchW + gap)
        } else {
            batchAIButton.frame = NSRect(x: rightEdge - batchW, y: 48, width: batchW, height: 36)
        }
        recoveryButton.frame = NSRect(x: cursor - recW, y: 48, width: recW, height: 36)
        let headingMaxW = max(180, recoveryButton.frame.minX - 28 - 10)
        heading.frame = NSRect(x: 28, y: 46, width: headingMaxW, height: 34)
    }

    // MARK: - Modal Overlay Presentation

    private func dismissOverlay() {
        guard !busyOperation && !updater.isBusyInstalling else { return }
        activeStarContext = nil
        window.makeFirstResponder(nil)
        modalFieldDelegate = nil
        updateModalActive = false
        updateModalRenderedKind = nil
        updateProgressBar = nil
        updateProgressStepLabel = nil
        updateProgressDetailLabel = nil
        let departing = overlay
        overlay = nil
        departing?.dismissAnimated()
        if departing != nil { surface.setDimmed(false) }
        surface.grid.setAccessibilityHidden(false)
        for tile in tiles.values { tile.isEnabled = true }
        macGPSButton.isEnabled = true
        cleanlinessButton.isEnabled = !checking
        feedbackButton.isEnabled = true
        starButton.isEnabled = true
        aboutButton.isEnabled = true
        moreButton.isEnabled = true
        recoveryButton.isEnabled = !checking && state != nil
        batchAIButton.isEnabled = !checking && state?.pendingScenarios.isEmpty == false
        routeGuideButton.isEnabled = !checking && state?.shouldOfferAIRouteGuide == true
        updatePillButton.isEnabled = updater.shouldShowHeaderPill
    }

    private func presentPopover(width: CGFloat, height: CGFloat, allowDismiss: Bool = true) -> FlippedView {
        activeStarContext = nil
        modalFieldDelegate = nil
        updateModalActive = false
        updateModalRenderedKind = nil
        updateProgressBar = nil
        updateProgressStepLabel = nil
        updateProgressDetailLabel = nil
        if let previous = overlay {
            window.makeFirstResponder(nil)
            modalFieldDelegate = nil
            previous.dismissAnimated()
        } else {
            surface.setDimmed(true)
        }
        for tile in tiles.values { tile.isEnabled = false }
        recoveryButton.isEnabled = false
        batchAIButton.isEnabled = false
        routeGuideButton.isEnabled = false
        updatePillButton.isEnabled = false
        macGPSButton.isEnabled = false
        cleanlinessButton.isEnabled = false
        feedbackButton.isEnabled = false
        starButton.isEnabled = false
        aboutButton.isEnabled = false
        moreButton.isEnabled = false
        surface.grid.setAccessibilityHidden(true)
        let modal = GlassModalOverlay(over: surface, width: width, height: height, allowDismiss: allowDismiss) { [weak self] in
            if allowDismiss { self?.dismissOverlay() }
        }
        overlay = modal
        return modal.body
    }

    private func showBusyModal(title: String, detail: String) {
        let body = presentPopover(width: 372, height: 158, allowDismiss: false)
        overlay?.addBusyIndicator()
        let headline = body.addText(title, 20, 68, 332, 24, size: 16, weight: .semibold)
        let subtitle = body.addText(detail, 20, 96, 332, 38, size: 12.5, secondary: true)
        GlassMotion.enter(headline, scale: 1, drop: 4, delay: 0.025)
        GlassMotion.enter(subtitle, scale: 1, drop: 4, delay: 0.055)
    }

    private func showNotice(
        title: String,
        details: String,
        glyph: String,
        tint: NSColor = .controlAccentColor,
        primaryTitle: String? = nil,
        primaryAction: (() -> Void)? = nil,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        secondaryButtonAction: ((NSButton) -> Void)? = nil
    ) {
        let resolvedPrimaryTitle = primaryTitle ?? L("好的", ja: "OK", en: "OK")
        let detailW: CGFloat = 362
        let measureField = NSTextField(wrappingLabelWithString: details)
        measureField.font = .systemFont(ofSize: 12.5, weight: .regular)
        measureField.alignment = .center
        let measuredH = ceil(measureField.sizeThatFits(NSSize(width: detailW, height: 240)).height)
        let detailH = min(140, max(54, measuredH + 4))
        let buttonY = 94 + detailH + 12
        let modalH = min(334, buttonY + 34 + 18)
        let body = presentPopover(width: 406, height: modalH)
        let img = NSImageView()
        img.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
        img.contentTintColor = tint
        body.place(img, 181, 16, 44, 42)
        body.addText(title, 18, 64, 370, 26, size: 17.5, weight: .semibold)
        body.addText(details, 22, 94, detailW, detailH, size: 12.5, secondary: true)
        if let secondaryTitle, (secondaryAction != nil || secondaryButtonAction != nil) {
            body.place(LaunchActionButton(secondaryTitle) { sender in
                if let secondaryButtonAction { secondaryButtonAction(sender) } else { secondaryAction?() }
            }, 28, buttonY, 170, 34)
            body.place(LaunchActionButton(resolvedPrimaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 208, buttonY, 170, 34)
        } else {
            body.place(LaunchActionButton(resolvedPrimaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 133, buttonY, 140, 34)
        }
    }

    // MARK: - Tile Flows

    func showAppleIntelligenceVersionModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let modalW: CGFloat = 568
        let modalH: CGFloat = 364
        let body = presentPopover(width: modalW, height: modalH)

        body.place(NSImageView(image: ScenarioID.appleIntelligence.launchIcon), 20, 16, 46, 46)
            .imageScaling = .scaleProportionallyUpOrDown
        body.addText(
            L("Apple 智能 · 先选择系统版本", ja: "Apple Intelligence · 先に OS を選択", en: "Apple Intelligence · Select macOS"),
            76, 16, 444, 24,
            size: 17, weight: .bold, alignment: .left
        )
        body.addText(
            state.appleIntelligenceVersionGuideSubtitle,
            76, 43, 448, 34,
            size: 11.5, secondary: true, alignment: .left
        )

        let cards = state.appleIntelligenceVersionCards()
        let cardY: CGFloat = 86
        let cardW: CGFloat = 258
        let cardH: CGFloat = 258
        let cardGap: CGFloat = 12
        var primaryCTA: NSButton?

        for (index, info) in cards.enumerated() {
            let cardX: CGFloat = 20 + CGFloat(index) * (cardW + cardGap)
            let card = FeedbackCardView(cornerRadius: 14, tone: info.isCurrentMac ? .accent : .neutral)
            body.place(card, cardX, cardY, cardW, cardH)

            let badgeTint: NSColor
            if info.isCurrentMac {
                badgeTint = .controlAccentColor
            } else if info.band == .macOS273Exact {
                badgeTint = .systemGreen
            } else {
                badgeTint = .secondaryLabelColor
            }
            let pill = GlassBadgePill(text: info.badgeText, tint: badgeTint, fontSize: 10)
            let pillW = min(cardW - 28, max(96, ceil(pill.fittingSize.width) + 12))
            card.place(pill, 14, 14, pillW, 20)

            card.addText(info.title, 14, 40, cardW - 28, 22, size: 14.5, weight: .semibold, alignment: .left)

            let subLabel = NSTextField(labelWithString: info.subtitle)
            subLabel.font = .systemFont(ofSize: 11, weight: .medium)
            subLabel.textColor = .secondaryLabelColor
            subLabel.lineBreakMode = .byTruncatingTail
            subLabel.isSelectable = false
            card.place(subLabel, 14, 63, cardW - 28, 17)

            let divider = NSBox()
            divider.boxType = .separator
            card.place(divider, 14, 85, cardW - 28, 1)

            var by: CGFloat = 93
            for bullet in info.bullets {
                let lbl = NSTextField(wrappingLabelWithString: bullet.text)
                lbl.font = .systemFont(ofSize: 11.5, weight: .regular)
                lbl.textColor = bullet.isCaution ? .secondaryLabelColor : .labelColor
                lbl.isSelectable = false
                card.place(lbl, 14, by, cardW - 28, 34)
                by += 37
            }

            let btnSymbol: String
            if info.isCurrentMac {
                btnSymbol = "checkmark.circle.fill"
            } else if info.band == .macOS273Exact {
                btnSymbol = "bolt.shield"
            } else {
                btnSymbol = "globe"
            }
            let btn = LaunchActionButton(info.buttonTitle, symbol: btnSymbol, primary: info.isCurrentMac) { [weak self] _ in
                self?.handleAppleIntelligenceVersionChoice(info.band)
            }
            btn.font = .systemFont(ofSize: 12.5, weight: info.isCurrentMac ? .semibold : .medium)
            card.place(btn, 14, cardH - 46, cardW - 28, 32)
            if info.isCurrentMac { primaryCTA = btn }

            GlassMotion.enter(card, scale: 0.975, drop: 5, delay: 0.02 + Double(index) * 0.035)
        }

        if let primaryCTA {
            window.makeFirstResponder(primaryCTA)
        }
    }

    private func handleAppleIntelligenceVersionChoice(_ band: AppleIntelligenceOSBand) {
        guard let state else { return }
        let isExact273 = state.isExactMacOS273Band
        let isBridgeBlocked = state.snapshot.isQwenBridgeBlockedByOS
        let osLabel = state.detectedOSDisplayLabel
        let softwareUpdateURL = "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"

        switch band {
        case .macOS273Exact:
            if isExact273 {
                openTile(.appleIntelligence, bypassVersionGuide: true)
                return
            }
            if isBridgeBlocked {
                if state.snapshot.regionClass.isChinaMainland {
                    showNotice(
                        title: L("本机已是 \(osLabel)（非 27.3）", ja: "本機は \(osLabel)（27.3 以外）です", en: "This Mac Runs \(osLabel) (Non-27.3)"),
                        details: L(
                            "苹果自 macOS 27.3.1 起拦截本地 CA，免 SIP「Siri 使用任何模型」仅限 27.3（单纯关 SIP 亦无效，且不建议降级）。\n\n27.3.1+ 国行解锁海外 Apple 智能 + 原生 ChatGPT，请直接走内置半关 SIP（--without kext）方案。",
                            ja: "macOS 27.3.1 以降はシステムが独自 CA を拒否するため、SIP 不要ブリッジは 27.3 限定です（SIP 無効化のみでも不可・ダウングレード非推奨）。\n\n27.3.1+ 中国本土版は内蔵の半 SIP（--without kext）海外解除へ進んでください。",
                            en: "macOS 27.3.1+ enforces System Root TLS, so Zero-SIP Any AI only works on 27.3 (disabling SIP alone won't fix it, and downgrading is unsafe).\n\nUse the built-in half-SIP (--without kext) overseas unlock for Global Apple Intelligence & native ChatGPT."
                        ),
                        glyph: "info.circle.fill",
                        tint: .controlAccentColor,
                        primaryTitle: L("继续海外版解锁", ja: "海外版解除へ", en: "Overseas Unlock"),
                        primaryAction: { [weak self] in
                            self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                        },
                        secondaryTitle: L("返回版本对比", ja: "比較へ戻る", en: "Back to Compare"),
                        secondaryAction: { [weak self] in
                            self?.showAppleIntelligenceVersionModal()
                        }
                    )
                } else {
                    showNotice(
                        title: L("本机已是 \(osLabel)（海外轨）", ja: "本機は \(osLabel)（海外枠）です", en: "This Mac Runs \(osLabel) (Global)"),
                        details: L(
                            "当前处于 \(osLabel) 海外轨，无需 27.3 千问桥接或关 SIP，直接继续补齐剩余步骤即可启用海外版 Apple 智能与原生 ChatGPT。",
                            ja: "\(osLabel) の海外枠のため、27.3 ブリッジや SIP 変更は不要です。このまま海外版 Apple Intelligence と純正 ChatGPT を設定できます。",
                            en: "This Mac is on the \(osLabel) overseas track—no 27.3 bridge or SIP changes needed. Continue directly to finish setting up Global Apple Intelligence & native ChatGPT."
                        ),
                        glyph: "info.circle.fill",
                        tint: .controlAccentColor,
                        primaryTitle: L("继续解锁", ja: "このまま続行", en: "Continue"),
                        primaryAction: { [weak self] in
                            self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                        },
                        secondaryTitle: L("返回版本对比", ja: "比較へ戻る", en: "Back to Compare"),
                        secondaryAction: { [weak self] in
                            self?.showAppleIntelligenceVersionModal()
                        }
                    )
                }
                return
            }
            if state.canDownloadMacOS273Installer {
                showNotice(
                    title: L("升级至 macOS 27.3（26C62）", ja: "macOS 27.3（26C62）へ更新", en: "Upgrade to macOS 27.3 (26C62)"),
                    details: L(
                        "本机为 \(osLabel)。系统设置更新会直接升至 27.3.1+（桥接已失效），点下方可通过苹果官方命令精准下载 27.3（约 18 GB，下完自动弹出安装器）。\n\n升级后请关闭「自动安装 macOS 更新」，或直接按非 27.3 走半关 SIP 解锁。",
                        ja: "本機は \(osLabel) です。通常更新は 27.3.1+ になります（ブリッジ不可）。下から Apple 公式コマンドで 27.3 のみ取得できます（約 18 GB・完了後に自動起動）。\n\n更新後は自動インストールをオフにするか、このまま半 SIP 解除へ進めます。",
                        en: "This Mac runs \(osLabel). Software Update jumps to 27.3.1+ (blocking the bridge). Click below to download exact macOS 27.3 via Apple's command (~18 GB, auto-launches).\n\nTurn off automatic OS installs after upgrading, or continue with half-SIP unlock now."
                    ),
                    glyph: "arrow.down.circle.fill",
                    tint: .systemBlue,
                    primaryTitle: L("终端下载 27.3", ja: "27.3 を端末取得", en: "Download 27.3"),
                    primaryAction: { [weak self] in
                        self?.launchMacOS273Downloader()
                    },
                    secondaryTitle: L("按非 27.3 继续", ja: "27.3 以外で続行", en: "Continue Now"),
                    secondaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                    }
                )
            } else if state.snapshot.regionClass.isChinaMainland {
                showNotice(
                    title: L("当前本机为 \(osLabel)（非 27.3）", ja: "本機は \(osLabel)（27.3 以外）です", en: "This Mac Runs \(osLabel) (Non-27.3)"),
                    details: L(
                        "免 SIP「Siri 使用任何模型」仅限 macOS 27.3（26C62）；目前软件更新会直接升至 27.3.1+（可免关 SIP 用国行原生千问，但桥接已失效）。\n\n如需海外版 + 原生 ChatGPT，直接按非 27.3 走半关 SIP 解锁即可。",
                        ja: "SIP 不要のモデル切替は macOS 27.3（26C62）限定です。現在のソフトウェア更新では 27.3.1+ になります（中国版標準 Qwen は SIP 不要ですがブリッジ不可）。\n\n海外版＋純正 ChatGPT はこのまま半 SIP 解除へ進んでください。",
                        en: "Zero-SIP Any AI only works on macOS 27.3 (26C62); Software Update now installs 27.3.1+ (native China Qwen without SIP, but bridge is blocked).\n\nFor Global Apple Intelligence & native ChatGPT, continue with half-SIP unlock now."
                    ),
                    glyph: "info.circle.fill",
                    tint: .systemBlue,
                    primaryTitle: L("按非 27.3 继续", ja: "27.3 以外で続行", en: "Continue Now"),
                    primaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                    },
                    secondaryTitle: L("打开软件更新", ja: "ソフトウェア更新", en: "Software Update"),
                    secondaryAction: { [weak self] in
                        self?.recheckOnReturn = .appleIntelligence
                        self?.openExternalURL(softwareUpdateURL)
                    }
                )
            } else {
                showNotice(
                    title: L("当前本机为 \(osLabel)（非 27.3）", ja: "本機は \(osLabel)（27.3 以外）です", en: "This Mac Runs \(osLabel) (Non-27.3)"),
                    details: L(
                        "外版机型在当前系统即可免关 SIP 解锁海外版 Apple 智能与原生 ChatGPT，无需 27.3 桥接；也可前往系统设置更新至最新 macOS。",
                        ja: "海外モデルはこのまま SIP 不要で Apple Intelligence と純正 ChatGPT を有効化できます（先に OS を更新することも可能です）。",
                        en: "Overseas Macs can already unlock Global Apple Intelligence & native ChatGPT on this version without disabling SIP—or you can update macOS first."
                    ),
                    glyph: "arrow.up.circle.fill",
                    tint: .systemBlue,
                    primaryTitle: L("按当前版本继续", ja: "このまま続行", en: "Continue Now"),
                    primaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                    },
                    secondaryTitle: L("打开软件更新", ja: "ソフトウェア更新", en: "Software Update"),
                    secondaryAction: { [weak self] in
                        self?.recheckOnReturn = .appleIntelligence
                        self?.openExternalURL(softwareUpdateURL)
                    }
                )
            }

        case .otherVersions:
            if !isExact273 {
                openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                return
            }
            if state.snapshot.isChinaAITrackBlockingChatGPT {
                showNotice(
                    title: L("本机已是 \(osLabel)", ja: "本機は \(osLabel) です", en: "This Mac Runs \(osLabel)"),
                    details: L(
                        "当前处于 macOS 27.3 国行千问轨，支持免关 SIP「Siri 使用任何模型」；如果你确定要改走与非 27.3 相同的半关 SIP 海外版解锁（含原生 ChatGPT），点右侧即可继续。",
                        ja: "現在は macOS 27.3 中国 Qwen 枠のため SIP 不要「Siri で任意モデル」が使えます。27.3 以外と同じ半 SIP 海外フル解除（純正 ChatGPT）を選ぶ場合は右から続行できます。",
                        en: "This Mac is on the macOS 27.3 China Qwen track with Zero-SIP \"Any AI for Siri\". If you specifically want the half-SIP full overseas unlock (native ChatGPT) used by non-27.3 Macs, continue on the right."
                    ),
                    glyph: "info.circle.fill",
                    tint: .controlAccentColor,
                    primaryTitle: L("按 27.3 继续", ja: "27.3 で続行", en: "Continue (27.3)"),
                    primaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true)
                    },
                    secondaryTitle: L("仍走海外版解锁", ja: "海外フル解除へ", en: "Overseas Unlock"),
                    secondaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                    }
                )
            } else {
                showNotice(
                    title: L("本机已是 \(osLabel)", ja: "本機は \(osLabel) です", en: "This Mac Runs \(osLabel)"),
                    details: L(
                        "检测到当前处于 \(osLabel) 海外轨，无需关 SIP 或千问桥接，直接按海外版流程补齐剩余步骤即可启用 Apple 智能与原生 ChatGPT。",
                        ja: "\(osLabel) の海外枠のため、SIP 変更や Qwen ブリッジ不要でそのまま Apple Intelligence と純正 ChatGPT を設定できます。",
                        en: "This Mac is already on the \(osLabel) overseas track—no SIP changes or Qwen Bridge needed. Continue directly to finish setting up Apple Intelligence & native ChatGPT."
                    ),
                    glyph: "info.circle.fill",
                    tint: .controlAccentColor,
                    primaryTitle: L("继续解锁", ja: "このまま続行", en: "Continue"),
                    primaryAction: { [weak self] in
                        self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                    },
                    secondaryTitle: L("返回版本对比", ja: "比較へ戻る", en: "Back to Compare"),
                    secondaryAction: { [weak self] in
                        self?.showAppleIntelligenceVersionModal()
                    }
                )
            }
        }
    }

    func showAIRouteGuideModal(originScenario: ScenarioID? = nil) {
        guard !checking, !busyOperation else { NSSound.beep(); return }
        let modalW: CGFloat = 544
        let modalH: CGFloat = 326
        let body = presentPopover(width: modalW, height: modalH)

        body.addText(
            L("两条路线怎么选？", ja: "2つのAIルートの選び方", en: "Choose Your AI Route"),
            22, 16, 460, 24,
            size: 17, weight: .bold, alignment: .left
        )
        body.addText(
            L(
                "国行 macOS 27.3+ 两种方案同一时刻二选一；装完随时可在「安全回退（⌘0）」一键卸载互换，不会锁死。",
                ja: "中国版 macOS 27.3+ では同時にどちらか一方のみ有効。「安全な復元（⌘0）」でいつでも解除・切替できます。",
                en: "On China macOS 27.3+, pick one route at a time. You can uninstall and switch anytime via Restore (⌘0)."
            ),
            22, 41, 500, 30,
            size: 11.5, secondary: true, alignment: .left
        )

        let cardY: CGFloat = 78
        let cardW: CGFloat = 244
        let cardH: CGFloat = 230
        let leftCard = FeedbackCardView(cornerRadius: 14, tone: .accent)
        let rightCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(leftCard, 22, cardY, cardW, cardH)
        body.place(rightCard, 278, cardY, cardW, cardH)

        func addRouteCard(
            _ card: FeedbackCardView,
            badgeText: String,
            badgeTint: NSColor,
            title: String,
            bullets: [(text: String, caution: Bool)],
            buttonTitle: String,
            buttonSymbol: String,
            primary: Bool,
            action: @escaping () -> Void
        ) {
            let pill = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 10)
            let pillW = min(cardW - 28, max(96, ceil(pill.fittingSize.width) + 12))
            card.place(pill, 14, 14, pillW, 20)
            card.addText(title, 14, 42, cardW - 28, 22, size: 14, weight: .semibold, alignment: .left)

            var by: CGFloat = 70
            for item in bullets {
                let lbl = NSTextField(wrappingLabelWithString: item.text)
                lbl.font = .systemFont(ofSize: 11.5, weight: .regular)
                lbl.textColor = item.caution ? .secondaryLabelColor : .labelColor
                lbl.isSelectable = false
                card.place(lbl, 14, by, cardW - 28, 32)
                by += 36
            }

            let btn = LaunchActionButton(buttonTitle, symbol: buttonSymbol, primary: primary) { _ in action() }
            btn.font = .systemFont(ofSize: 12.5, weight: primary ? .semibold : .medium)
            card.place(btn, 14, cardH - 46, cardW - 28, 32)
        }

        addRouteCard(
            leftCard,
            badgeText: L("推荐 · 免关 SIP", ja: "推奨 · SIP 不要", en: "Recommended · No SIP"),
            badgeTint: .systemGreen,
            title: L("千问换任意模型", ja: "Qwen 橋で任意モデル", en: "Any AI via Qwen Bridge"),
            bullets: [
                (L("✓ 不进恢复模式，Mac 照常开 iOS App", ja: "✓ リカバリ不要・iOS アプリも動作", en: "✓ No Recovery Mode; iOS apps stay working"), false),
                (L("✓ 国行自带 Apple 智能 + Siri 换任意模型", ja: "✓ Apple Intelligence + 任意の LLM へ接続", en: "✓ Built-in CN AI + Claude / GPT / DeepSeek"), false),
                (L("△ 不含海外原生 ChatGPT / News / 国际地图", ja: "△ 海外純正 ChatGPT / News / 地図は対象外", en: "△ Excludes native ChatGPT, News & Global Maps"), true),
            ],
            buttonTitle: L("选免 SIP 路线", ja: "SIP 不要ルートを選ぶ", en: "Use No-SIP Route"),
            buttonSymbol: "bolt.shield.fill",
            primary: true
        ) { [weak self] in
            guard let self else { return }
            self.defaults.set(true, forKey: self.seenAIRouteGuideKey)
            self.showQwenBridgeModal()
        }

        let overseasTarget = originScenario ?? .appleIntelligence
        addRouteCard(
            rightCard,
            badgeText: L("进阶 · 需恢复模式", ja: "上級 · リカバリ必要", en: "Advanced · Recovery"),
            badgeTint: .systemOrange,
            title: L("全套海外解锁", ja: "海外フル解除", en: "Full Overseas Unlock"),
            bullets: [
                (L("✓ 解锁海外 Apple 智能 + 原生 ChatGPT", ja: "✓ 海外 Apple Intelligence + 純正 ChatGPT", en: "✓ Global Apple Intelligence + native ChatGPT"), false),
                (L("✓ 同步畅用 Apple News、国际版 3D 地图", ja: "✓ Apple News・海外 3D マップも利用可", en: "✓ Includes Apple News & Global 3D Maps"), false),
                (L("△ 需恢复模式放行 kext（暂不可开 iOS App）", ja: "△ kext 許可が必要（iOS アプリ一時停止）", en: "△ Needs kext unlock (pauses iOS apps on Mac)"), true),
            ],
            buttonTitle: L("选全套海外路线", ja: "海外フル解除を選ぶ", en: "Use Overseas Route"),
            buttonSymbol: "globe",
            primary: false
        ) { [weak self] in
            guard let self else { return }
            self.defaults.set(true, forKey: self.seenAIRouteGuideKey)
            self.openTile(overseasTarget, bypassVersionGuide: true, bypassRouteGuide: true)
        }
    }

    private func openTile(_ tileID: LaunchpadTileID) {
        if let scenario = tileID.scenario {
            openTile(scenario)
            return
        }
        openQwenBridgeTile()
    }

    private func openQwenBridgeTile(bypassRouteGuide: Bool = false) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        if !bypassRouteGuide && state.shouldOfferAIRouteGuide && !defaults.bool(forKey: seenAIRouteGuideKey) {
            showAIRouteGuideModal(originScenario: nil)
            return
        }
        switch state.status(forTile: .qwenBridge) {
        case .bridgeRunning, .bridgeNeedsUpgrade, .bridgeNeedsQwen, .bridgeStopped, .bridgeReady:
            showQwenBridgeModal()
        case .bridgeOSOnly:
            if state.canDownloadMacOS273Installer {
                let osLabel = state.detectedOSDisplayLabel
                let canUseOverseasNow = state.snapshot.supportsAppleIntelligenceOS
                showNotice(
                    title: L("Siri 使用任何模型 · macOS 27.3 专有", ja: "Siri で任意モデル · macOS 27.3 専用", en: "Siri Any Model · macOS 27.3 Only"),
                    details: L(
                        "本机为 \(osLabel)。免 SIP 替换 GPT / Claude / Gemini / DeepSeek 仅限 macOS 27.3（26C62），直接点系统更新会跳到 27.3.1+（桥接已失效）。\n\n点下方可通过终端官方命令精准下载 27.3（约 18 GB，下完自动弹出安装器），升级后记得关闭自动安装系统更新。",
                        ja: "本機は \(osLabel) です。SIP 不要の任意モデル切替は macOS 27.3（26C62）限定で、通常更新は 27.3.1+ になります（ブリッジ不可）。\n\n下から端末の公式コマンドで 27.3 のみ取得できます（約 18 GB・自動起動）。更新後は自動インストールをオフにしてください。",
                        en: "This Mac runs \(osLabel). Zero-SIP Any AI works only on macOS 27.3 (26C62), while Software Update jumps to 27.3.1+ (blocking the bridge).\n\nClick below to fetch exact 27.3 in Terminal (~18 GB, auto-launches), and turn off automatic OS installs afterward."
                    ),
                    glyph: "arrow.down.circle.fill",
                    tint: .systemBlue,
                    primaryTitle: L("终端下载 27.3", ja: "27.3 を端末取得", en: "Download 27.3"),
                    primaryAction: { [weak self] in self?.launchMacOS273Downloader() },
                    secondaryTitle: canUseOverseasNow
                        ? L("改走海外解锁", ja: "海外解除へ", en: "Overseas Unlock")
                        : L("关闭", ja: "閉じる", en: "Close"),
                    secondaryAction: { [weak self] in
                        if canUseOverseasNow {
                            self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true)
                        } else {
                            self?.dismissOverlay()
                        }
                    }
                )
            } else {
                showNotice(
                    title: L("Siri 使用任何模型 · macOS 27.3 专有", ja: "Siri で任意モデル · macOS 27.3 専用", en: "Siri Any Model · macOS 27.3 Only"),
                    details: L(
                        "「Siri 使用任何模型」利用 macOS 27.3（26C62）国行千问入口实现免关 SIP 替换为 GPT / Claude / Gemini / DeepSeek 等大模型（27.3.1+ 已被系统拦截）；当前系统或 27.3.1+ 国行请改走海外版 + 原生 ChatGPT 扩展。",
                        ja: "「Siri で任意モデル」は macOS 27.3（26C62）の中国 Qwen 枠から SIP 不要で任意モデルへ接続する機能です（27.3.1+ は OS 制限）。現在の環境や 27.3.1+ では海外切替で純正 ChatGPT 拡張をご利用ください。",
                        en: "\"Siri Any Model\" bridges macOS 27.3 (26C62)'s China Qwen extension to GPT, Claude, Gemini, DeepSeek, or any model without disabling SIP (blocked on 27.3.1+). On this system or 27.3.1+, switch to the overseas track for native ChatGPT."
                    ),
                    glyph: "bolt.shield",
                    tint: .secondaryLabelColor
                )
            }
        case .bridgeOSBlocked(let installed):
            if installed {
                showNotice(
                    title: L("千问桥接在 macOS 27.3.1+ 已失效", ja: "macOS 27.3.1+ でブリッジ無効", en: "Bridge Blocked on macOS 27.3.1+"),
                    details: L(
                        "macOS 27.3.1 起系统（Anvil）拒绝非内置根证书，已安装的千问桥接会令登录与 Siri 问答均报错（单纯关闭 SIP 也无法恢复）。\n\n请先点下方「停用并彻底清理」恢复原生千问；27.3.1+ 国行改用海外 AI 请走半关 SIP（--without kext）区码解锁。",
                        ja: "macOS 27.3.1 以降はシステム（Anvil）が独自 CA を拒否するため、導入済みブリッジはログイン・Siri 応答とも失敗します（SIP 無効化のみでも復旧不可）。\n\n管理画面で「停止・完全削除」して公式 Qwen へ戻し、海外 AI は半 SIP（--without kext）解除をご利用ください。",
                        en: "macOS 27.3.1+ (Anvil) rejects local CAs, causing both sign-in and Siri queries to fail (disabling SIP alone won't fix it).\n\nOpen Bridge Settings to click \"Stop & Remove\" and restore native Qwen, or use the half-SIP (--without kext) overseas unlock."
                    ),
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    primaryTitle: L("去停用并清理", ja: "停止・削除へ", en: "Manage & Remove"),
                    primaryAction: { [weak self] in self?.showQwenBridgeModal() },
                    secondaryTitle: L("安全回退", ja: "安全な復元", en: "Restore"),
                    secondaryAction: { [weak self] in self?.openRecoveryCard() }
                )
            } else {
                showNotice(
                    title: L("Siri 使用任何模型 · macOS 27.3.1+ 受限", ja: "Siri で任意モデル · 27.3.1+ 制限", en: "Any AI for Siri · Blocked on 27.3.1+"),
                    details: L(
                        "macOS 27.3.1 起系统（Anvil）强制校验系统内置根证书，免关 SIP 本地 CA 桥接在登录与问答阶段均已失效（仅限 27.3，单纯关闭 SIP 也无法恢复）。\n\n27.3.1+ 国行解决方案：点下方改走内置「半关 SIP（--without kext）」区码解锁，照常启用海外版 Apple 智能 + 原生 ChatGPT。",
                        ja: "macOS 27.3.1 以降はシステム（Anvil）が内蔵ルート証明書を強制するため、SIP 不要ローカル CA ブリッジは無効です（27.3 限定・SIP 無効化のみでも復旧不可）。\n\n27.3.1+ 中国本土版の代替案：下の「半 SIP（--without kext）」地域コード解除で海外版 Apple Intelligence＋純正 ChatGPT を利用できます。",
                        en: "Starting in macOS 27.3.1, Apple's Anvil enforces System Root TLS, blocking local-CA Qwen Bridge for sign-in and Siri (27.3 only; disabling SIP alone won't fix it).\n\n27.3.1+ CH/A solution: click below for the built-in half-SIP (--without kext) RegionSpoof route to enable Global Apple Intelligence & native ChatGPT."
                    ),
                    glyph: "exclamationmark.shield",
                    tint: .secondaryLabelColor,
                    primaryTitle: L("改走海外解锁", ja: "海外解除へ", en: "Overseas Unlock"),
                    primaryAction: { [weak self] in self?.openTile(.appleIntelligence, bypassVersionGuide: true, bypassRouteGuide: true) },
                    secondaryTitle: L("关闭", ja: "閉じる", en: "Close"),
                    secondaryAction: { [weak self] in self?.dismissOverlay() }
                )
            }
        case .bridgeNotNeeded:
            showNotice(
                title: L("Siri 使用任何模型 · 外区无需启用", ja: "Siri で任意モデル · 海外枠のため不要", en: "Siri Any Model · Not Needed"),
                details: L(
                    "当前 Mac 已处于海外轨道，可直接使用原生 ChatGPT 扩展，无需通过千问入口桥接。",
                    ja: "この Mac はすでに海外枠（RoW）のため、純正 ChatGPT 拡張をそのまま利用できます。ブリッジは不要です。",
                    en: "This Mac is already on the overseas track and can use the native ChatGPT extension directly — no Qwen Bridge needed."
                ),
                glyph: "checkmark.shield",
                tint: .systemGreen,
                secondaryTitle: L("仍要查看设置", ja: "設定画面を開く", en: "View Settings Anyway"),
                secondaryAction: { [weak self] in self?.showQwenBridgeModal() }
            )
        default:
            showQwenBridgeModal()
        }
    }

    private func openTile(_ scenario: ScenarioID, bypassVersionGuide: Bool = false, bypassRouteGuide: Bool = false, bypassBridgeCovered: Bool = false) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let tileStatus = state.status(for: scenario)
        if scenario == .appleIntelligence && !bypassVersionGuide {
            switch tileStatus {
            case .remaining, .overseasRemaining, .confirm:
                showAppleIntelligenceVersionModal()
                return
            default:
                break
            }
        }
        if !bypassRouteGuide
            && (scenario == .appleIntelligence || scenario == .chatgptExtension)
            && state.shouldOfferAIRouteGuide
            && !defaults.bool(forKey: seenAIRouteGuideKey) {
            showAIRouteGuideModal(originScenario: scenario)
            return
        }
        if tileStatus == .bridgeCovered && !bypassBridgeCovered {
            let siriTarget = state.availableLaunchTarget(for: .appleIntelligence)
            showNotice(
                title: L("Apple 智能 · 桥接无需解锁", ja: "Apple Intelligence · 解除不要", en: "Apple Intelligence · Not Needed"),
                details: L(
                    "当前正在使用免关 SIP 千问桥接（国行 27.3+ 原生自带 Apple 智能），无需改区码或进恢复模式。\n\n仅当你想改走全套海外解锁时，再点下方切换（建议先在「安全回退」停用桥接）。",
                    ja: "現在 SIP 不要の Qwen ブリッジで任意モデルを利用中のため、地域コード解除やリカバリ設定は不要です（中国版 27.3+ は標準で Apple Intelligence 対応）。\n\n海外フル解除へ切替えたい場合のみ下から続行してください。",
                    en: "You're already on Zero-SIP Qwen Bridge (macOS 27.3+ China includes native Apple Intelligence), so no region unlock or Recovery Mode is needed.\n\nOnly continue below if you want to switch to the full overseas unlock."
                ),
                glyph: "checkmark.shield.fill",
                tint: .systemGreen,
                primaryTitle: siriTarget?.buttonTitle,
                primaryAction: siriTarget.map { target in { [weak self] in self?.launchAvailableTarget(target) } },
                secondaryTitle: L("仍要切海外版", ja: "海外版へ切替", en: "Switch to Overseas"),
                secondaryAction: { [weak self] in self?.openTile(scenario, bypassVersionGuide: true, bypassRouteGuide: true, bypassBridgeCovered: true) }
            )
            return
        }
        switch tileStatus {
        case .checking:
            return
        case .bridgeRunning, .bridgeNeedsUpgrade, .bridgeNeedsQwen, .bridgeStopped, .bridgeReady, .bridgeOSOnly, .bridgeOSBlocked, .bridgeNotNeeded:
            openQwenBridgeTile()
            return
        case .available:
            let launchTarget = state.availableLaunchTarget(for: scenario)
            let launchAction: (() -> Void)? = launchTarget.map { target in
                { [weak self] in self?.launchAvailableTarget(target) }
            }
            if scenario == .appleIntelligence && state.shouldShowAppleCDNNotice {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let extraNote: String
                let secondaryLabel: String
                if cdn.status.isSlowProxied {
                    extraNote = L(
                        "\n\n注意：检测到 Apple 模型 CDN 疑似误走慢速代理（\(cdn.status.shortText)），下载大模型易卡 13%（普通 Siri 仍可用）。",
                        ja: "\n\n注意：Apple モデル CDN が低速プロキシ経由（\(cdn.status.shortText)）になっているため、モデル取得が 13% で止まりやすくなっています。",
                        en: "\n\nNote: Apple Model CDN appears routed through a slow proxy (\(cdn.status.shortText)), which often stalls model downloads at 13% (basic Siri still works)."
                    )
                    secondaryLabel = L("模型卡 13%？去提速", ja: "13%停止対策を見る", en: "Stuck at 13%? Fix")
                } else if spd.hostsSpeedupActive {
                    extraNote = L(
                        "\n\n提示：本机 Apple CDN 临时加速生效中（\(cdn.status.shortText)）；下载完或带出门前记得一键还原。",
                        ja: "\n\nヒント：一時 Apple CDN 高速化が有効です（\(cdn.status.shortText)）。完了後や外出前に復元してください。",
                        en: "\n\nNote: Temporary Apple CDN speedup is active (\(cdn.status.shortText)). Restore it once downloads finish or before switching networks."
                    )
                    secondaryLabel = L("管理临时 CDN 加速", ja: "一時高速化を管理", en: "Manage CDN Speedup")
                } else {
                    extraNote = L(
                        "\n\n检测到系统正在后台下载 \(spd.activeUAFDownloadCount) 项 Apple 智能模型（CDN：\(cdn.status.shortText)）。",
                        ja: "\n\nバックグラウンドで \(spd.activeUAFDownloadCount) 件の Apple Intelligence モデルを取得中です（CDN：\(cdn.status.shortText)）。",
                        en: "\n\nmacOS is downloading \(spd.activeUAFDownloadCount) Apple Intelligence model(s) in the background (CDN: \(cdn.status.shortText))."
                    )
                    secondaryLabel = L("查看模型下载加速", ja: "CDN 高速化を見る", en: "View CDN Speedup")
                }
                showNotice(
                    title: L("\(scenario.tileCaption) · 已可用", ja: "\(scenario.tileCaption) · 利用可能", en: "\(scenario.tileCaption) · Ready"),
                    details: state.availableNote(for: scenario) + extraNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: launchTarget?.buttonTitle,
                    primaryAction: launchAction,
                    secondaryTitle: secondaryLabel,
                    secondaryAction: { [weak self] in self?.showAppleCDNSpeedupModal() }
                )
                return
            }
            if (scenario == .appleIntelligence || scenario == .chatgptExtension) && state.snapshot.qwenBridge.installed {
                let qb = state.snapshot.qwenBridge
                let qbNote: String
                if state.snapshot.isQwenBridgeBlockedByOS {
                    qbNote = L("\n\n检测到残留的千问桥接（macOS 27.3.1+ 系统已拦截本地 CA），建议点击下方彻底清理。", ja: "\n\n残留 Qwen ブリッジを検出しました（macOS 27.3.1+ では独自 CA 拒否）。下から完全削除をおすすめします。", en: "\n\nLegacy Qwen Bridge detected (blocked on macOS 27.3.1+ by System Root TLS). Click below to remove it cleanly.")
                } else {
                    qbNote = qb.running
                        ? L("\n\n免关 SIP 千问桥接运行中（\(qb.provider.uppercased()) · \(qb.model)），已覆盖 Siri 对话、写作工具、视觉智能与画图。", ja: "\n\nSIP 不要 Qwen ブリッジが稼働中（\(qb.provider.uppercased()) · \(qb.model)）。Siri・作文・視覚・画像生成に対応しています。", en: "\n\nNo-SIP Qwen Bridge is active (\(qb.provider.uppercased()) · \(qb.model)), powering Siri chat, Writing Tools, Visual Intelligence, and image generation.")
                        : L("\n\n检测到已安装免关 SIP 千问桥接（当前未运行），可点击下方管理或彻底清理。", ja: "\n\nSIP 不要 Qwen ブリッジが導入済み（停止中）です。下から管理または削除できます。", en: "\n\nNo-SIP Qwen Bridge is installed (currently stopped). Click below to manage or completely remove it.")
                }
                showNotice(
                    title: L("\(scenario.tileCaption) · 已可用", ja: "\(scenario.tileCaption) · 利用可能", en: "\(scenario.tileCaption) · Ready"),
                    details: state.availableNote(for: scenario) + qbNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: launchTarget?.buttonTitle,
                    primaryAction: launchAction,
                    secondaryTitle: L("管理千问桥接", ja: "Qwen 橋を管理", en: "Manage Bridge"),
                    secondaryAction: { [weak self] in self?.showQwenBridgeModal() }
                )
                return
            }
            showNotice(
                title: L("\(scenario.tileCaption) · 已可用", ja: "\(scenario.tileCaption) · 利用可能", en: "\(scenario.tileCaption) · Ready"),
                details: state.availableNote(for: scenario),
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: launchTarget?.buttonTitle,
                primaryAction: launchAction,
                secondaryTitle: L("遇到异常？交给 AI", ja: "不具合？AI で調査", en: "Issue? Ask AI"),
                secondaryAction: { [weak self] in self?.copyTroubleshootingFallback(for: scenario) }
            )
        case .unsupported:
            showNotice(
                title: L("\(scenario.tileCaption) · 暂不支持", ja: "\(scenario.tileCaption) · 非対応", en: "\(scenario.tileCaption) · Unsupported"),
                details: state.unsupportedReason(for: scenario),
                glyph: "desktopcomputer",
                tint: .secondaryLabelColor
            )
        case .recovery:
            showRecoveryCard(state.snapshot)
        case .remaining, .overseasRemaining, .confirm, .bridgeCovered:
            let todo = state.remainingSteps(for: scenario)
            guard let first = todo.first else { return }
            if scenario == .chatgptExtension
                && todo.count == 1
                && first.id == "gpt.step2"
                && state.snapshot.isQwenBridgeEffective
                && state.snapshot.systemQwenExtension == .disabled {
                openManualStep(scenario)
                return
            }
            let action = state.nextAction(for: first)
            let done = state.completedCount(for: scenario)
            let total = state.totalSteps(for: scenario)
            let progressText = done > 0
                ? L("（已完成 \(done)/\(total) 步）", ja: "（\(done)/\(total) 完了）", en: "(\(done)/\(total) done)")
                : L("（共 \(total) 步）", ja: "（全 \(total) ステップ）", en: "(\(total) steps)")

            let showCDNFooter = (scenario == .appleIntelligence && state.shouldShowAppleCDNNotice)
            let showQwenBridgeChoice = (scenario == .appleIntelligence || scenario == .chatgptExtension)
                && state.snapshot.isEligibleForQwenBridgeUI
                && !state.snapshot.isQwenBridgeBlockedByOS
            if showQwenBridgeChoice {
                let qb = state.snapshot.qwenBridge
                let qbTitle: String
                let qbSymbol: String
                if qb.running {
                    qbTitle = L("管理千问桥接", ja: "Qwen 橋を管理", en: "Manage Bridge")
                    qbSymbol = "checkmark.shield.fill"
                } else if qb.installed {
                    qbTitle = L("重新启用千问桥接", ja: "Qwen 橋を再起動", en: "Save & Enable")
                    qbSymbol = "exclamationmark.shield.fill"
                } else {
                    qbTitle = L("免 SIP 换大模型", ja: "SIP 不要モデル切替", en: "Any AI (No SIP)")
                    qbSymbol = "bolt.shield.fill"
                }
                let needsRecoveryBrake = (action.destination == .builtInRecoveryGuide && !qb.installed)
                let summaryText = needsRecoveryBrake
                    ? L(
                        "仅用免 SIP 桥接换 Siri 模型无需点此项，选左侧即可；仅解锁海外版需进恢复模式。",
                        ja: "Siri モデル切替（ブリッジ）だけなら左を選択（本項目不要）。海外版フル解除のみリカバリ必要。",
                        en: "Skip this for Zero-SIP Siri Bridge—pick left instead. Recovery Mode is only for full overseas unlock."
                    )
                    : action.summary

                let body = presentPopover(width: 520, height: showCDNFooter ? 270 : 236)
                body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
                body.addText(L("\(scenario.tileCaption) · 差 \(todo.count) 步", ja: "\(scenario.tileCaption) · 残り \(todo.count) 件", en: "\(scenario.tileCaption) · \(todo.count) Left"), 82, 16, 388, 24, size: 17, weight: .semibold, alignment: .left)
                body.addText(summaryText + " " + progressText, 82, 42, 416, 48, size: 12.5, secondary: true, alignment: .left)

                let qbTile = makeChoiceTile(qbTitle, symbol: qbSymbol, primary: true, symbolTint: nil) { [weak self] _ in
                    self?.showQwenBridgeModal()
                }
                qbTile.toolTip = L(
                    "macOS 27.3+ 专有：免关 SIP、免 Surge，将国行千问无感桥接为 GPT / Claude / Gemini 等任意大模型",
                    ja: "macOS 27.3+ 専用：SIP・Surge 不要で Qwen 枠を GPT / Claude / Gemini へ切替",
                    en: "macOS 27.3+ only: Bridge China Qwen to GPT, Claude, Gemini, or any model without disabling SIP or using Surge"
                )
                let aiTile = makeChoiceTile(L("一键交给 AI 全搞定", ja: "AI におまかせ", en: "Fix with AI"), symbol: "sparkles", primary: false) { [weak self] _ in
                    self?.handoffToAI(scenario)
                }
                let ownLabel: String
                if first.isManualCheckable && todo.count == 1 {
                    ownLabel = L("我花 30 秒自己点", ja: "30秒で自分で確認", en: "Confirm (30s)")
                } else if needsRecoveryBrake {
                    ownLabel = L("进恢复模式解锁", ja: "リカバリで解除", en: "Recovery Unlock")
                } else {
                    ownLabel = L("软件内直接搞定", ja: "アプリ内で直接設定", en: "Set Up In-App")
                }
                let ownTile = makeChoiceTile(ownLabel, symbol: needsRecoveryBrake ? "exclamationmark.shield" : "wand.and.stars", primary: false) { [weak self] _ in
                    self?.openManualStep(scenario)
                }

                let group = FlippedView(frame: NSRect(x: 0, y: 0, width: 484, height: 116))
                group.place(qbTile, 0, 0, 154, 116)
                group.place(aiTile, 165, 0, 154, 116)
                group.place(ownTile, 330, 0, 154, 116)
                if #available(macOS 26.0, *) {
                    let glass = NSGlassEffectContainerView()
                    glass.spacing = 6
                    glass.contentView = group
                    body.place(glass, 18, 102, 484, 116)
                } else {
                    body.place(group, 18, 102, 484, 116)
                }
                if showCDNFooter {
                    let cdnTitle = state.snapshot.appleCDNSpeedup.hostsSpeedupActive
                        ? L("Apple 模型 CDN 临时加速生效中 · 点击管理或还原", ja: "Apple モデル CDN 一時高速化が有効 · 管理・復元", en: "Apple CDN Speedup Active · Click to Manage or Restore")
                        : L("模型下载卡 13%？查看 CDN 直连国内满速方案", ja: "モデル取得が 13% で停止？CDN 直結高速化を見る", en: "Download Stuck at 13%? View Direct CDN Speedup")
                    let cdnBtn = LaunchActionButton(cdnTitle, symbol: "bolt.horizontal.circle", symbolTint: .systemOrange) { [weak self] _ in
                        self?.showAppleCDNSpeedupModal()
                    }
                    cdnBtn.font = .systemFont(ofSize: 12, weight: .medium)
                    body.place(cdnBtn, 18, 226, 484, 30)
                }
                window.makeFirstResponder(qbTile)
                return
            }

            let body = presentPopover(width: 468, height: showCDNFooter ? 264 : 228)
            body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
            body.addText(L("\(scenario.tileCaption) · 差 \(todo.count) 步", ja: "\(scenario.tileCaption) · 残り \(todo.count) 件", en: "\(scenario.tileCaption) · \(todo.count) Left"), 82, 16, 336, 24, size: 17, weight: .semibold, alignment: .left)
            body.addText(action.summary + " " + progressText, 82, 42, 364, 48, size: 12.5, secondary: true, alignment: .left)

            let aiTile = makeChoiceTile(L("一键交给 AI 全搞定", ja: "AI にまとめておまかせ", en: "Fix with AI"), symbol: "sparkles", primary: true) { [weak self] _ in
                self?.handoffToAI(scenario)
            }
            let ownLabel = (first.isManualCheckable && todo.count == 1)
                ? L("我花 30 秒自己点", ja: "30秒で自分で確認", en: "Confirm Myself (30s)")
                : L("软件内直接搞定", ja: "アプリ内で直接設定", en: "Set Up In-App")
            let ownTile = makeChoiceTile(ownLabel, symbol: "wand.and.stars", primary: false) { [weak self] _ in
                self?.openManualStep(scenario)
            }

            let group = FlippedView(frame: NSRect(x: 0, y: 0, width: 432, height: 112))
            group.place(aiTile, 0, 0, 211, 112)
            group.place(ownTile, 221, 0, 211, 112)
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectContainerView()
                glass.spacing = 6
                glass.contentView = group
                body.place(glass, 18, 98, 432, 112)
            } else {
                body.place(group, 18, 98, 432, 112)
            }
            if showCDNFooter {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let footerLabel: String
                let footerTint: NSColor
                if cdn.status.isSlowProxied {
                    footerLabel = L("模型 CDN 误走慢速代理（易卡 13%）· 点此提速", ja: "モデル CDN が低速プロキシ経由（13%停止注意）· 高速化を見る", en: "Model CDN on Slow Proxy (13% Risk) · Speed Up")
                    footerTint = .systemOrange
                } else if spd.hostsSpeedupActive {
                    footerLabel = L("Apple CDN 临时加速生效中 · 点此查看或还原", ja: "Apple CDN 一時高速化が有効 · 管理・復元を開く", en: "Apple CDN Speedup Active · Manage or Restore")
                    footerTint = .systemBlue
                } else {
                    footerLabel = L("检测到正在下载 \(spd.activeUAFDownloadCount) 项模型 · 查看 CDN 加速", ja: "\(spd.activeUAFDownloadCount) 件のモデルを取得中 · CDN 高速化を見る", en: "Downloading \(spd.activeUAFDownloadCount) Model(s) · View CDN Speedup")
                    footerTint = .controlAccentColor
                }
                let cdnBtn = LaunchActionButton(footerLabel, symbol: "bolt.horizontal.circle.fill", symbolTint: footerTint) { [weak self] _ in
                    self?.showAppleCDNSpeedupModal()
                }
                cdnBtn.font = .systemFont(ofSize: 12, weight: .medium)
                body.place(cdnBtn, 18, 220, 432, 30)
            }
            window.makeFirstResponder(aiTile)
        }
    }

    private func openManualStep(_ scenario: ScenarioID) {
        guard let state else { return }
        guard scenario != .devAndSafety, let step = state.remainingSteps(for: scenario).first else {
            openTile(scenario)
            return
        }
        let action = state.nextAction(for: step)
        let done = state.completedCount(for: scenario)
        let total = state.totalSteps(for: scenario)
        let hasExtra = action.canCopyProxyAI || action.canRefreshPCC
        let height: CGFloat = hasExtra ? 268 : 228

        let body = presentPopover(width: 434, height: height)
        body.addText(L("\(scenario.tileCaption) · 第 \(step.number)/\(total) 步", ja: "\(scenario.tileCaption) · ステップ \(step.number)/\(total)", en: "\(scenario.tileCaption) · Step \(step.number)/\(total)"), 38, 18, 358, 26, size: 17, weight: .semibold)
        let subHint = done > 0
            ? L("已完成 \(done) 步已自动跳过", ja: "完了済み \(done) ステップは自動スキップ", en: "\(done) completed step(s) skipped automatically")
            : L("全程无需跳转外部项目", ja: "外部ツール不要でアプリ内完結", en: "All handled in-app — no external tools needed")
        body.addText(subHint, 24, 44, 386, 18, size: 11.5, secondary: true)
        body.addText(action.summary, 22, 66, 390, 50, size: 12.5)

        let btnSymbol: String
        switch action.destination {
        case .builtInLocation: btnSymbol = "location.fill"
        case .builtInSwitchRegionToUS: btnSymbol = "globe"
        case .builtInResetMapsCache: btnSymbol = "trash.circle"
        case .builtInRegionSpoofInstall, .builtInRegionSpoofRefresh, .builtInRegionSpoofUnlockAndRefresh: btnSymbol = "bolt.shield.fill"
        case .builtInRecoveryGuide: btnSymbol = "list.number"
        case .copyBootArgsCleanup: btnSymbol = "terminal"
        case .settings: btnSymbol = "gearshape"
        case .networkApp: btnSymbol = "network"
        }

        body.place(
            LaunchActionButton(action.buttonLabel, symbol: btnSymbol, primary: true) { [weak self] _ in
                self?.performDestination(action.destination, for: scenario)
            },
            79, 122, 276, 36
        )

        body.place(
            LaunchActionButton(
                step.isManualCheckable ? L("我已确认完成", ja: "完了を確認しました", en: "I've Completed This") : L("我改好了，重新检测", ja: "設定完了・再診断", en: "Done, Recheck Now"),
                symbol: step.isManualCheckable ? "checkmark" : "arrow.clockwise"
            ) { [weak self] _ in
                guard let self else { return }
                if step.isManualCheckable {
                    var updated = state.manualConfirmed
                    updated.insert(step.id)
                    self.defaults.set(Array(updated), forKey: self.manualDoneKey)
                    let prev = self.state
                    self.apply(snapshot: state.snapshot, confirmed: updated)
                    if self.state?.remainingSteps(for: scenario).isEmpty == true,
                       let milestone = self.consumeUnlockMilestone(previous: prev) {
                        self.showStarSupportModal(context: milestone)
                    } else {
                        self.openManualStep(scenario)
                    }
                } else {
                    self.refreshAll(resume: scenario)
                }
            },
            79, 166, 276, 35
        )

        if hasExtra {
            if action.canCopyProxyAI && action.canRefreshPCC {
                body.place(
                    LaunchActionButton(L("不会配？让 AI 改代理", ja: "AI にプロキシを任せる", en: "Let AI Fix Proxy"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    26, 212, 188, 32
                )
                body.place(
                    LaunchActionButton(L("刷新 PCC 服务", ja: "PCC サービスを更新", en: "Refresh PCC"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    220, 212, 188, 32
                )
            } else if action.canCopyProxyAI {
                body.place(
                    LaunchActionButton(L("不会配代理？一键让 AI 帮我改好", ja: "AI にプロキシ設定を自動調整してもらう", en: "Let AI Configure Proxy"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    79, 212, 276, 32
                )
            } else if action.canRefreshPCC {
                body.place(
                    LaunchActionButton(L("刷新 Siri / PCC 服务", ja: "Siri / PCC サービスを更新", en: "Refresh Siri / PCC Services"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    79, 212, 276, 32
                )
            }
        }
    }

    // MARK: - Built-In CH/A Recovery Guide & One-Click RegionSpoof Flow

    private func showRecoveryModeGuideModal(for scenario: ScenarioID) {
        let offerBridgeEscape = (state?.snapshot.isEligibleForQwenBridgeUI == true && state?.snapshot.qwenBridge.installed != true)
        let body = presentPopover(width: 486, height: offerBridgeEscape ? 344 : 304)
        body.addText(L("国行半关 SIP · 恢复模式 3 步（仅需做 1 次）", ja: "中国本土版・半 SIP リカバリ 3 ステップ（初回のみ）", en: "CH/A Half-SIP · Recovery Mode (3 Steps)"), 34, 16, 418, 24, size: 15.5, weight: .semibold)
        let steps = L(
            """
            1. 关机后长按电源键进入「选项」→ 顶部菜单栏「实用工具 → 启动安全性实用工具」→ 选「降低安全性」，勾选「允许用户管理来自被认可开发者的内核扩展」。
            2. 在同一次恢复模式打开「终端」，执行下面这行命令（顺序不能反）：
               csrutil enable --without kext
            3. 输入 reboot 重启回到桌面，再次点这里就能直接「一键安装国行区码解锁」。
            """,
            ja: """
            1. システム終了後、電源ボタン長押しで「オプション」→ メニューバー「ユーティリティ → 起動セキュリティユーティリティ」→「低セキュリティ」を選び、「確認済みの開発元からのカーネル機能拡張のユーザ管理を許可」にチェック。
            2. 同じリカバリモードで「ターミナル」を開き、次を実行（順序厳守）：
               csrutil enable --without kext
            3. reboot で再起動し、デスクトップへ戻ったら本アプリでワンクリック導入できます。
            """,
            en: """
            1. Shut down, hold Power for Options → Utilities → Startup Security Utility → choose Reduced Security and check "Allow user management of kernel extensions from identified developers".
            2. In the same Recovery session, open Terminal and run (in this exact order):
               csrutil enable --without kext
            3. Run reboot to return to macOS, then click here to install RegionSpoof in one click.
            """
        )
        body.addText(steps, 22, 46, 442, 142, size: 12, alignment: .left)
        body.addText(
            L(
                "提示：仅放开第三方扩展（不关全套 SIP，支持 15.1–27.3.1+ 国行）；启用期间暂不可开 iOS App，随时可在「安全回退」卸载。",
                ja: "注意：サードパーティ拡張のみ許可（SIP 全無効化なし・27.3.1+ 対応）。有効中は iOS アプリ不可・いつでも復元可。",
                en: "Note: Narrow kext exception (not full SIP off; works on 27.3.1+). Pauses iOS apps on Mac; revert anytime via Restore."
            ),
            22, 190, 442, 32, size: 11.5, secondary: true, alignment: .left
        )

        var actionY: CGFloat = 232
        if offerBridgeEscape {
            let bridgeBtn = LaunchActionButton(
                L("只想给 Siri 换模型？无需关 SIP，点此改用免 SIP 桥接", ja: "Siri モデル切替だけ？リカバリ不要の SIP 不要ブリッジへ", en: "Just want Any AI for Siri? Skip Recovery → No-SIP Bridge"),
                symbol: "bolt.shield.fill",
                symbolTint: .systemGreen
            ) { [weak self] _ in
                self?.showQwenBridgeModal()
            }
            bridgeBtn.font = .systemFont(ofSize: 12, weight: .semibold)
            body.place(bridgeBtn, 24, 228, 438, 30)
            actionY = 266
        }

        body.place(
            LaunchActionButton(L("复制恢复模式命令", ja: "リカバリ用コマンドをコピー", en: "Copy Recovery Command"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard("csrutil enable --without kext") == true {
                    sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                }
            },
            24, actionY, 212, 34
        )
        body.place(
            LaunchActionButton(L("我已重启，重新检测", ja: "再起動済み・再診断", en: "Restarted, Recheck"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll(resume: scenario)
            },
            250, actionY, 212, 34
        )
        body.place(
            LaunchActionButton(L("已完成上述 2 步？直接一键安装", ja: "手順 1・2 完了済み？直接導入する", en: "Steps 1–2 Done? Install Now"), symbol: "bolt.shield") { [weak self] _ in
                self?.confirmAndRunRegionSpoof(.install, for: scenario)
            },
            108, actionY + 38, 270, 24
        )
    }

    static func copiedEligibilityUnlockDetails(for unlockCmd: String, lockedCount: Int) -> String {
        if unlockCmd.count <= 140 {
            return L(
                "已在剪贴板放入：\n\(unlockCmd)\n\n解除锁定后回到软件重新检测即可。",
                ja: "クリップボードにコピーしました：\n\(unlockCmd)\n\nロック解除後にアプリで再診断してください。",
                en: "Copied to clipboard:\n\(unlockCmd)\n\nRun it in Terminal to unlock, then return here and recheck."
            )
        }
        return L(
            "已复制涉及 \(max(1, lockedCount)) 处官方资格文件的 chflags 解锁命令。请粘贴到终端执行（需完全磁盘访问权限；若仍提示 Operation not permitted，需在恢复模式解除），完成后回到软件重新检测即可。",
            ja: "公式資格ファイル \(max(1, lockedCount)) 件分の chflags 解除コマンドをコピーしました。ターミナル（フルディスクアクセス許可済み）で実行し、Operation not permitted が出る場合はリカバリモードで解除してから再診断してください。",
            en: "Copied the chflags unlock command for \(max(1, lockedCount)) official eligibility files. Run it in Terminal with Full Disk Access (if Operation not permitted persists, unlock in Recovery Mode), then return and recheck."
        )
    }

    private func confirmAndRunRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let title: String
        let desc: String
        let btnTitle: String
        switch command {
        case .install:
            title = L("一键安装国行区码解锁", ja: "地域コード解除をワンクリック導入", en: "Install CH/A Region Unlock")
            desc = L(
                "将安装内置的 RegionSpoof.kext（开源项目 enableMacosAI，Apache-2.0），在系统层面把国行 CH/A 伪装为 LL/A。\n\n注意：启用第三方扩展后无法在本机打开 iOS App，随时可在「安全回退」一键卸载。",
                ja: "内蔵の RegionSpoof.kext（OSS プロジェクト enableMacosAI・Apache-2.0）を導入し、中国本土版 CH/A をシステムレベルで LL/A として認識させます。\n\n注意：有効中は Mac 上で iOS アプリを起動できません。「安全な復元」からいつでもアンインストール可能です。",
                en: "Installs built-in RegionSpoof.kext (open-source enableMacosAI, Apache-2.0) to report a CH/A Mac as LL/A at the system level.\n\nNote: iOS apps cannot run while third-party kexts are enabled. Uninstall anytime in Safe Restore."
            )
            btnTitle = L("确认并输入密码安装", ja: "管理者承認して導入", en: "Install with Password")
        case .refresh:
            title = L("一键刷新 Apple 智能资格", ja: "Apple Intelligence 資格を更新", en: "Refresh Apple Intelligence")
            desc = L(
                "将在不改动 SIP 的前提下，重新计算本机 Apple 智能资格缓存。",
                ja: "SIP を変更せず、この Mac の Apple Intelligence 資格キャッシュを再計算します。",
                en: "Recalculates Apple Intelligence eligibility cache on this Mac without modifying SIP."
            )
            btnTitle = L("确认刷新", ja: "更新を実行", en: "Refresh Now")
        case .unlockAndRefresh:
            title = L("一键解锁旧锁并刷新资格", ja: "ロック解除して資格を更新", en: "Unlock & Refresh Eligibility")
            let lockedItems = state?.snapshot.eligibilityLockedFiles ?? []
            let locked: String = {
                if lockedItems.isEmpty {
                    return "/private/var/db/eligibilityd/eligibility.plist (uchg)"
                }
                if lockedItems.count <= 2 {
                    return lockedItems.map(\.shortDisplay).joined(separator: "\n")
                }
                return lockedItems.prefix(2).map(\.shortDisplay).joined(separator: "\n")
                    + L(
                        "\n等共 \(lockedItems.count) 处官方资格文件",
                        ja: "\nほか計 \(lockedItems.count) 件の公式資格ファイル",
                        en: "\n(\(lockedItems.count) official eligibility files total)"
                    )
            }()
            desc = L(
                "将仅对下列旧方案遗留锁定的官方 eligibility 资格文件执行 chflags nouchg 解锁，然后重新刷新 Apple 智能资格缓存：\n\n\(locked)",
                ja: "旧方式でロックされた以下の公式 eligibility ファイルのみ chflags nouchg で解除し、Apple Intelligence 資格キャッシュを再計算します：\n\n\(locked)",
                en: "Removes chflags nouchg only from the legacy-locked official eligibility files below, then refreshes Apple Intelligence eligibility:\n\n\(locked)"
            )
            btnTitle = L("确认解锁并刷新", ja: "解除して更新", en: "Unlock & Refresh")
        case .uninstall:
            title = L("一键卸载国行区码解锁", ja: "地域コード解除をアンインストール", en: "Uninstall Region Unlock")
            desc = L(
                "将移除 RegionSpoof.kext 与开机自启守护进程；重启 Mac 后恢复原厂状态（如需重开完整 SIP 可在恢复模式执行 csrutil enable）。",
                ja: "RegionSpoof.kext と起動デーモンを削除します。Mac を再起動すると元の状態に戻ります（完全な SIP へ戻す場合はリカバリモードで csrutil enable）。",
                en: "Removes RegionSpoof.kext and its LaunchDaemon. Restart your Mac to restore factory state (run csrutil enable in Recovery to re-enable full SIP)."
            )
            btnTitle = L("确认卸载", ja: "アンインストール", en: "Uninstall")
        default:
            title = L("执行操作", ja: "操作を実行", en: "Run Action")
            desc = L("需要管理员授权执行。", ja: "管理者権限の承認が必要です。", en: "Administrator authorization is required.")
            btnTitle = L("继续", ja: "続ける", en: "Continue")
        }

        showNotice(
            title: title,
            details: desc,
            glyph: command == .uninstall ? "trash.circle.fill" : "bolt.shield.fill",
            tint: command == .uninstall ? .systemOrange : .controlAccentColor,
            primaryTitle: btnTitle,
            primaryAction: { [weak self] in
                self?.executeRegionSpoof(command, for: scenario)
            },
            secondaryTitle: L("取消", ja: "キャンセル", en: "Cancel"),
            secondaryAction: { [weak self] in
                self?.dismissOverlay()
            }
        )
    }

    private func executeRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let wasChinaTrack = state?.snapshot.isChinaAITrackBlockingChatGPT ?? false
        busyOperation = true
        showBusyModal(
            title: command == .uninstall ? L("正在卸载区码解锁…", ja: "地域コード解除を削除中…", en: "Uninstalling Region Unlock…") : L("正在运行内置解锁组件…", ja: "内蔵コンポーネントを実行中…", en: "Running Built-In Unlocker…"),
            detail: L("请在弹出的系统密码窗口完成授权，完成后自动显示结果。", ja: "システムのパスワードダイアログで承認してください。完了後に結果を表示します。", en: "Authorize in the system password prompt. Results will appear automatically.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInRegionSpoofRunner.run(command)
            if case .succeeded = outcome,
               command == .install || command == .refresh || command == .unlockAndRefresh {
                // Nudge user-session generativeexperiencesd (zero sudo) so macOS 27.3+ ExternalProviderService
                // re-evaluates Eligibility region and resets Qwen -> ChatGPT promptly.
                _ = Self.kickstartUserServices(["gui/\(getuid())/com.apple.generativeexperiencesd"])
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.presentRegionSpoofOutcome(outcome, command: command, for: scenario, wasChinaTrack: wasChinaTrack)
            }
        }
    }

    func presentRegionSpoofOutcome(
        _ outcome: RegionSpoofOutcome,
        command: RegionSpoofCommand,
        for scenario: ScenarioID?,
        wasChinaTrack: Bool
    ) {
        switch outcome {
        case .cancelled:
            dismissOverlay()
        case .succeeded(let summary, let log):
            let detailText = wasChinaTrack
                ? summary + L(" 如系统设置仍显示千问（27.3+），重启 1 次 Mac 后重进设置即可自动重置为 ChatGPT。", ja: " macOS 27.3 以降で設定に Qwen が残る場合は、Mac を 1 回再起動して設定を開き直すと ChatGPT へ切り替わります。", en: " If System Settings still shows Qwen (macOS 27.3+), restart your Mac once and reopen Settings to reset it to ChatGPT.")
                : summary
            showNotice(
                title: L("已完成！", ja: "完了しました！", en: "All Done!"),
                details: detailText,
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: L("刷新启动台", ja: "ホームを再診断", en: "Refresh Launchpad"),
                primaryAction: { [weak self] in self?.refreshAll() },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsPrivacyApproval(_, let log):
            showNotice(
                title: L("请去系统设置批准系统扩展", ja: "システム設定で拡張機能を許可", en: "Approve System Extension"),
                details: Self.privacyApprovalNoticeDetails(),
                glyph: "hand.raised.fill",
                tint: .systemOrange,
                primaryTitle: L("打开隐私与安全性", ja: "プライバシー設定を開く", en: "Open Privacy Settings"),
                primaryAction: { [weak self] in
                    self?.recheckOnReturn = scenario
                    self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?General")
                },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsRecoveryMode(let summary, let log):
            showNotice(
                title: L("恢复模式设置尚未就绪", ja: "リカバリ設定が未完了です", en: "Recovery Setup Incomplete"),
                details: summary,
                glyph: "exclamationmark.shield.fill",
                tint: .systemOrange,
                primaryTitle: L("查看恢复模式 3 步", ja: "リカバリ手順を見る", en: "View 3-Step Guide"),
                primaryAction: { [weak self] in
                    self?.showRecoveryModeGuideModal(for: scenario ?? .appleIntelligence)
                },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in
                    self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log)
                }
            )
        case .needsReboot(let summary, let log):
            showNotice(
                title: L("已就绪，请重启 Mac", ja: "準備完了・Mac を再起動", en: "Ready — Restart Your Mac"),
                details: summary,
                glyph: "restart.circle.fill",
                tint: .systemGreen,
                primaryTitle: L("知道了", ja: "了解", en: "Got It"),
                primaryAction: { [weak self] in self?.refreshAll() },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsEligibilityUnlock(let summary, let lockedFiles, let hasSystemImmutable, let log):
            let unlockCmd = EligibilityUnlockCommandBuilder.shellCommand(
                for: lockedFiles,
                includeSystemFlag: hasSystemImmutable
            )
            if !hasSystemImmutable && command != .unlockAndRefresh {
                showNotice(
                    title: L("检测到旧方案资格文件锁（uchg）", ja: "旧方式の資格ファイルロック（uchg）を検出", en: "Eligibility File Locked (uchg)"),
                    details: summary,
                    glyph: "lock.open.fill",
                    tint: .systemOrange,
                    primaryTitle: L("一键解锁并刷新资格", ja: "ロック解除して更新", en: "Unlock & Refresh"),
                    primaryAction: { [weak self] in
                        self?.executeRegionSpoof(.unlockAndRefresh, for: scenario)
                    },
                    secondaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー", en: "Copy Unlock Cmd"),
                    secondaryAction: { [weak self] in
                        _ = self?.copyToPasteboard(unlockCmd)
                        self?.showNotice(
                            title: L("已复制解锁命令", ja: "解除コマンドをコピーしました", en: "Unlock Command Copied"),
                            details: Self.copiedEligibilityUnlockDetails(for: unlockCmd, lockedCount: lockedFiles.count),
                            glyph: "terminal.fill",
                            tint: .controlAccentColor,
                            primaryTitle: L("知道了", ja: "了解", en: "Got It"),
                            secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                            secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) }
                        )
                    }
                )
            } else {
                showNotice(
                    title: hasSystemImmutable
                        ? L("资格文件带有系统锁（schg）", ja: "資格ファイルにシステムロック（schg）あり", en: "System Lock Detected (schg)")
                        : L("资格文件仍处于锁定状态", ja: "資格ファイルがロックされたままです", en: "Eligibility File Still Locked"),
                    details: summary,
                    glyph: "lock.shield.fill",
                    tint: .systemRed,
                    primaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー", en: "Copy Unlock Cmd"),
                    primaryAction: { [weak self] in
                        _ = self?.copyToPasteboard(unlockCmd)
                        self?.showNotice(
                            title: L("已复制解锁命令", ja: "解除コマンドをコピーしました", en: "Unlock Command Copied"),
                            details: Self.copiedEligibilityUnlockDetails(for: unlockCmd, lockedCount: lockedFiles.count),
                            glyph: "terminal.fill",
                            tint: .controlAccentColor,
                            primaryTitle: L("知道了", ja: "了解", en: "Got It")
                        )
                    },
                    secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                    secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) }
                )
            }
        case .failed(let message, let log):
            showNotice(
                title: L("未能完成", ja: "完了できませんでした", en: "Action Failed"),
                details: message,
                glyph: "exclamationmark.triangle.fill",
                tint: .systemRed,
                primaryTitle: L("查看完整日志", ja: "詳細ログを表示", en: "View Full Log"),
                primaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) },
                secondaryTitle: L("关闭", ja: "閉じる", en: "Close"),
                secondaryAction: { [weak self] in self?.dismissOverlay() }
            )
        }
    }

    // MARK: - Built-In One-Click Location & Recovery Flows

    static func privacyApprovalNoticeDetails() -> String {
        L(
            "驱动文件已安装！请到「系统设置 → 隐私与安全性」底部点「允许」或「详细信息…」批准，再重启 Mac（未显示请先 ⌘Q 重开系统设置）。",
            ja: "ドライバを配置しました！「システム設定 → プライバシーとセキュリティ」下部で「許可」または「詳細…」をクリックして再起動してください（未表示時は ⌘Q で再起動）。",
            en: "Driver installed! Go to System Settings → Privacy & Security, scroll down to click Allow or Details…, then restart your Mac (press ⌘Q to reopen Settings if missing)."
        )
    }

    private func confirmAndApplyBuiltInLocation(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        let extra = switchRegionToUS ? L("，并将系统地区切为 US（保留中文界面）", ja: "・システム地域を US へ切替（表示言語は維持）", en: ", switch system region to US (keeping display language)") : ""
        showNotice(
            title: L("软件内一键切海外定位", ja: "海外ロケーションをワンクリック適用", en: "One-Click Overseas Location"),
            details: L(
                "将直接应用「\(preset.displayName)」定位、锁定国家码 \(preset.countryCode)\(extra) 并清理地图缓存（自动备份原配置，与 MacGPS 备份互通，随时可一键还原）。",
                ja: "「\(preset.displayName)」を適用して国コード \(preset.countryCode) をロックし\(extra)、マップキャッシュを削除します（元の設定は自動バックアップされ、MacGPS と共通でいつでも復元可能です）。",
                en: "Applies \"\(preset.displayName)\" location, locks country code \(preset.countryCode)\(extra), and clears Maps cache (original config backed up automatically, shared with MacGPS, restorable anytime)."
            ),
            glyph: "location.fill",
            tint: .controlAccentColor,
            primaryTitle: L("确认并输入密码", ja: "管理者承認して適用", en: "Apply with Password"),
            primaryAction: { [weak self] in
                self?.executeBuiltInLocationApply(preset: preset, switchRegionToUS: switchRegionToUS)
            },
            secondaryTitle: L("取消", ja: "キャンセル", en: "Cancel"),
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func executeBuiltInLocationApply(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        busyOperation = true
        showBusyModal(
            title: L("正在应用海外定位…", ja: "海外位置情報を適用中…", en: "Applying Overseas Location…"),
            detail: L("请在系统密码窗口授权，完成后会自动清理地图缓存。", ja: "システムパスワードで承認してください。完了後にマップキャッシュを自動削除します。", en: "Authorize in the password prompt. Maps cache will be cleared automatically.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.apply(preset: preset, switchRegionToUS: switchRegionToUS)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .applied(let detail):
                    self.showNotice(
                        title: L("定位已应用 · 请重启 Mac", ja: "適用完了・Mac を再起動", en: "Location Applied · Restart Mac"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .restored(let detail):
                    self.showNotice(title: L("已恢复", ja: "復元完了", en: "Restored"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("定位操作失败", ja: "位置設定に失敗しました", en: "Location Update Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func executeBuiltInLocationRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在恢复原始定位与国家码…", ja: "元の位置情報と国コードを復元中…", en: "Restoring Original Location…"),
            detail: L("请在系统密码窗口授权，将自动还原原始备份。", ja: "システムパスワードで承認してください。オリジナルバックアップから復元します。", en: "Authorize in the password prompt to restore from your original backup.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail), .applied(let detail):
                    self.showNotice(
                        title: L("已一键恢复 · 建议重启 Mac", ja: "復元完了・再起動を推奨", en: "Restored · Restart Recommended"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("恢复失败", ja: "復元に失敗しました", en: "Restore Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func showRecoveryCard(_ snap: SystemEnvironmentSnapshot) {
        let hasKext = snap.hasRegionSpoofKext
        let hasCDNSpeedup = snap.appleCDNSpeedup.hostsSpeedupActive
        let hasQwenBridge = snap.qwenBridge.installed
        let hasLocaleBackup = BuiltInLocaleHelper.hasBackedUpLocale(defaults: defaults)
        let extraCount = (hasKext ? 1 : 0) + (hasCDNSpeedup ? 1 : 0) + (hasQwenBridge ? 1 : 0) + (hasLocaleBackup ? 1 : 0)
        var notes: [String] = []
        if snap.countrydLocked {
            notes.append(L("国家码已锁定（升级 macOS 前建议先一键恢复）", ja: "国コードがロック中です（macOS 更新前に復元をおすすめします）", en: "Country code is locked (restore before updating macOS)"))
        }
        if hasLocaleBackup, let origLocale = BuiltInLocaleHelper.backedUpLocaleDisplay(defaults: defaults) {
            notes.append(L("系统地区（AppleLocale）已修改并备份原值（\(origLocale)），可免密码随时还原", ja: "システム地域（AppleLocale）を変更済み（バックアップ：\(origLocale)）。パスワード不要でいつでも復元できます", en: "System region (AppleLocale) changed (backup: \(origLocale)); restorable without password"))
        }
        if hasQwenBridge {
            notes.append(L("已安装免关 SIP 千问桥接（含 3 域名限定 CA 与 hosts，可随时一键彻底清理）", ja: "SIP 不要 Qwen ブリッジ導入済み（3 ドメイン限定 CA＋hosts、ワンクリックで完全削除可能）", en: "No-SIP Qwen Bridge installed (3-domain CA + hosts; one-click removable)"))
        }
        if hasKext {
            if snap.regionSpoofAuxKCResidual {
                notes.append(L("区码扩展文件已删但仍残留在系统内核缓存（AuxKC），请重建缓存或在恢复模式切回完整安全性", ja: "RegionSpoof 本体は削除済みですが AuxKC に残留しています。再構築するかリカバリで完全セキュリティへ戻してください", en: "RegionSpoof files were removed, but it remains cached in AuxKC — rebuild AuxKC or restore Full Security in Recovery"))
            } else {
                notes.append(L("已安装国行区码扩展（每次系统大版本/Beta 升级后可能需重刷资格；完全还原请先卸载并在恢复模式切回完整安全性）", ja: "地域コード拡張が導入済みです（大型 OS／Beta 更新後に資格再更新が必要な場合があります。完全復元はアンインストール後にリカバリで完全セキュリティへ戻してください）", en: "RegionSpoof kext installed (major/beta macOS updates may need re-refresh; uninstall and restore Full Security in Recovery to fully revert)"))
            }
        }
        if hasCDNSpeedup {
            notes.append(L("检测到 /etc/hosts 存在旧版 Apple CDN 临时加速（升级系统或带出门前务必先一键还原）", ja: "/etc/hosts に旧 Apple CDN 一時高速化が残っています（OS 更新や外出前に復元してください）", en: "Legacy Apple CDN hosts speedup detected (restore before macOS updates or switching networks)"))
        }
        if snap.isBetaOS {
            notes.append(L("当前为测试版系统（Beta 更新频繁，升级前建议先一键恢复定位）", ja: "Beta 版 macOS です（更新前に位置を復元することをおすすめします）", en: "Running macOS Beta (restore location before installing updates)"))
        }
        if notes.isEmpty {
            notes.append(L("当前未检测到国家码锁定、区码扩展或 hosts 临时加速，可安心升级 macOS", ja: "国コードロック・地域コード拡張・hosts 一時設定は検出されませんでした。安心して macOS を更新できます", en: "No country code lock, region kext, or hosts speedup detected — safe to update macOS"))
        }
        let noteText = notes.joined(separator: L("；", ja: "。", en: "; ")) + L("。", ja: "。", en: ".")
        let noteH: CGFloat = noteText.count > 68 ? 64 : 46
        let modalH: CGFloat = min(384, 182 + noteH + CGFloat(extraCount) * 42)
        let body = presentPopover(width: 432, height: modalH)
        body.addText(L("安全回退与系统升级准备", ja: "安全な復元・macOS 更新準備", en: "Safe Restore & macOS Update Prep"), 34, 18, 364, 26, size: 17, weight: .semibold)
        body.addText(noteText, 22, 50, 388, noteH, size: 12, secondary: true)

        var y: CGFloat = 58 + noteH
        body.place(
            LaunchActionButton(L("一键恢复定位与国家码", ja: "位置・国コードをワンクリック復元", en: "Restore Location & Country Code"), symbol: "arrow.counterclockwise", primary: true) { [weak self] _ in
                self?.executeBuiltInLocationRestore()
            },
            81, y, 270, 36
        )
        if hasLocaleBackup {
            y += 42
            body.place(
                LaunchActionButton(L("仅还原系统地区（免密码）", ja: "システム地域のみ復元（パスワード不要）", en: "Restore System Region (No Password)"), symbol: "globe") { [weak self] _ in
                    guard let self else { return }
                    let restored = BuiltInLocaleHelper.restoreIfBackedUp(defaults: self.defaults)
                    self.showNotice(
                        title: L("系统地区已还原", ja: "システム地域を復元しました", en: "System Region Restored"),
                        details: restored.map {
                            L("已免密码将 AppleLocale 还原为 \($0)。", ja: "パスワード不要で AppleLocale を \($0) へ復元しました。", en: "Restored AppleLocale to \($0) without needing a password.")
                        } ?? L("未检测到地区修改备份。", ja: "システム地域の変更バックアップは見つかりませんでした。", en: "No system region backup was found."),
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                },
                81, y, 270, 34
            )
        }
        y += 42
        body.place(
            LaunchActionButton(L("仅重置地图缓存（会重启地图）", ja: "マップキャッシュのみリセット", en: "Reset Maps Cache (Restarts Maps)"), symbol: "trash") { [weak self] _ in
                self?.runMapsCacheResetAsync()
            },
            81, y, 270, 34
        )
        if hasCDNSpeedup {
            y += 42
            body.place(
                LaunchActionButton(L("一键还原 Apple CDN 临时加速", ja: "Apple CDN 一時高速化を復元", en: "Restore Apple CDN Speedup"), symbol: "bolt.horizontal.circle") { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                81, y, 270, 34
            )
        }
        if hasQwenBridge {
            y += 42
            body.place(
                LaunchActionButton(L("一键停用并清理千问桥接", ja: "Qwen ブリッジを停止・削除", en: "Stop & Remove Qwen Bridge"), symbol: "lock.slash") { [weak self] _ in
                    self?.executeQwenBridgeUninstall()
                },
                81, y, 270, 34
            )
        }
        if hasKext {
            y += 42
            if snap.regionSpoofAuxKCResidual {
                body.place(
                    LaunchActionButton(L("清理区码缓存残留（AuxKC）", ja: "AuxKC 残留をクリーンアップ", en: "Clean Up RegionSpoof AuxKC"), symbol: "wrench.and.screwdriver") { [weak self] _ in
                        self?.showAuxKCCleanupModal(snap)
                    },
                    81, y, 270, 34
                )
            } else {
                body.place(
                    LaunchActionButton(L("一键卸载国行区码解锁（RegionSpoof）", ja: "RegionSpoof をアンインストール", en: "Uninstall RegionSpoof"), symbol: "bolt.slash") { [weak self] _ in
                        self?.confirmAndRunRegionSpoof(.uninstall, for: nil)
                    },
                    81, y, 270, 34
                )
            }
        }
    }

    private func showAuxKCCleanupModal(_ snap: SystemEnvironmentSnapshot) {
        let cmd = RegionSpoofParser.auxKCRebuildShellCommand
        showNotice(
            title: L("清理 RegionSpoof 内核缓存（AuxKC）", ja: "RegionSpoof の AuxKC 残留を解除", en: "Clear RegionSpoof AuxKC Cache"),
            details: L(
                "已删除 /Library/Extensions/RegionSpoof.kext，但 Apple Silicon 的内核缓存（AuxKC）仍在开机时加载它。\n\n① 桌面清理：复制下方命令在终端运行并授权后重启；\n② 彻底恢复：进恢复模式「启动安全性实用工具」切回「完整安全性」并执行 csrutil enable。",
                ja: "/Library/Extensions/RegionSpoof.kext は削除済みですが、Apple Silicon の AuxKC に旧拡張が残留しています。\n\n① ターミナルで下のコマンドを実行・承認して再起動；\n② 完全復元：リカバリで「完全なセキュリティ」へ戻し csrutil enable。",
                en: "/Library/Extensions/RegionSpoof.kext is already deleted, but Apple Silicon's AuxKC still loads it at boot.\n\n1) Terminal: run the copied command, authorize, and reboot.\n2) Full restore: switch to Full Security in Recovery Mode and run csrutil enable."
            ),
            glyph: "wrench.and.screwdriver.fill",
            tint: .systemOrange,
            primaryTitle: L("复制终端清理命令", ja: "再構築コマンドをコピー", en: "Copy Rebuild Cmd"),
            primaryAction: { [weak self] in
                guard let self else { return }
                _ = self.copyToPasteboard(cmd)
                FloatingPasteHUD.shared.show(
                    message: L("已复制：\(cmd)", ja: "コピーしました：\(cmd)", en: "Copied: \(cmd)"),
                    symbol: "terminal.fill",
                    tint: .systemGreen
                )
            },
            secondaryTitle: L("返回", ja: "戻る", en: "Back"),
            secondaryAction: { [weak self] in
                self?.showRecoveryCard(snap)
            }
        )
    }

    // MARK: - Built-In Zero-SIP Qwen Bridge Modal & Actions

    func showQwenBridgeModal() {
        let snap = state?.snapshot
        let status = snap?.qwenBridge ?? .notInstalled
        let body = presentPopover(width: 560, height: 356)

        body.addText(
            L("千问借壳换大模型（免关 SIP · 27.3+）", ja: "Qwen ブリッジでモデル切替（SIP 不要 · 27.3+）", en: "Qwen Bridge · Any AI Model (No SIP · 27.3+)"),
            22, 14, 490, 22, size: 15.5, weight: .semibold, alignment: .left
        )

        let osBlocked = snap?.isQwenBridgeBlockedByOS == true
        let needsHelperUpgrade = !osBlocked && status.installed && (snap?.qwenBridgeHelperOutdated == true)
        let needsSystemQwenEnable = !osBlocked && !needsHelperUpgrade && status.isHealthy && snap?.systemQwenExtension == .disabled
        let subtitle: String
        let subColor: NSColor
        if osBlocked {
            subtitle = status.installed
                ? L(
                    "⚠ macOS 27.3.1+ 拒绝本地 CA，桥接已失效，请点下方「停用并彻底清理」恢复原生千问",
                    ja: "⚠ macOS 27.3.1+ は独自 CA を拒否。「停止・完全削除」で公式 Qwen へ戻してください",
                    en: "⚠ macOS 27.3.1+ blocks local CAs — click \"Stop & Remove\" to restore native Qwen"
                )
                : L(
                    "⚠ macOS 27.3.1+ 拦截本地 CA，免 SIP 千问桥接仅限 macOS 27.3（26C62）",
                    ja: "⚠ macOS 27.3.1+ はローカル CA を拒否（SIP 不要ブリッジは 27.3 のみ対応）",
                    en: "⚠ macOS 27.3.1+ blocks local CAs — Zero-SIP bridge only works on macOS 27.3"
                )
            subColor = .systemOrange
        } else if needsHelperUpgrade {
            subtitle = L(
                "⚠ 新版桥接组件使用系统钥匙串，请重新输入密钥后保存",
                ja: "⚠ 新版コンポーネント用に API キーを再入力してください",
                en: "⚠ Re-enter your key to upgrade to System Keychain storage."
            )
            subColor = .systemOrange
        } else if needsSystemQwenEnable {
            subtitle = L(
                "⚠ 桥接已运行，还差 1 步：去系统设置开启并登录「千问」",
                ja: "⚠ 稼働中・あと 1 歩：設定で Qwen をオン＆サインイン",
                en: "⚠ Running · 1 step left: Enable & sign in to Qwen"
            )
            subColor = .systemOrange
        } else if status.isHealthy {
            subtitle = L(
                "● 运行中（PID \(status.pid ?? 0)）· \(status.provider.uppercased()) / \(status.model) · X.509 域名锁死 CA（仅限千问 3 域名）",
                ja: "● 稼働中（PID \(status.pid ?? 0)）· \(status.provider.uppercased()) / \(status.model) · Qwen 3 ドメイン限定 CA",
                en: "● Running (PID \(status.pid ?? 0)) · \(status.provider.uppercased()) / \(status.model) · 3-Domain CA"
            )
            subColor = .systemGreen
        } else if status.installed {
            subtitle = L("桥接未就绪。请重新保存配置或停用并清理。", ja: "ブリッジを再設定するか、停止して削除してください。", en: "Bridge unavailable. Save again or stop and remove it.")
            subColor = .systemOrange
        } else if let snap, !snap.isEligibleForQwenBridgeUI {
            subtitle = L(
                "提示：本机已在海外轨（直接用原生 ChatGPT）；千问桥接仅在 27.3 国行千问轨生效。",
                ja: "ヒント：この Mac はすでに海外枠です。Qwen ブリッジは 27.3 中国本土枠専用です。",
                en: "Note: Already on overseas track (use native ChatGPT); Qwen Bridge is for 27.3 CN track."
            )
            subColor = .systemOrange
        } else {
            subtitle = L(
                "仅处理千问 3 域名。保存后请在系统设置中开启「千问」并在本机授权。",
                ja: "SIP・Surge 不要。有効化後、システム設定で「Qwen」をオン＆サインインすれば完了。",
                en: "Local authorization only. Enable Qwen in Settings after setup."
            )
            subColor = .secondaryLabelColor
        }
        let subField = NSTextField(labelWithString: subtitle)
        subField.font = .systemFont(ofSize: 11.5, weight: (osBlocked || status.running || needsSystemQwenEnable || needsHelperUpgrade) ? .medium : .regular)
        subField.textColor = subColor
        subField.lineBreakMode = .byTruncatingTail
        body.place(subField, 22, 39, needsSystemQwenEnable ? 380 : 516, 18)
        if needsSystemQwenEnable {
            let openSiriBtn = ClosureSmallButton(
                title: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Siri Settings"),
                symbol: "gearshape",
                toolTip: L("前往「Apple 智能与 Siri → 扩展 → 千问」开启并登录", ja: "「Apple Intelligence と Siri → 機能拡張 → Qwen」を開く", en: "Open Apple Intelligence & Siri → Extensions → Qwen to enable and sign in")
            ) { [weak self] in
                self?.recheckQwenBridgeOnReturn = true
                self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension")
            }
            body.place(openSiriBtn, 408, 37, 130, 21)
        }

        func makeLabel(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
            let lbl = NSTextField(labelWithString: text)
            lbl.font = .systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = .secondaryLabelColor
            lbl.alignment = .right
            body.place(lbl, x, y + 3, w, 18)
        }

        func makeModelCombo(value: String, items: [String], placeholder: String) -> NSComboBox {
            let cb = NSComboBox(frame: .zero)
            cb.controlSize = .small
            cb.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
            cb.usesDataSource = false
            cb.completes = true
            cb.numberOfVisibleItems = 10
            cb.placeholderString = placeholder
            if !items.isEmpty { cb.addItems(withObjectValues: items) }
            cb.stringValue = value
            return cb
        }

        let providers = QwenBridgeProviderID.allCases
        let formats = QwenBridgeAPIFormat.allCases
        let imageModes: [QwenBridgeImageMode] = [.followChat, .openai, .gemini, .grok, .disabled]

        let rawSavedProvider = QwenBridgeProviderID(rawValue: status.provider) ?? .openai
        // If a saved official provider used a non-official relay URL, show it under Custom/Relay so the URL stays editable.
        let savedBaseClean = status.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let officialBaseClean = rawSavedProvider.defaultBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let currentProvider: QwenBridgeProviderID = (rawSavedProvider != .custom && !savedBaseClean.isEmpty && savedBaseClean != officialBaseClean)
            ? .custom
            : rawSavedProvider
        let currentFormat = QwenBridgeAPIFormat(rawValue: status.apiFormat) ?? currentProvider.defaultAPIFormat
        let rawSavedImageMode = QwenBridgeImageMode(rawValue: status.imageMode) ?? .followChat
        let currentImageMode: QwenBridgeImageMode = (!status.enableImage)
            ? .disabled
            : (rawSavedImageMode == .custom ? .followChat : rawSavedImageMode)

        makeLabel(L("服务商", ja: "提供元", en: "Provider"), 16, 66, 56)
        let providerPopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        providerPopup.controlSize = .small
        providerPopup.font = .systemFont(ofSize: 12)
        for p in providers {
            let title = (p == .custom) ? L("自定义 / 中转站", ja: "カスタム / 中継 API", en: "Custom / Relay API") : p.displayName
            providerPopup.addItem(withTitle: title)
        }
        providerPopup.selectItem(at: providers.firstIndex(of: currentProvider) ?? 0)
        body.place(providerPopup, 78, 65, 186, 24)

        makeLabel(L("协议", ja: "形式", en: "Format"), 270, 66, 56)
        let formatPopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        formatPopup.controlSize = .small
        formatPopup.font = .systemFont(ofSize: 12)
        let formatTitles: [QwenBridgeAPIFormat: String] = [
            .openaiResponses: "OpenAI Responses",
            .openaiChat: "OpenAI Chat (/v1)",
            .anthropic: "Anthropic (/messages)",
            .gemini: "Google Gemini",
        ]
        for f in formats { formatPopup.addItem(withTitle: formatTitles[f] ?? f.rawValue) }
        formatPopup.selectItem(at: formats.firstIndex(of: currentFormat) ?? 0)
        body.place(formatPopup, 330, 65, 208, 24)

        makeLabel(L("接口地址", ja: "API URL", en: "API URL"), 16, 98, 56)
        let initialBaseURL = (currentProvider == .custom)
            ? status.baseURL
            : currentProvider.defaultBaseURL
        let baseURLField = NSTextField(string: initialBaseURL)
        baseURLField.controlSize = .small
        baseURLField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        body.place(baseURLField, 78, 97, currentProvider == .custom ? 460 : 362, 23)

        var switchToRelayHandler: (() -> Void)?
        let switchRelayBtn = ClosureSmallButton(
            title: L("切换中转站", ja: "中継 API へ", en: "Use Relay"),
            toolTip: L("官方服务商锁定官方地址；使用第三方中转站或自定义地址请点此切换", ja: "公式提供元は公式 URL 固定です。中継・カスタム API を使う場合はこちら", en: "Official providers lock their official URL. Click here for a third-party relay or custom endpoint.")
        ) {
            switchToRelayHandler?()
        }
        body.place(switchRelayBtn, 446, 97, 92, 23)

        makeLabel("API Key", 16, 130, 56)
        let apiKeyField = NSSecureTextField(string: "")
        apiKeyField.controlSize = .small
        apiKeyField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let keyPlaceholder = L("请输入 API Key", ja: "API Key を入力", en: "Enter API key")
        apiKeyField.placeholderString = status.hasAPIKey && status.lastSaveID != nil && !needsHelperUpgrade
            ? L("同一地址留空沿用", ja: "同じ URL なら省略可", en: "Blank keeps matching key")
            : keyPlaceholder
        body.place(apiKeyField, 78, 129, 186, 23)

        makeLabel(L("对话模型", ja: "モデル", en: "Model"), 270, 130, 56)
        let modelCombo = makeModelCombo(
            value: status.model.isEmpty ? currentProvider.defaultModel : status.model,
            items: currentProvider.presetChatModels,
            placeholder: currentProvider == .custom ? L("自动检测或手动填写", ja: "自動取得または手入力", en: "Auto-detect or enter manually") : currentProvider.defaultModel
        )
        body.place(modelCombo, 330, 129, 178, 23)

        var fetchModelsHandler: (() -> Void)?
        let fetchModelsBtn = ClosureSmallButton(
            symbol: "arrow.clockwise",
            toolTip: L("从接口自动检测可用模型列表并填入下拉框", ja: "API から利用可能なモデル一覧を自動取得", en: "Auto-fetch available models from the endpoint into the dropdown")
        ) {
            fetchModelsHandler?()
        }
        body.place(fetchModelsBtn, 512, 129, 26, 23)

        makeLabel(L("AI 绘图", ja: "画像生成", en: "Images"), 16, 162, 56)
        let imageModePopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        imageModePopup.controlSize = .small
        imageModePopup.font = .systemFont(ofSize: 12)
        let imgModeTitles: [QwenBridgeImageMode: String] = [
            .followChat: L("跟随对话服务商", ja: "会話提供元と同じ", en: "Same as Chat Provider"),
            .openai: "OpenAI (gpt-image)",
            .gemini: "Google Gemini",
            .grok: "xAI Grok",
            .disabled: L("关闭画图", ja: "画像生成オフ", en: "Disable Image Gen"),
        ]
        for m in imageModes { imageModePopup.addItem(withTitle: imgModeTitles[m] ?? m.rawValue) }
        imageModePopup.selectItem(at: imageModes.firstIndex(of: currentImageMode) ?? 0)
        body.place(imageModePopup, 78, 161, 186, 24)

        makeLabel(L("绘图模型", ja: "画像モデル", en: "Model"), 270, 162, 56)
        let initialImgPresets: [String] = {
            switch currentImageMode {
            case .followChat: return currentProvider.presetImageModels
            case .openai: return QwenBridgeProviderID.openai.presetImageModels
            case .gemini: return QwenBridgeProviderID.gemini.presetImageModels
            case .grok: return QwenBridgeProviderID.grok.presetImageModels
            case .custom, .disabled: return []
            }
        }()
        let imageModelCombo = makeModelCombo(
            value: currentImageMode == .disabled ? "" : (status.imageModel.isEmpty ? currentProvider.defaultImageModel : status.imageModel),
            items: initialImgPresets,
            placeholder: L("留空按服务商默认", ja: "空欄で既定モデル", en: "Leave blank for default")
        )
        imageModelCombo.isEnabled = (currentImageMode != .disabled)
        body.place(imageModelCombo, 330, 161, 208, 23)

        func setComboItems(_ combo: NSComboBox, items: [String]) {
            let current = combo.stringValue
            combo.removeAllItems()
            if !items.isEmpty { combo.addItems(withObjectValues: items) }
            combo.stringValue = current
        }

        func makeCheck(_ title: String, on: Bool, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> ClosureCheckBox {
            let cb = ClosureCheckBox(title: title, on: on)
            body.place(cb, x, y, w, 19)
            return cb
        }

        let chatCB = makeCheck(L("Siri 对话与追问", ja: "Siri 会話・追質問", en: "Siri Chat & Follow-up"), on: status.enableChat, 22, 196, 166)
        let composeCB = makeCheck(L("写作工具「撰写」", ja: "作文ツール「作成」", en: "Writing Tools Compose"), on: status.enableCompose, 196, 196, 166)
        let visionCB = makeCheck(L("视觉智能识图", ja: "ビジュアル認識", en: "Visual Intelligence"), on: status.enableVision, 370, 196, 168)
        let imageCB = makeCheck(L("AI 画图与改图", ja: "AI 画像生成・編集", en: "AI Image Gen & Edit"), on: currentImageMode != .disabled, 22, 220, 166)
        let webCB = makeCheck(L("联网搜索引用", ja: "Web 検索・出典", en: "Web Search Citations"), on: status.enableWebSearch, 196, 220, 166)
        let acctCB = makeCheck(L("设置页显示模型名", ja: "設定にモデル名表示", en: "Show Model in Settings"), on: status.enableAccountLabel, 370, 220, 168)

        let hint = L(
            "保存时写入系统钥匙串并清除旧版缓存。测试和刷新模型只使用本次输入的密钥。",
            ja: "保存時にシステムキーチェーンへ移し、旧キャッシュを削除します。テストと更新にはキーの入力が必要です。",
            en: "Saving uses the System Keychain and clears the legacy cache. Testing and model refresh use only the key you enter."
        )
        let testLabel = NSTextField(wrappingLabelWithString: hint)
        let imageKeyField = NSSecureTextField(string: "")
        imageKeyField.controlSize = .small
        body.place(imageKeyField, 22, 254, 186, 23)
        testLabel.font = .systemFont(ofSize: 11.5)
        testLabel.textColor = .secondaryLabelColor
        testLabel.maximumNumberOfLines = 2
        body.place(testLabel, 22, 250, 516, 36)

        var requestID = UUID()
        func canRetainImageKey(_ mode: QwenBridgeImageMode) -> Bool {
            !needsHelperUpgrade && status.lastSaveID != nil && status.hasImageAPIKey &&
                status.imageMode == mode.rawValue && status.imageBaseURL.isEmpty
        }
        func updateKeyFields() {
            requestID = UUID()
            let provider = providers[max(0, providerPopup.indexOfSelectedItem)]
            let mode = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            let separate = mode != .disabled && mode != .followChat && mode.rawValue != provider.rawValue
            imageKeyField.stringValue = ""
            imageKeyField.isHidden = !separate
            imageKeyField.placeholderString = canRetainImageKey(mode)
                ? L("留空沿用绘图密钥", ja: "空欄で画像キーを維持", en: "Blank keeps image key")
                : L("独立绘图 API Key", ja: "画像用 API Key", en: "Separate image API key")
            testLabel.frame = NSRect(x: separate ? 218 : 22, y: 250, width: separate ? 320 : 516, height: 36)
            testLabel.textColor = .secondaryLabelColor
            testLabel.stringValue = separate ? L(
                "绘图提示词将发送给所选绘图服务，参考图仅限同一服务。", ja: "画像用プロンプトは選択先に送信。参照画像は同じ提供元に限定。", en: "Image prompts go to the selected service. Reference images stay with the chat provider."
            ) : hint
        }
        updateKeyFields()

        func applyProviderUIState(_ p: QwenBridgeProviderID, resetFields: Bool, focusURL: Bool) {
            let isCustom = (p == .custom)
            baseURLField.isEditable = isCustom
            baseURLField.isSelectable = true
            baseURLField.textColor = isCustom ? .labelColor : .secondaryLabelColor
            baseURLField.frame = NSRect(x: 78, y: 97, width: isCustom ? 460 : 362, height: 23)
            switchRelayBtn.isHidden = isCustom
            baseURLField.placeholderString = isCustom
                ? L("填写中转站或兼容接口地址（如 https://.../v1）", ja: "中継 / 互換 API URL（例: https://.../v1）", en: "Enter relay or compatible endpoint (e.g. https://.../v1)")
                : p.defaultBaseURL
            modelCombo.placeholderString = isCustom
                ? L("自动检测或手动填写", ja: "自動取得または手入力", en: "Auto-detect or enter manually")
                : p.defaultModel
            if resetFields {
                updateKeyFields()
                if let fIdx = formats.firstIndex(of: p.defaultAPIFormat) { formatPopup.selectItem(at: fIdx) }
                baseURLField.stringValue = isCustom ? "" : p.defaultBaseURL
                apiKeyField.stringValue = ""
                apiKeyField.placeholderString = keyPlaceholder
                setComboItems(modelCombo, items: p.presetChatModels)
                modelCombo.stringValue = isCustom ? "" : p.defaultModel
                if imageModes[max(0, imageModePopup.indexOfSelectedItem)] == .followChat {
                    setComboItems(imageModelCombo, items: p.presetImageModels)
                    imageModelCombo.stringValue = isCustom ? "" : p.defaultImageModel
                }
            }
            if focusURL {
                baseURLField.window?.makeFirstResponder(baseURLField)
            }
        }

        applyProviderUIState(currentProvider, resetFields: false, focusURL: false)

        switchToRelayHandler = {
            if let customIdx = providers.firstIndex(of: .custom) {
                providerPopup.selectItem(at: customIdx)
            }
            applyProviderUIState(.custom, resetFields: true, focusURL: true)
        }

        providerPopup.onSelectionChange = { idx in
            guard idx >= 0 && idx < providers.count else { return }
            let p = providers[idx]
            applyProviderUIState(p, resetFields: true, focusURL: p == .custom)
        }

        formatPopup.onSelectionChange = { _ in
            // Protocol changes can change the effective path of a custom base URL.
            apiKeyField.stringValue = ""
            apiKeyField.placeholderString = keyPlaceholder
            updateKeyFields()
        }

        func syncImageModeUI(_ mode: QwenBridgeImageMode, resetModel: Bool) {
            updateKeyFields()
            let enabled = (mode != .disabled)
            imageCB.state = enabled ? .on : .off
            imageModelCombo.isEnabled = enabled
            guard resetModel else { return }
            switch mode {
            case .followChat:
                let p = providers[max(0, providerPopup.indexOfSelectedItem)]
                setComboItems(imageModelCombo, items: p.presetImageModels)
                imageModelCombo.stringValue = p.defaultImageModel
            case .openai:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.openai.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.openai.defaultImageModel
            case .gemini:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.gemini.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.gemini.defaultImageModel
            case .grok:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.grok.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.grok.defaultImageModel
            case .custom, .disabled:
                setComboItems(imageModelCombo, items: [])
                imageModelCombo.stringValue = ""
            }
        }

        imageModePopup.onSelectionChange = { idx in
            guard idx >= 0 && idx < imageModes.count else { return }
            syncImageModeUI(imageModes[idx], resetModel: true)
        }

        imageCB.onToggle = { isOn in
            if !isOn {
                if let disabledIdx = imageModes.firstIndex(of: .disabled) {
                    imageModePopup.selectItem(at: disabledIdx)
                }
                syncImageModeUI(.disabled, resetModel: true)
            } else {
                let curMode = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
                let target: QwenBridgeImageMode = (curMode == .disabled) ? .followChat : curMode
                if let idx = imageModes.firstIndex(of: target) {
                    imageModePopup.selectItem(at: idx)
                }
                syncImageModeUI(target, resetModel: true)
            }
        }

        fetchModelsHandler = { [weak body] in
            let p = providers[max(0, providerPopup.indexOfSelectedItem)]
            let f = formats[max(0, formatPopup.indexOfSelectedItem)]
            let im = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            let rawURL = (p == .custom)
                ? baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                : p.defaultBaseURL
            let rawKey = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard QwenBridgeConfig.validKey(rawKey) else {
                testLabel.textColor = .systemOrange
                testLabel.stringValue = L("刷新模型前请先输入 API Key。", ja: "更新前に API Key を入力してください。", en: "Enter the API key to refresh models.")
                return
            }
            var probeCfg = QwenBridgeConfig.defaultConfig
            probeCfg.provider = p
            probeCfg.apiFormat = f
            probeCfg.baseURL = rawURL
            probeCfg.apiKey = rawKey
            guard !probeCfg.normalizedBaseURL().isEmpty else {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请输入有效的 HTTPS 地址。", ja: "有効な HTTPS URL を入力してください。", en: "Enter a valid HTTPS URL.")
                return
            }
            let id = UUID()
            requestID = id
            fetchModelsBtn.isEnabled = false
            testLabel.textColor = .secondaryLabelColor
            testLabel.stringValue = L("正在自动检测接口可用模型…", ja: "利用可能なモデル一覧を自動取得中…", en: "Fetching available models from endpoint…")

            DispatchQueue.global(qos: .userInitiated).async {
                let res = BuiltInQwenBridgeRunner.fetchAvailableModels(config: probeCfg)
                DispatchQueue.main.async {
                    guard body != nil else { return }
                    fetchModelsBtn.isEnabled = true
                    guard requestID == id else { return }
                    if res.ok {
                        if !res.chatModels.isEmpty {
                            setComboItems(modelCombo, items: res.chatModels)
                            let cur = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if cur.isEmpty || !res.chatModels.contains(cur) {
                                modelCombo.stringValue = res.chatModels[0]
                            }
                        }
                        if !res.imageModels.isEmpty && (im == .followChat || im == .custom) {
                            setComboItems(imageModelCombo, items: res.imageModels)
                            let curImg = imageModelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if curImg.isEmpty || !res.imageModels.contains(curImg) {
                                imageModelCombo.stringValue = res.imageModels[0]
                            }
                        }
                        testLabel.textColor = .systemGreen
                        testLabel.stringValue = L(
                            "✓ \(res.summary)，已填入下拉框可直接选择。",
                            ja: "✓ \(res.chatModels.count) 件のモデルを検出（ドロップダウンから選択可）。",
                            en: "✓ Found \(res.chatModels.count) model(s) — ready to pick from the dropdown."
                        )
                    } else {
                        testLabel.textColor = .systemOrange
                        testLabel.stringValue = "✗ " + res.summary
                    }
                }
            }
        }

        let fieldDelegate = BridgeEndpointDelegate()
        fieldDelegate.onChange = { [weak apiKeyField] field in
            requestID = UUID()
            if field === baseURLField {
                apiKeyField?.stringValue = ""
                apiKeyField?.placeholderString = keyPlaceholder
                updateKeyFields()
            }
        }
        fieldDelegate.onClose = {
            requestID = UUID()
            apiKeyField.stringValue = ""
            imageKeyField.stringValue = ""
            providerPopup.onSelectionChange = nil
            formatPopup.onSelectionChange = nil
            imageModePopup.onSelectionChange = nil
            imageCB.onToggle = nil
            switchToRelayHandler = nil
            fetchModelsHandler = nil
        }
        baseURLField.delegate = fieldDelegate
        apiKeyField.delegate = fieldDelegate
        modalFieldDelegate = fieldDelegate

        func collectConfig(forSave: Bool = true) -> QwenBridgeConfig? {
            let p = providers[max(0, providerPopup.indexOfSelectedItem)]
            let f = formats[max(0, formatPopup.indexOfSelectedItem)]
            let im = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            let rawURL = (p == .custom)
                ? baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                : p.defaultBaseURL
            let rawModel = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawKey = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

            if rawURL.isEmpty {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先填写有效的自定义 / 中转站接口地址（以 https:// 开头）。", ja: "有効な API URL（https:// 始まり）を入力してください。", en: "Enter a valid Custom / Relay API URL (starting with https://).")
                return nil
            }
            if rawModel.isEmpty && p.defaultModel.isEmpty {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先选择或填写对话模型名称（可点右侧刷新自动检测）。", ja: "モデル名を選択または入力してください。", en: "Select or enter a chat model name (or click Refresh to auto-detect).")
                return nil
            }
            let config = QwenBridgeConfig(
                provider: p,
                apiFormat: f,
                baseURL: rawURL,
                model: rawModel.isEmpty ? p.defaultModel : rawModel,
                apiKey: rawKey,
                imageMode: im,
                imageBaseURL: "",
                imageModel: imageModelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                imageAPIKey: imageKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                enableChat: chatCB.state == .on,
                enableCompose: composeCB.state == .on,
                enableVision: visionCB.state == .on,
                enableImage: imageCB.state == .on && im != .disabled,
                enableWebSearch: webCB.state == .on,
                enableAccountLabel: acctCB.state == .on,
                timeoutSeconds: max(15, status.timeoutSeconds > 0 ? status.timeoutSeconds : 60),
                systemPrompt: ""
            )
            guard !config.normalizedBaseURL().isEmpty else {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请检查 HTTPS 地址，不能包含登录信息、查询参数或片段。", ja: "認証情報やクエリのない HTTPS URL を入力してください。", en: "Enter an HTTPS URL without credentials, query or fragment.")
                return nil
            }
            let keepKey = !needsHelperUpgrade && status.canRetainChatKey(for: config)
            if !QwenBridgeConfig.validKey(rawKey) && !(rawKey.isEmpty && keepKey) {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先填写该服务商的 API Key（网页版 ChatGPT Plus 登录无法直接当 API Key）。", ja: "このプロバイダの API Key を入力してください。", en: "Enter an API Key for this provider (web ChatGPT Plus login cannot be used as an API Key).")
                return nil
            }
            let retainImage = config.imageAPIKey.isEmpty && canRetainImageKey(im)
            if forSave && !imageKeyField.isHidden && !retainImage &&
                (!QwenBridgeConfig.validKey(config.imageAPIKey) || config.imageAPIKey == config.apiKey) {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请单独输入绘图服务的密钥。", ja: "画像用に別のキーを入力してください。", en: "Enter a separate key for the image provider.")
                return nil
            }
            return config
        }

        let runTest: (NSButton) -> Void = { [weak body] sender in
            guard let cfg = collectConfig(forSave: false) else { return }
            let origTitle = sender.title
            guard !cfg.apiKey.isEmpty else {
                testLabel.textColor = .systemOrange
                testLabel.stringValue = L("测试前请先输入 API Key。", ja: "テスト前に API Key を入力してください。", en: "Enter the API key to test.")
                return
            }
            let id = UUID()
            requestID = id
            sender.isEnabled = false
            sender.title = L("测试中…", ja: "テスト中…", en: "Testing…")
            testLabel.textColor = .secondaryLabelColor
            testLabel.stringValue = L("正在直连测试 \(cfg.provider.shortLabel) · \(cfg.effectiveModel)…", ja: "\(cfg.provider.shortLabel) · \(cfg.effectiveModel) へ接続テスト中…", en: "Testing direct connection to \(cfg.provider.shortLabel) · \(cfg.effectiveModel)…")
            DispatchQueue.global(qos: .userInitiated).async {
                let res = BuiltInQwenBridgeRunner.testConnection(config: cfg)
                DispatchQueue.main.async {
                    guard body != nil else { return }
                    sender.isEnabled = true
                    sender.title = origTitle
                    guard requestID == id else { return }
                    testLabel.textColor = res.ok ? .systemGreen : .systemRed
                    testLabel.stringValue = (res.ok ? "✓ " : "✗ ") + res.summary
                }
            }
        }

        if status.installed {
            body.place(
                LaunchActionButton(L("测试连通", ja: "接続テスト", en: "Test API"), symbol: "antenna.radiowaves.left.and.right") { sender in runTest(sender) },
                22, 300, 122, 36
            )
            let primarySaveTitle: String = {
                if needsHelperUpgrade { return L("保存并升级", ja: "保存して更新", en: "Save & Upgrade") }
                return status.running ? L("保存并重启", ja: "保存して反映", en: "Save & Restart") : L("保存并启用", ja: "保存して起動", en: "Save & Enable")
            }()
            body.place(
                LaunchActionButton(
                    primarySaveTitle,
                    symbol: "checkmark.shield.fill",
                    primary: true
                ) { [weak self] _ in
                    guard let cfg = collectConfig() else { return }
                    self?.executeQwenBridgeInstallOrUpdate(config: cfg, isUpdate: status.running)
                },
                154, 300, 198, 36
            )
            body.place(
                LaunchActionButton(L("停用并彻底清理", ja: "停止・完全削除", en: "Stop & Remove"), symbol: "trash", symbolTint: .systemRed) { [weak self] _ in
                    self?.executeQwenBridgeUninstall()
                },
                362, 300, 176, 36
            )
        } else {
            body.place(
                LaunchActionButton(L("测试连通（免密码）", ja: "接続テスト", en: "Test Connection"), symbol: "antenna.radiowaves.left.and.right") { sender in runTest(sender) },
                22, 300, 166, 36
            )
            body.place(
                LaunchActionButton(L("保存并启用免 SIP 桥接", ja: "保存して有効化", en: "Save & Enable Bridge"), symbol: "bolt.shield.fill", primary: true) { [weak self] _ in
                    guard let cfg = collectConfig() else { return }
                    self?.executeQwenBridgeInstallOrUpdate(config: cfg, isUpdate: false)
                },
                198, 300, 340, 36
            )
        }
    }

    private func executeQwenBridgeInstallOrUpdate(config: QwenBridgeConfig, isUpdate: Bool) {
        busyOperation = true
        showBusyModal(
            title: isUpdate
                ? L("正在更新千问桥接配置…", ja: "Qwen ブリッジ設定を更新中…", en: "Reloading Qwen Bridge Config…")
                : L("正在启用免关 SIP 千问桥接…", ja: "SIP 不要 Qwen ブリッジを導入中…", en: "Enabling No-SIP Qwen Bridge…"),
            detail: isUpdate
                ? L("请在弹窗中确认管理员授权以更新配置并重启本地服务。", ja: "ダイアログで管理者認証を許可し、設定を更新・反映してください。", en: "Authorize as administrator to update config and restart the local service.")
                : L("首次启用将依次弹出 2 次系统认证（① 管理员密码安装服务、② 指纹/密码信任仅限千问 3 域名的本地 CA）。", ja: "初回は 2 回の認証（① 管理者認証で導入、② Qwen 3 ドメイン限定 CA の信頼許可）が順に開きます。", en: "First-time setup prompts twice: ① Admin password to install the service, ② Touch ID/password to trust the 3-domain local CA.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = isUpdate
                ? BuiltInQwenBridgeRunner.updateConfig(config: config)
                : BuiltInQwenBridgeRunner.install(config: config)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.presentQwenBridgeOutcome(outcome, isUpdate: isUpdate)
            }
        }
    }

    func presentQwenBridgeOutcome(
        _ outcome: BuiltInQwenBridgeOutcome,
        isUpdate: Bool,
        qwenExtensionState: SystemQwenExtensionState = LocalSystemInspector.readSystemQwenExtensionState()
    ) {
        let openSiriSettings: () -> Void = { [weak self] in
            self?.recheckQwenBridgeOnReturn = true
            self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension")
        }
        switch outcome {
        case .cancelled:
            dismissOverlay()
        case .installed(let detail), .updated(let detail):
            switch qwenExtensionState {
            case .disabled:
                showNotice(
                    title: L("桥接已启动，还差最后 1 步！", ja: "ブリッジ稼働中・あと 1 歩！", en: "Bridge Active — 1 Step Left!"),
                    details: L(
                        "本地服务已就绪，但系统设置尚未开启「千问」。\n前往「Apple 智能与 Siri → 扩展 → 千问」开启并在本机授权。",
                        ja: "ローカルブリッジは稼働中ですが、システム設定の「Qwen」がまだオフです。\n「Apple Intelligence と Siri → 機能拡張 → Qwen」で有効にしてローカル認証。",
                        en: "The local bridge is running, but \"Qwen\" is still off in System Settings.\nOpen Apple Intelligence & Siri → Extensions → Qwen, enable it, and authorize locally."
                    ),
                    glyph: "hand.point.right.fill",
                    tint: .systemOrange,
                    primaryTitle: L("打开 Siri 设置开千问", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    primaryAction: openSiriSettings,
                    secondaryTitle: L("我已开启，刷新", ja: "有効化済み・再診断", en: "Enabled, Recheck"),
                    secondaryAction: { [weak self] in self?.refreshAll() }
                )
            case .unknown:
                showNotice(
                    title: isUpdate ? L("配置已更新！", ja: "設定を更新しました！", en: "Config Updated!") : L("免关 SIP 千问桥接已就绪！", ja: "SIP 不要 Qwen ブリッジが稼働中！", en: "No-SIP Qwen Bridge Ready!"),
                    details: detail,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    primaryAction: openSiriSettings,
                    secondaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                    secondaryAction: { [weak self] in self?.refreshAll() }
                )
            case .enabled:
                showNotice(
                    title: isUpdate ? L("配置已更新！", ja: "設定を更新しました！", en: "Config Updated!") : L("免关 SIP 千问桥接已就绪！", ja: "SIP 不要 Qwen ブリッジが稼働中！", en: "No-SIP Qwen Bridge Ready!"),
                    details: detail,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                    primaryAction: { [weak self] in self?.refreshAll() },
                    secondaryTitle: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    secondaryAction: openSiriSettings
                )
            }
        case .uninstalled(let detail):
            showNotice(title: L("已清理", ja: "削除完了", en: "Removed"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
        case .portConflict(let detail, let copyCommand):
            if let cmd = copyCommand {
                showNotice(
                    title: L("443 端口已被占用", ja: "443 ポートが使用中", en: "Port 443 Already in Use"),
                    details: detail,
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    secondaryTitle: L("复制释放命令", ja: "解放コマンドをコピー", en: "Copy Release Cmd"),
                    secondaryButtonAction: { [weak self] sender in
                        if self?.copyToPasteboard(cmd) == true {
                            sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                        }
                    }
                )
            } else {
                showNotice(
                    title: L("443 端口已被占用", ja: "443 ポートが使用中", en: "Port 443 Already in Use"),
                    details: detail,
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
            }
        case .failed(let err):
            showNotice(
                title: L("千问桥接操作失败", ja: "Qwen ブリッジ操作に失敗", en: "Qwen Bridge Failed"),
                details: err,
                glyph: "exclamationmark.triangle.fill",
                tint: .systemRed,
                primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                primaryAction: { [weak self] in self?.refreshAll() }
            )
        }
    }

    private func executeQwenBridgeUninstall() {
        busyOperation = true
        showBusyModal(
            title: L("正在停用并彻底清理千问桥接…", ja: "Qwen ブリッジを停止・完全削除中…", en: "Removing Qwen Bridge…"),
            detail: L("将停止本地转发服务、撤销系统钥匙串中的本地限定 CA 并清理 /etc/hosts。", ja: "ローカル転送の停止、限定 CA の削除、/etc/hosts の復元を実行します。", en: "Stopping local bridge, revoking the 3-domain CA from System Keychain, and cleaning /etc/hosts.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInQwenBridgeRunner.uninstall()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .uninstalled(let detail):
                    self.showNotice(
                        title: L("已彻底清理千问桥接", ja: "Qwen ブリッジを完全に削除しました", en: "Qwen Bridge Removed"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .installed(let detail), .updated(let detail):
                    self.showNotice(title: L("完成", ja: "完了", en: "Done"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .portConflict(let detail, _), .failed(let detail):
                    self.showNotice(title: L("清理失败", ja: "削除に失敗しました", en: "Removal Failed"), details: detail, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func runMapsCacheResetAsync() {
        busyOperation = true
        showBusyModal(
            title: L("正在重置地图缓存…", ja: "マップキャッシュをリセット中…", en: "Resetting Maps Cache…"),
            detail: L("将关闭苹果「地图」并清理 GeoServices 缓存，无需管理员密码。", ja: "Apple「マップ」を終了して GeoServices キャッシュを削除します（パスワード不要）。", en: "Quitting Apple Maps and clearing GeoServices cache — no password needed.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            BuiltInLocaleHelper.resetGeoServicesCaches()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.showNotice(
                    title: L("地图缓存已清理", ja: "マップキャッシュを削除しました", en: "Maps Cache Cleared"),
                    details: L("已重启地图后台并清理 GeoServices 缓存，重新打开苹果「地图」即可生效。", ja: "マップのバックグラウンドと GeoServices キャッシュをリセットしました。Apple「マップ」を開き直してください。", en: "Restarted Maps services and cleared GeoServices cache. Reopen Apple Maps to apply."),
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                    primaryAction: { [weak self] in self?.refreshAll() }
                )
            }
        }
    }

    private func showAppleCDNSpeedupModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let cdn = state.snapshot.probes.appleCDN
        let spd = state.snapshot.appleCDNSpeedup
        let modalW: CGFloat = 468
        let modalH: CGFloat = 294
        let body = presentPopover(width: modalW, height: modalH)

        let title = spd.hostsSpeedupActive
            ? L("Apple 模型下载加速（检测到旧版临时 hosts）", ja: "Apple モデル CDN 高速化（旧一時 hosts 検出）", en: "Apple Model CDN Speedup (Legacy hosts)")
            : (cdn.status.isSlowProxied
                ? L("Apple 模型下载卡 13%？配置直连提速", ja: "モデル取得が 13% で停止？直結ルールで高速化", en: "Model Download Stuck at 13%? Direct CDN")
                : L("Apple 模型下载 CDN 状态", ja: "Apple モデル配信 CDN 状態", en: "Apple Model CDN Status"))
        body.addText(title, 34, 16, modalW - 68, 24, size: 15.5, weight: .semibold)

        let dlNote = spd.activeUAFDownloadCount > 0 ? L(" · 正在下载 \(spd.activeUAFDownloadCount) 项模型", ja: " · \(spd.activeUAFDownloadCount) 件のモデル取得中", en: " · Downloading \(spd.activeUAFDownloadCount) model(s)") : ""
        let statusText = "updates.cdn-apple.com\(L("：", ja: "：", en: ": "))\(cdn.status.shortText)\(dlNote)"
        let statusTint: NSColor = cdn.status.isSlowProxied ? .systemOrange : (cdn.status.isFast ? .systemGreen : .secondaryLabelColor)
        let pill = GlassBadgePill(text: statusText, tint: statusTint, fontSize: 11)
        let pillW = min(modalW - 44, max(200, pill.fittingSize.width + 12))
        body.place(pill, ((modalW - pillW) / 2).rounded(), 48, pillW, 22)

        let explain = L(
            """
            基础 Siri 本身可用；Apple 智能卡在 13% 通常是数 GB 大模型静态域名 updates.cdn-apple.com 被旁路由或全局代理误送往海外慢节点所致。
            • 推荐方案（永久治本、换网无忧）：在代理规则置顶 DOMAIN-SUFFIX,cdn-apple.com,DIRECT，并在 Mihomo fake-ip-filter 追加 +.cdn-apple.com（资格/Siri/PCC 仍走外区）。
            • 安全说明：为避免带电脑出门换网或卸载软件后影响 macOS 系统更新，本版本不再硬写 /etc/hosts；若曾启用过旧版临时 hosts 加速，可直接点下方一键还原。
            """,
            ja: """
            Apple Intelligence のモデル取得が 13% で止まる主な原因は、数 GB の配信ドメイン updates.cdn-apple.com が低速な海外プロキシを経由してしまうことです。
            • 推奨対策（恒久・回線切替も安心）：プロキシルール最上部に DOMAIN-SUFFIX,cdn-apple.com,DIRECT を置き、Mihomo の fake-ip-filter に +.cdn-apple.com を追加します（資格/Siri/PCC は海外維持）。
            • 安全性：外出先や削除後の macOS 更新トラブルを防ぐため /etc/hosts への新規書き込みは行いません。旧一時 hosts がある場合は下からワンクリック復元できます。
            """,
            en: """
            Basic Siri works, but Apple Intelligence stalling at 13% usually means updates.cdn-apple.com is routed through a slow overseas proxy.
            • Recommended (permanent, travel-safe): Put DOMAIN-SUFFIX,cdn-apple.com,DIRECT at top of proxy rules and add +.cdn-apple.com to Mihomo fake-ip-filter (keep Siri/PCC overseas).
            • Safety: To avoid breaking macOS updates on other networks, /etc/hosts is no longer modified. Click below to remove any legacy hosts speedup.
            """
        )
        body.addText(explain, 22, 80, modalW - 44, 114, size: 11.5, secondary: true, alignment: .left)

        let btnW: CGFloat = 206
        if spd.hostsSpeedupActive {
            body.place(
                LaunchActionButton(L("一键还原临时 CDN 加速", ja: "一時 CDN 高速化を復元", en: "Restore CDN Speedup"), symbol: "arrow.uturn.backward.circle", primary: true) { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）", en: "Copy Direct Rule"), symbol: "doc.on.doc") { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み", en: "Direct Rule Copied")
                        FloatingPasteHUD.shared.show(message: L("已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 规则", ja: "DOMAIN-SUFFIX,cdn-apple.com,DIRECT ルールをコピーしました", en: "Copied DOMAIN-SUFFIX,cdn-apple.com,DIRECT rule"), symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                    }
                },
                240, 204, btnW, 34
            )
        } else {
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）", en: "Copy Direct Rule"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み", en: "Direct Rule Copied")
                        FloatingPasteHUD.shared.show(message: L("已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 规则", ja: "DOMAIN-SUFFIX,cdn-apple.com,DIRECT ルールをコピーしました", en: "Copied DOMAIN-SUFFIX,cdn-apple.com,DIRECT rule"), symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                    }
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("让 AI 帮我配好直连规则", ja: "AI に直結ルールを設定してもらう", en: "Let AI Add Direct Rule"), symbol: "sparkles") { [weak self] _ in
                    let clientNote = state.snapshot.detectedProxyAppName.map {
                        L("（当前检测到的代理工具：\($0)）", ja: "（検出済みプロキシ：\($0)）", en: " (Detected proxy client: \($0))")
                    } ?? ""
                    let prompt = L(
                        "只检查下方 Apple CDN 直连规则\(clientNote)。先展示差异，经我确认并备份后再修改，保留其他分流和进程规则。",
                        ja: "下記の Apple CDN 直結ルールのみ確認してください\(clientNote)。差分を示し、承認とバックアップ後に変更し、他の振り分けとプロセスルールは維持してください。",
                        en: "Check only the Apple CDN direct rule below\(clientNote). Show the diff, get my approval and back up before editing, and preserve all other routing and process rules."
                    ) + "\n\n" + state.appleCDNDirectRuleSnippet
                    self?.presentAIHandoffCopiedModal(
                        title: L("CDN 直连指令已复制", ja: "CDN 直結の指示をコピーしました", en: "CDN Instructions Copied"),
                        subtitle: L("仅处理 Apple CDN 直连规则。", ja: "Apple CDN の直結ルールのみが対象です。", en: "Only the Apple CDN direct rule is in scope."),
                        prompt: prompt, compactPrompt: prompt
                    )
                },
                240, 204, btnW, 34
            )
        }
        body.place(
            LaunchActionButton(L("改完规则后，重新测速检测", ja: "ルール変更後に再計測する", en: "Re-test Speed After Updating Rules"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll()
            },
            22, 246, modalW - 44, 32
        )
    }

    private func executeAppleCDNSpeedupRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在还原 Apple CDN 临时加速…", ja: "Apple CDN 一時高速化を復元中…", en: "Restoring Apple CDN Settings…"),
            detail: L("请授权管理员密码，将清理 /etc/hosts 标记与临时路由。", ja: "管理者パスワードで承認してください。/etc/hosts の一時エントリとルートを削除します。", en: "Authorize as administrator to remove /etc/hosts entries and temporary routes.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInAppleCDNSpeedupRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail):
                    self.showNotice(
                        title: L("已还原 Apple CDN 设置", ja: "Apple CDN 設定を復元しました", en: "Apple CDN Restored"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("还原失败", ja: "復元に失敗しました", en: "Restore Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    // MARK: - AI Handoff

    private func handoffToAI(_ scenario: ScenarioID?) {
        guard !checking, !busyOperation, let state, let prompt = state.buildAIHandoff(for: scenario) else {
            NSSound.beep()
            return
        }
        let compact = state.buildCompactAIHandoff(for: scenario)
        let subtitle = isAutoPasteEnabled
            ? L("指令已复制；支持直填的 AI 会自动填入，其余桌面 AI 打开后自动 ⌘V 粘贴（不自动发送）。", ja: "プロンプトをコピー済み。対応 AI は自動入力、他のデスクトップ AI は起動後に自動 ⌘V します（自動送信なし）。", en: "Prompt copied. Supported AI apps prefill automatically; other desktop apps auto-paste with ⌘V (never auto-sends).")
            : L("指令已复制；支持直填的 AI 会自动填入，其余可开启下方「自动 ⌘V」或打开后按 ⌘V 粘贴。", ja: "プロンプトをコピー済み。対応 AI は自動入力、その他は下の「自動 ⌘V」をオンにするか起動後に ⌘V で貼り付けてください。", en: "Prompt copied. Supported AI apps prefill automatically; for others, enable Auto ⌘V below or press ⌘V.")
        presentAIHandoffCopiedModal(
            title: scenario.map { L("\($0.tileCaption)待办已复制", ja: "\($0.tileCaption) の手順をコピー済み", en: "\($0.tileCaption) Steps Copied") } ?? L("已打包 \(state.pendingScenarios.count) 项待办", ja: "未完了 \(state.pendingScenarios.count) 項目をまとめました", en: "Bundled \(state.pendingScenarios.count) Pending Item(s)"),
            subtitle: subtitle,
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func handoffProxyToAI(for scenario: ScenarioID) {
        guard let state else { return }
        let prompt = CompanionPromptGenerator.aiProxyAutoConfigPrompt(
            snapshot: state.snapshot,
            focusScenario: scenario,
            appVersion: appVersionString
        )
        let compact = state.buildCompactAIHandoff(for: scenario)
        presentAIHandoffCopiedModal(
            title: L("「让 AI 帮改代理」指令已复制", ja: "プロキシ自動設定プロンプトをコピー済み", en: "AI Proxy Config Prompt Copied"),
            subtitle: L("点选下方任一 AI 发给它即可；它会先备份配置再帮你安全改好。", ja: "下の AI を選んで送ってください。バックアップ取得後に安全に設定を調整します。", en: "Pick any AI below — it will back up your proxy config first before making safe edits."),
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func copyTroubleshootingFallback(for scenario: ScenarioID) {
        guard let state else { return }
        let prompt = CompanionPromptGenerator.aiTroubleshootingPrompt(
            snapshot: state.snapshot,
            focusScenario: scenario,
            appVersion: appVersionString
        )
        let compact = state.buildCompactAIHandoff(for: scenario)
        presentAIHandoffCopiedModal(
            title: L("\(scenario.tileCaption)排障提示词已复制", ja: "\(scenario.tileCaption) の詳細調査プロンプトをコピー済み", en: "\(scenario.tileCaption) Troubleshoot Prompt Copied"),
            subtitle: L("自动检测已通过，若实际使用仍异常，点下方任一 AI 发给它即可深度排查。", ja: "自動診断はパスしていますが、実利用時に問題が出る場合は下の AI へ渡して詳細調査できます。", en: "Automated checks passed. If issues persist, send this prompt to any AI below for deeper diagnosis."),
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func presentAIHandoffCopiedModal(title: String, subtitle: String, prompt: String, compactPrompt: String) {
        guard copyToPasteboard(prompt) else { return }
        let cachedPath = AIHandoffPayloadBuilder.writePromptCache(prompt)
        let desktopApps = AIAssistantCatalog.discoverDesktopTargets()
        let primaryDesktop = Array(desktopApps.prefix(4))
        let overflowDesktop = Array(desktopApps.dropFirst(4))

        let hasDesktop = !primaryDesktop.isEmpty
        let webRowY: CGFloat = hasDesktop ? 148 : 86
        let modalW: CGFloat = 486
        let modalH: CGFloat = hasDesktop ? 284 : 222

        let body = presentPopover(width: modalW, height: modalH)
        body.addText(title, 34, 16, modalW - 68, 25, size: 17, weight: .semibold)
        body.addText(subtitle, 22, 43, modalW - 44, 34, size: 12, secondary: true)

        let statusLine = body.addText(
            L("完整指令已复制到剪贴板，点选下方任意 AI 立即交给它处理。", ja: "全文をクリップボードへコピーしました。下の AI を選ぶとすぐ依頼できます。", en: "Full prompt copied to clipboard — choose an AI below to hand off now."),
            20, webRowY + 60, modalW - 40, 18,
            size: 11.5, secondary: true
        )

        let launch: (ResolvedAITarget) -> Void = { [weak self] target in
            self?.launchAssistant(
                target,
                fullPrompt: prompt,
                compactPrompt: compactPrompt,
                cachedPromptPath: cachedPath,
                statusLine: statusLine
            )
        }

        if hasDesktop {
            body.addText(L("本机已装 AI", ja: "インストール済み AI", en: "Installed AI Apps"), 22, 82, 220, 16, size: 11, weight: .medium, secondary: true, alignment: .left)
            let count = primaryDesktop.count
            let gap: CGFloat = 8
            let rowW: CGFloat = modalW - 44
            let btnW = floor((rowW - gap * CGFloat(count - 1)) / CGFloat(count))
            let startX = (modalW - (btnW * CGFloat(count) + gap * CGFloat(count - 1))) / 2
            for (i, target) in primaryDesktop.enumerated() {
                let icon = target.appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                let btn = LaunchActionButton(
                    target.shortLabel,
                    symbol: icon == nil ? target.symbolName : nil,
                    appIcon: icon,
                    primary: target.id == selectedTargetID
                ) { _ in
                    launch(target)
                }
                btn.font = .systemFont(ofSize: 12, weight: .medium)
                btn.toolTip = target.buttonToolTip
                body.place(btn, startX + (btnW + gap) * CGFloat(i), 102, btnW, 34)
            }
        }

        body.addText(L("网页版与更多 AI", ja: "Web 版・その他の AI", en: "Web & More AI"), 22, webRowY, 240, 16, size: 11, weight: .medium, secondary: true, alignment: .left)
        let featuredWebIDs: [AITargetID] = [.geminiWeb, .deepseekWeb, .chatgptWeb]
        let featuredWeb = featuredWebIDs.compactMap { AIAssistantCatalog.resolveTarget(id: $0) }
        let extraWeb = AIAssistantCatalog.webTargets.filter { !featuredWebIDs.contains($0.id) }

        let webCols = featuredWeb.count + 1
        let webGap: CGFloat = 8
        let webBtnW = floor(((modalW - 44) - webGap * CGFloat(webCols - 1)) / CGFloat(webCols))
        let webStartX = (modalW - (webBtnW * CGFloat(webCols) + webGap * CGFloat(webCols - 1))) / 2

        for (i, target) in featuredWeb.enumerated() {
            let btn = LaunchActionButton(
                target.shortLabel,
                symbol: target.symbolName,
                primary: target.id == selectedTargetID
            ) { _ in
                launch(target)
            }
            btn.font = .systemFont(ofSize: 12, weight: .medium)
            btn.toolTip = target.buttonToolTip
            body.place(btn, webStartX + (webBtnW + webGap) * CGFloat(i), webRowY + 20, webBtnW, 34)
        }

        let moreAIBtn = LaunchActionButton(L("更多 AI ▾", ja: "他の AI ▾", en: "More AI ▾"), symbol: "ellipsis.circle") { [weak self] sender in
            self?.showMoreAITargetsMenu(
                anchor: sender,
                overflowDesktop: overflowDesktop,
                extraWeb: extraWeb,
                onSelect: launch
            )
        }
        moreAIBtn.font = .systemFont(ofSize: 12, weight: .medium)
        moreAIBtn.toolTip = L(
            "Kimi、MiniMax、豆包、腾讯元宝、通义千问、智谱清言、Claude、Grok、Perplexity 以及本机其他 AI 应用",
            ja: "Claude、Grok、Perplexity、Kimi、MiniMax、Qwen および他のローカル AI アプリ",
            en: "Claude, Grok, Perplexity, Kimi, MiniMax, Qwen, Doubao, Yuanbao, ChatGLM, and other installed AI apps"
        )
        body.place(moreAIBtn, webStartX + (webBtnW + webGap) * CGFloat(featuredWeb.count), webRowY + 20, webBtnW, 34)

        let bottomY = webRowY + 86
        body.place(
            LaunchActionButton(L("查看 / 复制全文", ja: "全文表示 / コピー", en: "View / Copy"), symbol: "doc.text") { [weak self] _ in
                self?.showDocument(title: L("AI 代办指令预览", ja: "AI 依頼プロンプトのプレビュー", en: "AI Handoff Prompt Preview"), text: prompt)
            },
            22, bottomY, 138, 32
        )

        let autoPasteBtn = LaunchActionButton(
            isAutoPasteEnabled ? L("自动 ⌘V：开", ja: "自動 ⌘V：ON", en: "Auto ⌘V: On") : L("自动 ⌘V：关", ja: "自動 ⌘V：OFF", en: "Auto ⌘V: Off"),
            symbol: "keyboard"
        ) { [weak self] sender in
            self?.toggleAutoPaste(feedbackLabel: statusLine, button: sender)
        }
        autoPasteBtn.font = .systemFont(ofSize: 12, weight: .medium)
        autoPasteBtn.toolTip = L(
            "开启后，打开不支持协议直传的桌面 AI 时自动粘贴提示词（需授一次辅助功能权限，绝不自动发送）",
            ja: "オンにすると URL 入力非対応のデスクトップ AI を開いた際に自動で ⌘V 貼り付けします（アクセシビリティ権限が必要・自動送信なし）",
            en: "Auto-paste prompt with ⌘V when opening desktop AI apps without URL prefill (requires Accessibility once; never auto-sends)"
        )
        body.place(autoPasteBtn, 168, bottomY, 140, 32)

        let prefTitle: String = {
            guard let resolved = resolveSelectedTarget(desktopApps: desktopApps) else {
                return L("默认打开：仅复制 ▾", ja: "既定：コピーのみ ▾", en: "Default: Copy ▾")
            }
            return L("默认：\(resolved.shortLabel) ▾", ja: "既定：\(resolved.shortLabel) ▾", en: "Default: \(resolved.shortLabel) ▾")
        }()
        let prefBtn = LaunchActionButton(prefTitle, symbol: "bolt.circle") { [weak self] sender in
            guard let self else { return }
            let menu = self.buildPreferredAIMenu { newID in
                if let resolved = self.resolveSelectedTarget(desktopApps: desktopApps), newID != nil {
                    sender.title = L("默认：\(resolved.shortLabel) ▾", ja: "既定：\(resolved.shortLabel) ▾", en: "Default: \(resolved.shortLabel) ▾")
                } else {
                    sender.title = L("默认打开：仅复制 ▾", ja: "既定：コピーのみ ▾", en: "Default: Copy ▾")
                }
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
        }
        prefBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(prefBtn, 316, bottomY, 148, 32)

        if let prefTarget = resolveSelectedTarget(desktopApps: desktopApps) {
            launch(prefTarget)
        }
    }

    private func pickCustomDesktopAI(onPicked: @escaping (ResolvedAITarget) -> Void) {
        let panel = NSOpenPanel()
        panel.title = L("选择本机其他 AI 应用", ja: "他のローカル AI アプリを選択", en: "Choose Another AI App")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: customAIAppPathKey)
        if let target = AIAssistantCatalog.customDesktopTarget(appPath: url.path) {
            onPicked(target)
        }
    }

    private func showMoreAITargetsMenu(
        anchor: NSButton,
        overflowDesktop: [ResolvedAITarget],
        extraWeb: [ResolvedAITarget],
        onSelect: @escaping (ResolvedAITarget) -> Void
    ) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hasExtraDesktop = !overflowDesktop.isEmpty || customDesktopTarget != nil
        if hasExtraDesktop {
            let hdr = NSMenuItem(title: L("本机其他已装 AI", ja: "その他のローカル AI", en: "Other Installed AI Apps"), action: nil, keyEquivalent: "")
            hdr.isEnabled = false
            menu.addItem(hdr)
            var seen = Set<String>()
            for target in overflowDesktop {
                if let p = target.appURL?.resolvingSymlinksInPath().standardizedFileURL.path { seen.insert(p) }
                let item = MenuClosureItem(target.menuTitle) { onSelect(target) }
                if let url = target.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
            if let custom = customDesktopTarget,
               let p = custom.appURL?.resolvingSymlinksInPath().standardizedFileURL.path,
               !seen.contains(p) {
                let item = MenuClosureItem(custom.menuTitle) { onSelect(custom) }
                if let url = custom.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
        }
        menu.addItem(MenuClosureItem(L("选择本机其他 AI 应用…", ja: "他のローカル AI アプリを選択…", en: "Choose Another AI App…")) { [weak self] in
            self?.pickCustomDesktopAI { target in onSelect(target) }
        })
        menu.addItem(.separator())

        let webHdr = NSMenuItem(title: L("更多网页版 AI", ja: "その他の Web 版 AI", en: "More Web AI"), action: nil, keyEquivalent: "")
        webHdr.isEnabled = false
        menu.addItem(webHdr)
        for target in extraWeb {
            menu.addItem(MenuClosureItem(target.menuTitle) { onSelect(target) })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.minY), in: anchor)
    }

    private func buildPreferredAIMenu(onChange: ((AITargetID?) -> Void)?) -> NSMenu {
        let aiSub = NSMenu(title: L("复制后自动打开 AI", ja: "コピー後に自動で開く AI", en: "Auto-Open AI After Copy"))
        aiSub.autoenablesItems = false
        let current = selectedTargetID

        let copyOnly = MenuClosureItem(L("仅复制到剪贴板（弹出选择面板）", ja: "クリップボードにコピーのみ（選択パネルを表示）", en: "Copy to Clipboard Only (Show Picker)")) { [weak self] in
            self?.setSelectedTargetID(nil)
            onChange?(nil)
        }
        copyOnly.state = (current == nil) ? .on : .off
        aiSub.addItem(copyOnly)

        let desktopApps = AIAssistantCatalog.discoverDesktopTargets()
        if !desktopApps.isEmpty || customDesktopTarget != nil {
            aiSub.addItem(.separator())
            let hdr = NSMenuItem(title: L("本机已装 AI", ja: "インストール済み AI", en: "Installed AI Apps"), action: nil, keyEquivalent: "")
            hdr.isEnabled = false
            aiSub.addItem(hdr)
            var seen = Set<String>()
            for target in desktopApps {
                if let p = target.appURL?.resolvingSymlinksInPath().standardizedFileURL.path { seen.insert(p) }
                let item = MenuClosureItem(target.menuTitle) { [weak self] in
                    self?.setSelectedTargetID(target.id)
                    onChange?(target.id)
                }
                if let url = target.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                item.state = (current == target.id) ? .on : .off
                aiSub.addItem(item)
            }
            if let custom = customDesktopTarget,
               let p = custom.appURL?.resolvingSymlinksInPath().standardizedFileURL.path,
               !seen.contains(p) {
                let item = MenuClosureItem(custom.menuTitle) { [weak self] in
                    self?.setSelectedTargetID(.customDesktop)
                    onChange?(.customDesktop)
                }
                if let url = custom.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                item.state = (current == .customDesktop) ? .on : .off
                aiSub.addItem(item)
            }
        }
        aiSub.addItem(MenuClosureItem(L("选择本机其他 AI 应用…", ja: "他のローカル AI アプリを選択…", en: "Choose Another AI App…")) { [weak self] in
            self?.pickCustomDesktopAI { _ in
                self?.setSelectedTargetID(.customDesktop)
                onChange?(.customDesktop)
            }
        })

        aiSub.addItem(.separator())
        let webHdr = NSMenuItem(title: L("网页版 AI", ja: "Web 版 AI", en: "Web AI"), action: nil, keyEquivalent: "")
        webHdr.isEnabled = false
        aiSub.addItem(webHdr)
        for target in AIAssistantCatalog.webTargets {
            let item = MenuClosureItem(target.menuTitle) { [weak self] in
                self?.setSelectedTargetID(target.id)
                onChange?(target.id)
            }
            item.state = (current == target.id) ? .on : .off
            aiSub.addItem(item)
        }
        aiSub.addItem(.separator())
        let autoPasteItem = MenuClosureItem(L("桌面 AI 打开后自动 ⌘V 粘贴（不自动发送）", ja: "デスクトップ AI 起動後に自動で ⌘V（自動送信なし）", en: "Auto-paste with ⌘V in Desktop AI (Never Auto-Send)")) { [weak self] in
            self?.toggleAutoPaste()
        }
        autoPasteItem.state = isAutoPasteEnabled ? .on : .off
        aiSub.addItem(autoPasteItem)
        return aiSub
    }

    // MARK: - Actions & Utilities

    @discardableResult
    private func copyToPasteboard(_ text: String) -> Bool {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            showDocument(title: L("未能自动复制，请手动全选复制", ja: "自動コピーに失敗しました（手動コピーしてください）", en: "Couldn't Auto-Copy — Select All & Copy"), text: text)
            return false
        }
        return true
    }

    func showProxyRules() {
        guard let state else { return }
        let body = presentPopover(width: 568, height: 344)
        body.addText(L("代理规则", ja: "プロキシルール", en: "Proxy Rules"), 18, 14, 196, 24, size: 15.5, weight: .semibold, alignment: .left)
        let summary = body.addText("", 220, 17, 294, 20, size: 12, secondary: true, alignment: .right)

        let pending = state.pendingProxyScenarios
        let features = ScenarioID.launchpadTiles.filter(\.needsProxyRules)
        var scopes: [[ScenarioID]] = []
        let scope = body.place(ClosurePopUpButton(frame: .zero, pullsDown: false), 16, 45, 262, 26)
        scope.setAccessibilityLabel(L("功能", ja: "機能", en: "Feature"))
        if !pending.isEmpty {
            scopes.append(pending)
            scope.addItem(withTitle: L("当前代理待办", ja: "未完了のプロキシ設定", en: "Pending Proxy Steps"))
        }
        scopes.append(contentsOf: features.map { [$0] })
        scope.addItems(withTitles: features.map(\.tileCaption))
        scopes.append(features)
        scope.addItem(withTitle: L("全部规则", ja: "すべてのルール", en: "All Rules"))
        let defaultScopeIndex: Int = {
            if !pending.isEmpty { return 0 }
            if !state.snapshot.isAppleSilicon,
               let firstIntelIdx = features.firstIndex(where: { $0 != .appleIntelligence && $0 != .chatgptExtension }) {
                return firstIntelIdx
            }
            return 0
        }()
        scope.selectItem(at: defaultScopeIndex)

        let clients = ProxyClientKind.allCases
        let format = body.place(ClosurePopUpButton(frame: .zero, pullsDown: false), 288, 45, 264, 26)
        format.setAccessibilityLabel(L("客户端格式", ja: "クライアント形式", en: "Client Format"))
        format.addItems(withTitles: clients.map(\.shortName))
        format.selectItem(at: clients.firstIndex(of: state.snapshot.detectedProxyClient ?? .clashYAML) ?? 0)

        let scroll = body.place(NSScrollView(), 16, 81, 536, 203)
        let code = makeDocumentTextView(in: scroll)
        let hint = body.addText(
            L("请把 PROXY 换成你的海外策略组名，保留 DIRECT。", ja: "PROXY は実際の海外グループ名に変更し、DIRECT は維持。", en: "Replace PROXY with your group name; keep DIRECT."),
            18, 305, 368, 20, size: 12, secondary: true, alignment: .left
        )
        let copyTitle = L("仅复制规则", ja: "ルールのみコピー", en: "Copy Rules Only")
        let copy = body.place(LaunchActionButton(copyTitle, symbol: "doc.on.doc", primary: true) { [weak self] sender in
            guard !code.string.isEmpty, self?.copyToPasteboard(code.string) == true else { return }
            sender.title = L("已复制", ja: "コピー済み", en: "Copied")
        }, 396, 296, 156, 34)

        let update: (Int) -> Void = { [weak scope, weak format] _ in
            guard let scope, let format else { return }
            let clientIdx = format.indexOfSelectedItem
            let scopeIdx = scope.indexOfSelectedItem
            guard clients.indices.contains(clientIdx), scopes.indices.contains(scopeIdx) else { return }
            let client = clients[clientIdx]
            let selected = scopes[scopeIdx]
            let preview = ProxyRuleGenerator.preview(client: client, scenarios: selected)
            let isEmpty = preview.text.isEmpty
            code.string = preview.text
            code.scrollRangeToVisible(NSRange(location: 0, length: 0))
            scroll.isHidden = isEmpty
            hint.isHidden = isEmpty
            format.toolTip = client.whereToUseHint
            scope.toolTip = selected.map(\.tileCaption).joined(separator: " · ")
            if isEmpty {
                summary.stringValue = ""
            } else if preview.processCount > 0 {
                summary.stringValue = L(
                    "\(preview.domainCount) 条规则 · \(preview.processCount) 条进程",
                    ja: "ルール \(preview.domainCount) 件 · プロセス \(preview.processCount) 件",
                    en: "\(preview.domainCount) rules · \(preview.processCount) processes"
                )
            } else {
                summary.stringValue = L(
                    "\(preview.domainCount) 条规则",
                    ja: "ルール \(preview.domainCount) 件",
                    en: "\(preview.domainCount) rules"
                )
            }
            copy.isEnabled = !isEmpty
            copy.title = copyTitle
        }
        scope.onSelectionChange = update
        format.onSelectionChange = update
        update(0)
    }

    private func makeDocumentTextView(in scroll: NSScrollView) -> NSTextView {
        scroll.hasVerticalScroller = true
        let tv = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        tv.textContainerInset = NSSize(width: 8, height: 8)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        return tv
    }

    private func showDocument(title: String, text: String) {
        let body = presentPopover(width: 520, height: 306)
        body.addText(title, 36, 14, 448, 24, size: 15.5, weight: .semibold)
        let scroll = body.place(NSScrollView(), 16, 48, 488, 198)
        makeDocumentTextView(in: scroll).string = text
        body.place(LaunchActionButton(L("一键复制", ja: "コピー", en: "Copy All"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
            if self?.copyToPasteboard(text) == true { sender.title = L("已复制", ja: "コピー済み", en: "Copied") }
        }, 197, 258, 126, 34)
    }

    private func starBadgeAppearance(for context: StarPromptContext) -> (text: String, tint: NSColor) {
        switch context {
        case .manualSupport:
            let tint: NSColor
            switch gitHubStatus {
            case .checking: tint = .secondaryLabelColor
            case .reachable: tint = .systemGreen
            case .unreachable: tint = .systemOrange
            }
            return (gitHubStatus.badgeText(cachedStars: cachedGitHubStars), tint)
        case .aiUnlocked, .allUnlocked:
            if let stars = cachedGitHubStars, stars > 0 {
                return ("GitHub · yushu-ing/MacOverseas · \(stars) Stars", .systemOrange)
            }
            return ("GitHub · yushu-ing/MacOverseas", .systemOrange)
        }
    }

    private func updateStarRepoBadgeUI() {
        guard let badge = starRepoBadge, let ctx = activeStarContext else { return }
        let (text, tint) = starBadgeAppearance(for: ctx)
        badge.setLoading(gitHubStatus == .checking && ctx == .manualSupport)
        badge.update(text: text, tint: tint, width: 200...(starBadgeModalWidth - 40), centered: true)
    }

    private func probeGitHubConnectivity(force: Bool = false) {
        if !force {
            if case .reachable = gitHubStatus, cachedGitHubStars != nil { return }
        }
        gitHubProbeToken += 1
        let token = gitHubProbeToken
        gitHubStatus = .checking
        updateStarRepoBadgeUI()

        guard let apiURL = URL(string: LocalSystemInspector.projectStarAPIURL) else { return }
        var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
        let started = CFAbsoluteTimeGetCurrent()

        URLSession.shared.dataTask(with: req) { [weak self] data, response, err in
            let ms = max(1, Int((CFAbsoluteTimeGetCurrent() - started) * 1000))
            if let http = response as? HTTPURLResponse, (200...499).contains(http.statusCode) {
                let stars: Int? = {
                    guard http.statusCode == 200, let data,
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                    return json["stargazers_count"] as? Int
                }()
                DispatchQueue.main.async {
                    guard let self, token == self.gitHubProbeToken else { return }
                    if let stars { self.cachedGitHubStars = stars }
                    self.gitHubStatus = .reachable(latencyMs: ms, stars: stars ?? self.cachedGitHubStars)
                    self.updateStarRepoBadgeUI()
                }
                return
            }

            // Fallback: HEAD github.com repo page (handles api.github.com blocks/timeouts separately)
            guard let webURL = URL(string: LocalSystemInspector.projectHomeURL) else { return }
            var headReq = URLRequest(url: webURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
            headReq.httpMethod = "HEAD"
            headReq.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
            let headStart = CFAbsoluteTimeGetCurrent()
            URLSession.shared.dataTask(with: headReq) { [weak self] _, webResp, webErr in
                let headMs = max(1, Int((CFAbsoluteTimeGetCurrent() - headStart) * 1000))
                DispatchQueue.main.async {
                    guard let self, token == self.gitHubProbeToken else { return }
                    if let http = webResp as? HTTPURLResponse, (200...499).contains(http.statusCode) {
                        self.gitHubStatus = .reachable(latencyMs: headMs, stars: self.cachedGitHubStars)
                    } else {
                        let reason = webErr?.localizedDescription ?? err?.localizedDescription ?? L("连接超时", ja: "接続タイムアウト", en: "Timed out")
                        self.gitHubStatus = .unreachable(detail: reason)
                    }
                    self.updateStarRepoBadgeUI()
                }
            }.resume()
        }.resume()
    }

    private func openGitHubStarPage(
        urlString: String = LocalSystemInspector.projectHomeURL,
        hudMessage: String? = nil
    ) {
        let resolvedHud = hudMessage ?? L(
            "已打开 GitHub 项目页，点一下右上角 Star 即可支持作者",
            ja: "GitHub ページを開きました。右上の Star を押して応援していただけます",
            en: "Opened GitHub repo — click Star in the top-right to support us"
        )
        defaults.set(true, forKey: hasStarredKey)
        starButton.updateAppearance(title: starButtonTitle, symbol: "star.fill", symbolTint: .systemOrange)
        openExternalURL(urlString)
        dismissOverlay()
        FloatingPasteHUD.shared.show(
            message: resolvedHud,
            symbol: "star.fill",
            tint: .systemOrange
        )
    }

    private func showProxyCleanlinessModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let report = state.cleanlinessReport
        let modalW: CGFloat = 486
        let modalH: CGFloat = 356
        let body = presentPopover(width: modalW, height: modalH)

        let tint = cleanlinessTint(for: report.grade)
        let emblem = NSImageView()
        emblem.image = NSImage(systemSymbolName: report.grade.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 30, weight: .semibold))
        emblem.contentTintColor = tint
        body.place(emblem, 20, 14, 40, 40)

        body.addText(L("网络纯净度 · \(report.headline)", ja: "ネットワーク清浄度 · \(report.headline)", en: "Network Cleanliness · \(report.headline)"), 68, 13, 366, 24, size: 16.5, weight: .bold, alignment: .left)
        let subField = body.addText(report.subtitle, 68, 39, 396, 18, size: 11.5, secondary: true, alignment: .left)
        subField.lineBreakMode = .byTruncatingTail
        subField.maximumNumberOfLines = 1

        let metrics = Array(report.metrics.prefix(6))
        let colGap: CGFloat = 10
        let rowGap: CGFloat = 7
        let cellW: CGFloat = (modalW - 40 - colGap) / 2
        let cellH: CGFloat = 42
        for (idx, metric) in metrics.enumerated() {
            let col = idx % 2
            let row = idx / 2
            let cell = CleanlinessMetricTileView(metric: metric)
            body.place(cell, 20 + CGFloat(col) * (cellW + colGap), 66 + CGFloat(row) * (cellH + rowGap), cellW, cellH)
        }

        // Compact 1-row Apple Model CDN (updates.cdn-apple.com) strip
        let cdn = state.snapshot.probes.appleCDN
        let spd = state.snapshot.appleCDNSpeedup
        let cdnStripText: String
        let cdnStripStatus: CheckItemStatus
        let cdnActionTitle: String
        let cdnAction: (NSButton) -> Void
        if spd.hostsSpeedupActive {
            cdnStripText = L("Apple 模型下载：临时加速中（\(cdn.status.shortText)）", ja: "Apple モデル CDN：一時高速化中（\(cdn.status.shortText)）", en: "Apple Model CDN: Speedup On (\(cdn.status.shortText))")
            cdnStripStatus = .info
            cdnActionTitle = L("管理 / 还原", ja: "管理 / 復元", en: "Manage")
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        } else if cdn.status.isSlowProxied {
            cdnStripText = L("Apple 模型下载：\(cdn.status.shortText)（易卡 13%）", ja: "Apple モデル CDN：\(cdn.status.shortText)（13%停止注意）", en: "Apple Model CDN: \(cdn.status.shortText) (13% risk)")
            cdnStripStatus = .warning
            cdnActionTitle = L("提速 / 规则", ja: "高速化 / ルール", en: "Speed Up")
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        } else if cdn.status.isFast {
            cdnStripText = L("Apple 模型下载：\(cdn.status.shortText)", ja: "Apple モデル CDN：\(cdn.status.shortText)", en: "Apple Model CDN: \(cdn.status.shortText)")
            cdnStripStatus = .pass
            cdnActionTitle = L("复制直连规则", ja: "直結ルールコピー", en: "Copy Rule")
            cdnAction = { [weak self] sender in
                guard let self else { return }
                if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                    sender.title = L("已复制规则", ja: "コピー済み", en: "Copied")
                    FloatingPasteHUD.shared.show(message: L("已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 直连规则", ja: "DOMAIN-SUFFIX,cdn-apple.com,DIRECT ルールをコピーしました", en: "Copied DOMAIN-SUFFIX,cdn-apple.com,DIRECT rule"), symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                }
            }
        } else {
            cdnStripText = L("Apple 模型下载：\(cdn.status.shortText)", ja: "Apple モデル CDN：\(cdn.status.shortText)", en: "Apple Model CDN: \(cdn.status.shortText)")
            cdnStripStatus = .fail
            cdnActionTitle = L("提速 / 规则", ja: "高速化 / ルール", en: "Speed Up")
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        }
        let cdnStrip = AppleCDNStatusStripView(
            text: cdnStripText,
            status: cdnStripStatus,
            actionTitle: cdnActionTitle,
            onAction: cdnAction
        )
        body.place(cdnStrip, 20, 214, modalW - 40, 34)

        let adviceField = body.addText(report.advice, 22, 254, modalW - 44, 44, size: 11.5, secondary: true, alignment: .left)
        adviceField.maximumNumberOfLines = 3

        let btnY: CGFloat = 308
        let btnW: CGFloat = 144
        body.place(
            LaunchActionButton(L("重新测速体检", ja: "再計測・診断", en: "Recheck"), symbol: "arrow.clockwise", primary: true) { [weak self] _ in
                self?.refreshAll(openCleanliness: true)
            },
            20, btnY, btnW, 34
        )
        body.place(
            LaunchActionButton(L("复制脱敏报告", ja: "レポートコピー", en: "Copy Report"), symbol: "doc.on.doc") { [weak self] sender in
                guard let self else { return }
                if self.copyToPasteboard(state.sanitizedCleanlinessReport) {
                    sender.title = L("已复制报告", ja: "コピー済み", en: "Copied")
                    FloatingPasteHUD.shared.show(
                        message: L("已复制网络纯净度脱敏报告（不含完整 IP 与订阅链接）", ja: "匿名化レポートをコピーしました（実IP・購読URLなし）", en: "Copied redacted network cleanliness report (no full IP or subscription URLs)"),
                        symbol: "checkmark.shield.fill",
                        tint: .systemGreen
                    )
                }
            },
            171, btnY, btnW, 34
        )
        body.place(
            LaunchActionButton(L("让 AI 帮优化", ja: "AI に最適化を依頼", en: "Fix with AI"), symbol: "sparkles") { [weak self] _ in
                self?.handoffCleanlinessToAI()
            },
            322, btnY, btnW, 34
        )
    }

    private func handoffCleanlinessToAI() {
        guard let state else { return }
        let prompt = state.cleanlinessAIPrompt
        let compact = state.sanitizedCleanlinessReport
        presentAIHandoffCopiedModal(
            title: L("网络优化指令已复制", ja: "ネットワーク最適化プロンプトをコピー済み", en: "Network Optimization Prompt Copied"),
            subtitle: L("点选下方任一 AI，它会基于你的脱敏网络体检帮你排查分流或给出线路建议。", ja: "下の AI を選んで送ると、匿名化診断をもとに振り分けやノード選びを助言します。", en: "Pick any AI below to review routing rules or node suggestions based on your redacted report."),
            prompt: prompt,
            compactPrompt: compact
        )
    }

    func showStarSupportModal(context: StarPromptContext = .manualSupport) {
        guard !busyOperation else { NSSound.beep(); return }
        let modalW: CGFloat = 456
        let modalH: CGFloat = 334
        let body = presentPopover(width: modalW, height: modalH)
        activeStarContext = context
        starBadgeModalWidth = modalW

        let glyph: String
        let tint: NSColor
        let titleText: String
        let descText: String
        let primaryLabel: String
        let hudText: String

        switch context {
        case .aiUnlocked:
            glyph = "sparkles"
            tint = .systemGreen
            titleText = L("恭喜！Apple 智能（Siri AI）已完美解锁", ja: "おめでとうございます！Apple Intelligence が利用可能です", en: "Apple Intelligence Unlocked!")
            descText = L(
                "Apple 智能的全部检测项都已通过，快去体验写作工具、图乐园与新版 Siri 吧。本项目坚持免费开源、用爱发电，点一颗 Star 就是给我们持续维护更新免费黑科技软件最大的动力。",
                ja: "Apple Intelligence のすべてのチェックをクリアしました。作文ツールや Image Playground、新版 Siri をお楽しみください。無料オープンソース開発の励みに GitHub の Star をいただけると嬉しいです。",
                en: "All Apple Intelligence checks passed — enjoy Writing Tools, Image Playground, and the new Siri. MacOverseas is free & open source; a GitHub Star keeps us building!"
            )
            primaryLabel = L("前往 GitHub 点 Star 支持作者", ja: "GitHub で Star を押して応援する", en: "Star on GitHub to Support Us")
            hudText = L("已打开 GitHub 项目页，点一下右上角 Star 为我们用爱发电加把劲", ja: "GitHub ページを開きました。右上の Star で応援ありがとうございます", en: "Opened GitHub repo — click Star in the top-right to support us!")
        case .allUnlocked:
            glyph = "checkmark.seal.fill"
            tint = .systemOrange
            titleText = L("大满贯！本机全部外区功能已解锁", ja: "コンプリート！すべての海外機能が利用可能です", en: "All Overseas Features Unlocked!")
            descText = L(
                "Apple 智能、ChatGPT 扩展、Apple News、国际版地图、聚焦与天气等核心外区生态已全部就绪。软件全程免费开源、用爱发电，去 GitHub 点一颗 Star，给我们持续打磨免费黑科技软件增加动力。",
                ja: "Apple Intelligence、ChatGPT 拡張、Apple News、海外版マップ、Spotlight・天気など主要な海外機能がすべて準備完了です。完全無料・オープンソースで継続開発していますので、GitHub で Star を押して応援していただけると嬉しいです。",
                en: "Apple Intelligence, ChatGPT extension, Apple News, International Maps, Spotlight & Weather are all ready. MacOverseas is free & open source — star on GitHub to support us!"
            )
            primaryLabel = L("前往 GitHub 点 Star 支持作者", ja: "GitHub で Star を押して応援する", en: "Star on GitHub to Support Us")
            hudText = L("已打开 GitHub 项目页，感谢你的 Star 支持，我们会持续免费更新", ja: "GitHub ページを開きました。Star でのご支援ありがとうございます！", en: "Opened GitHub repo — thanks for starring and supporting free updates!")
        case .manualSupport:
            glyph = "star.fill"
            tint = .systemOrange
            titleText = L("给作者加个 Star · 用爱发电持续更新", ja: "GitHub で Star 応援 · 無料オープンソース開発", en: "Star on GitHub · Free & Open Source")
            descText = L(
                "Mac解锁助手完全免费开源、用爱发电。能顺畅打开 GitHub 也意味着满足外区功能的基础网络门槛——如果它帮到了你，点一颗 Star 就是给我们持续更新免费黑科技软件最大的动力。",
                ja: "MacOverseas は完全無料・オープンソースで開発・保守しています。お役に立ちましたら、GitHub で Star を押して今後のアップデートを応援していただけると嬉しいです。",
                en: "MacOverseas is 100% free and open source. If it helped unlock your Mac's overseas features, giving it a Star on GitHub is the best way to support ongoing updates."
            )
            primaryLabel = L("前往 GitHub 给作者点 Star", ja: "GitHub ページを開いて Star を押す", en: "Open GitHub & Star Repo")
            hudText = L("已打开 GitHub 项目页，点一下右上角 Star 即可支持作者", ja: "GitHub ページを開きました。右上の Star を押して応援していただけます", en: "Opened GitHub repo — click Star in the top-right to support us")
        }

        let img = NSImageView()
        img.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
        img.contentTintColor = tint
        body.place(img, ((modalW - 44) / 2).rounded(), 14, 44, 42)
        body.addText(titleText, 22, 58, modalW - 44, 24, size: 16.5, weight: .semibold)

        let (badgeText, badgeTint) = starBadgeAppearance(for: context)
        let badge = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 11)
        let badgeW = max(200, min(modalW - 40, badge.fittingSize.width + 12))
        body.place(badge, ((modalW - badgeW) / 2).rounded(), 90, badgeW, 22)
        starRepoBadge = badge
        updateStarRepoBadgeUI()

        let descH: CGFloat = 62
        body.addText(descText, 26, 118, modalW - 52, descH, size: 12, secondary: true)

        let primaryY: CGFloat = 186
        body.place(
            LaunchActionButton(primaryLabel, symbol: "star.fill", primary: true) { [weak self] _ in
                self?.openGitHubStarPage(hudMessage: hudText)
            },
            24, primaryY, modalW - 48, 36
        )

        let secondaryY = primaryY + 44
        let halfW = floor((modalW - 48 - 10) / 2)
        switch context {
        case .aiUnlocked, .allUnlocked:
            let copyBtn = LaunchActionButton(L("复制仓库链接", ja: "リポジトリ URL コピー", en: "Copy Repo Link"), symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectHomeURL) == true {
                    sender.title = L("已复制链接", ja: "コピー済み", en: "Link Copied")
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 24, secondaryY, halfW, 30)

            let laterTitle = (context == .allUnlocked) ? L("已就绪，先用起来", ja: "準備完了・使い始める", en: "All Set, Start Using") : L("下次再说", ja: "あとで", en: "Maybe Later")
            let laterBtn = LaunchActionButton(laterTitle) { [weak self] _ in
                self?.dismissOverlay()
            }
            laterBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(laterBtn, 24 + halfW + 10, secondaryY, halfW, 30)

        case .manualSupport:
            let copyBtn = LaunchActionButton(L("复制仓库链接", ja: "リポジトリ URL コピー", en: "Copy Repo Link"), symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectHomeURL) == true {
                    sender.title = L("已复制链接", ja: "コピー済み", en: "Link Copied")
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 24, secondaryY, halfW, 30)

            let macGPSStarBtn = LaunchActionButton(L("顺手给 MacGPS 点 Star", ja: "MacGPS にも Star", en: "Also Star MacGPS"), symbol: "location.fill") { [weak self] _ in
                self?.openGitHubStarPage(urlString: LocalSystemInspector.macGPSHomeURL)
            }
            macGPSStarBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(macGPSStarBtn, 24 + halfW + 10, secondaryY, halfW, 30)
        }

        let ideaSep = NSView()
        ideaSep.wantsLayer = true
        ideaSep.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
        body.place(ideaSep, 24, secondaryY + 39, modalW - 48, 0.5)

        let ideaRow = AboutLinkRowButton(
            title: L("有其他想做的软件？提交想法", ja: "作ってほしいアプリを提案", en: "Have another app idea? Pitch us"),
            meta: "\(LocalSystemInspector.ideaSubmissionEmail) ↗",
            symbol: "lightbulb.max.fill",
            symbolTint: .systemPurple,
            highlighted: true,
            accentTint: .systemPurple,
            toolTip: L(
                "有其他想做的软件或定制需求？推荐发邮件至 \(LocalSystemInspector.ideaSubmissionEmail)",
                ja: "作ってほしいアプリや開発アイデアがあれば \(LocalSystemInspector.ideaSubmissionEmail) までメールでご提案ください",
                en: "Have another software idea or request? Email us at \(LocalSystemInspector.ideaSubmissionEmail)"
            )
        ) { [weak self] _ in
            self?.showIdeaSubmissionModal(returnToStarContext: context)
        }
        body.place(ideaRow, 24, secondaryY + 47, modalW - 48, 38)

        #if !LAUNCHPAD_TEST
        probeGitHubConnectivity()
        #endif
    }

    private func showMacGPSModal() {
        guard !busyOperation else { NSSound.beep(); return }
        let modalW: CGFloat = 446
        let modalH: CGFloat = 266
        let body = presentPopover(width: modalW, height: modalH)
        let installed = state?.snapshot.macGPS ?? LocalSystemInspector.findMacGPSInstallInfo()

        let iconView = NSImageView()
        if let info = installed, FileManager.default.fileExists(atPath: info.path) {
            iconView.image = NSWorkspace.shared.icon(forFile: info.path)
            iconView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            iconView.image = NSImage(systemSymbolName: "location.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .medium))
            iconView.contentTintColor = .systemBlue
        }
        body.place(iconView, ((modalW - 46) / 2).rounded(), 14, 46, 46)
        body.addText(L("MacGPS · Mac 定位修改", ja: "MacGPS · Mac 位置情報ツール", en: "MacGPS · Mac Location Spoofer"), 22, 64, modalW - 44, 24, size: 17, weight: .semibold)

        let badgeText = installed.map { L("本机已安装 · \($0.displayLabel)", ja: "この Mac に\($0.displayLabel)", en: "Installed · \($0.displayLabel)") } ?? L("免费开源配套项目 · chuupiAye/macgps", ja: "無料オープンソース連携アプリ · chuupiAye/macgps", en: "Free Open-Source Companion · chuupiAye/macgps")
        let badgeTint: NSColor = installed != nil ? .systemGreen : .systemBlue
        let badge = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 11)
        let badgeW = max(190, min(modalW - 40, badge.fittingSize.width + 12))
        body.place(badge, ((modalW - badgeW) / 2).rounded(), 94, badgeW, 22)

        body.addText(
            L(
                "自由在地图选点修改 Mac 系统定位，内置精准大陆与港澳台边界纠偏，支持解析高德 / Apple / Google 分享链接，并与本软件共用同一份安全还原备份。",
                ja: "地図上で自由に地点を選んで Mac の位置情報を変更できます。中国本土・香港/マカオ/台湾の GCJ-02 補正や共有リンク解析に対応し、本アプリと同じ安全バックアップを共有します。",
                en: "Pick any location on a map with built-in GCJ-02 correction for China/HK/Macau/Taiwan, Amap/Apple/Google link parsing, and shared safe backups with MacOverseas."
            ),
            26, 122, modalW - 52, 52,
            size: 12, secondary: true
        )

        if installed != nil {
            body.place(
                LaunchActionButton(L("打开 MacGPS 自由选点", ja: "MacGPS を開いて地図で選択", en: "Open MacGPS"), symbol: "location.fill", primary: true) { [weak self] _ in
                    self?.dismissOverlay()
                    self?.openExternalMacGPS()
                },
                24, 180, modalW - 48, 36
            )
        } else {
            body.place(
                LaunchActionButton(L("前往 GitHub 下载 MacGPS", ja: "GitHub で MacGPS をダウンロード", en: "Download MacGPS on GitHub"), symbol: "arrow.down.circle.fill", primary: true) { [weak self] _ in
                    self?.dismissOverlay()
                    self?.openExternalURL(LocalSystemInspector.macGPSReleaseURL)
                },
                24, 180, modalW - 48, 36
            )
        }

        let halfW = floor((modalW - 48 - 10) / 2)
        if installed != nil {
            let starGPSBtn = LaunchActionButton(L("给 MacGPS 点 Star", ja: "MacGPS に Star", en: "Star MacGPS"), symbol: "star.fill") { [weak self] _ in
                self?.openGitHubStarPage(
                    urlString: LocalSystemInspector.macGPSHomeURL,
                    hudMessage: L("已打开 MacGPS 项目页，点一下右上角 Star 即可支持作者", ja: "MacGPS の GitHub ページを開きました。右上の Star で応援できます", en: "Opened MacGPS repo — click Star in the top-right to support the author")
                )
            }
            starGPSBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(starGPSBtn, 24, 224, halfW, 30)
        } else {
            let builtInBtn = LaunchActionButton(L("先用内置一键切美区定位", ja: "内蔵エンジンで米国設定", en: "Use Built-In US"), symbol: "wand.and.stars") { [weak self] _ in
                self?.confirmAndApplyBuiltInLocation(preset: .applePark, switchRegionToUS: false)
            }
            builtInBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(builtInBtn, 24, 224, halfW, 30)
        }

        let copyBtn = LaunchActionButton(L("复制 MacGPS 链接", ja: "MacGPS URL コピー", en: "Copy MacGPS Link"), symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.macGPSHomeURL) == true {
                sender.title = L("已复制链接", ja: "コピー済み", en: "Link Copied")
            }
        }
        copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(copyBtn, 24 + halfW + 10, 224, halfW, 30)
    }

    func showFeedbackModal() {
        guard !busyOperation else { NSSound.beep(); return }
        let modalW: CGFloat = 556
        let modalH: CGFloat = 368
        let body = presentPopover(width: modalW, height: modalH)

        body.addText(L("问题反馈与交流", ja: "不具合報告・お問い合わせ", en: "Support & Feedback"), 22, 14, 460, 24, size: 17, weight: .bold, alignment: .left)
        body.addText(
            L("遇到 Bug、检测误报或有功能建议？建议按以下推荐顺序反馈", ja: "不具合・誤検知・機能要望は以下の優先順でご連絡ください", en: "Found a bug, false positive, or have a suggestion? Reach out in the preferred order below"),
            22, 39, 480, 16,
            size: 11.5, secondary: true, alignment: .left
        )

        // 1. Primary recommended channel: GitHub Issue
        let ghCard = FeedbackCardView(cornerRadius: 14, tone: .accent)
        body.place(ghCard, 20, 62, 516, 94)

        ghCard.place(GlassBadgePill(text: L("1 · 首选推荐", ja: "1 · 最優先", en: "1 · Best"), tint: .controlAccentColor, fontSize: 10), 12, 10, 76, 20)
        ghCard.addText(L("前往 GitHub 提交 Issue", ja: "GitHub で Issue を投稿", en: "Open a GitHub Issue"), 96, 10, 232, 20, size: 13.5, weight: .semibold, alignment: .left)
        ghCard.addText("yushu-ing/MacOverseas", 340, 12, 164, 16, size: 11, secondary: true, alignment: .right)
        ghCard.addText(
            L(
                "最便于追踪复现步骤与版本修复；建议先点右侧复制脱敏体检报告一并粘贴。",
                ja: "再現手順の追跡に最適です。右のボタンで匿名化レポートを添付してください。",
                en: "Best for bug tracking and fixes — copy a redacted diagnostic report on the right first."
            ),
            12, 34, 492, 16,
            size: 11.5, secondary: true, alignment: .left
        )

        let issueBtn = LaunchActionButton(L("前往 GitHub 提交 Issue", ja: "GitHub で Issue を投稿", en: "Open GitHub Issue"), symbol: "arrow.up.right.square", primary: true) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.projectNewIssueURL)
            FloatingPasteHUD.shared.show(
                message: L("已打开 GitHub Issue 页面，感谢反馈与支持", ja: "GitHub Issue ページを開きました。フィードバックありがとうございます", en: "Opened GitHub Issues — thanks for your feedback!"),
                symbol: "exclamationmark.bubble.fill",
                tint: .controlAccentColor
            )
        }
        issueBtn.font = .systemFont(ofSize: 12, weight: .medium)
        ghCard.place(issueBtn, 12, 56, 250, 29)

        if let report = state?.sanitizedReport {
            let copyReportBtn = LaunchActionButton(L("复制脱敏体检报告", ja: "匿名化レポートをコピー", en: "Copy Redacted Report"), symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(report) == true {
                    sender.title = L("已复制脱敏报告", ja: "レポートをコピー済み", en: "Report Copied")
                    FloatingPasteHUD.shared.show(
                        message: L("已复制脱敏体检报告（不含 IP 与坐标），提交 Issue 时直接粘贴即可", ja: "匿名化レポートをコピーしました（IP・座標なし）。Issue へそのまま貼り付けできます", en: "Copied redacted report (no IP or coordinates) — paste directly into your GitHub Issue"),
                        symbol: "checkmark.shield.fill",
                        tint: .systemGreen
                    )
                }
            }
            copyReportBtn.font = .systemFont(ofSize: 12, weight: .medium)
            ghCard.place(copyReportBtn, 272, 56, 232, 29)
        } else {
            let copyIssueURLBtn = LaunchActionButton(L("复制 GitHub Issue 链接", ja: "Issue URL をコピー", en: "Copy Issue Link"), symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectNewIssueURL) == true {
                    sender.title = L("已复制链接", ja: "コピー済み", en: "Link Copied")
                }
            }
            copyIssueURLBtn.font = .systemFont(ofSize: 12, weight: .medium)
            ghCard.place(copyIssueURLBtn, 272, 56, 232, 29)
        }

        let isGlobalFeedback = AppLanguageManager.current != .zhHans
        let qrRowY: CGFloat = isGlobalFeedback ? 214 : 166
        let xStripY: CGFloat = isGlobalFeedback ? 166 : 314

        // QQ Channel QR (小宇黑科技 / XiaoyuBoi001)
        let qqCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(qqCard, 20, qrRowY, 252, 138)

        let qqQRImage = FeedbackAssetLoader.qrImage(named: "qr-qq-channel", ext: "png")
        let openQQZoom: () -> Void = { [weak self] in
            self?.showFeedbackQRZoomModal(
                title: L("QQ 频道 · \(LocalSystemInspector.feedbackQQChannelName)", ja: "QQ チャンネル · \(LocalSystemInspector.feedbackQQChannelName)", en: "QQ Channel · \(LocalSystemInspector.feedbackQQChannelName)"),
                subtitle: L("微信或 QQ 扫一扫加入频道反馈（频道号：\(LocalSystemInspector.feedbackQQChannelID)）", ja: "QQ / WeChat でスキャンして参加（ID：\(LocalSystemInspector.feedbackQQChannelID)）", en: "Scan with QQ or WeChat to join (ID: \(LocalSystemInspector.feedbackQQChannelID))"),
                image: qqQRImage,
                copyLabel: L("复制频道号", ja: "ID をコピー", en: "Copy ID"),
                copyValue: LocalSystemInspector.feedbackQQChannelID
            )
        }
        qqCard.place(FeedbackQRButton(image: qqQRImage, accessibilityLabel: L("放大 QQ 频道二维码", ja: "QQ チャンネル QR を拡大", en: "Zoom QQ Channel QR Code"), action: openQQZoom), 10, 12, 114, 114)
        qqCard.place(GlassBadgePill(text: L("2 · 推荐", ja: "3 · QQ", en: "3 · QQ"), tint: .systemBlue, fontSize: 9.5), 134, 12, 56, 18)
        qqCard.addText(L("QQ 频道反馈", ja: "QQ チャンネル", en: "QQ Channel"), 134, 35, 108, 18, size: 13, weight: .semibold, alignment: .left)
        qqCard.addText(LocalSystemInspector.feedbackQQChannelName, 134, 55, 108, 16, size: 11.5, weight: .medium, secondary: true, alignment: .left)
        qqCard.addText(L("频道号 \(LocalSystemInspector.feedbackQQChannelID)", ja: "ID \(LocalSystemInspector.feedbackQQChannelID)", en: "ID \(LocalSystemInspector.feedbackQQChannelID)"), 134, 72, 108, 16, size: 10.5, secondary: true, alignment: .left)
        let copyQQBtn = LaunchActionButton(L("复制频道号", ja: "ID をコピー", en: "Copy ID"), symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.feedbackQQChannelID) == true {
                sender.title = L("已复制频道号", ja: "ID コピー済み", en: "ID Copied")
                FloatingPasteHUD.shared.show(
                    message: L("已复制 QQ 频道号：\(LocalSystemInspector.feedbackQQChannelID)", ja: "QQ チャンネル ID をコピーしました：\(LocalSystemInspector.feedbackQQChannelID)", en: "Copied QQ Channel ID: \(LocalSystemInspector.feedbackQQChannelID)"),
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemBlue
                )
            }
        }
        copyQQBtn.font = .systemFont(ofSize: 11, weight: .medium)
        qqCard.place(copyQQBtn, 134, 98, 106, 26)

        // WeChat Official Account QR
        let wechatCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(wechatCard, 284, qrRowY, 252, 138)

        let wechatQRImage = FeedbackAssetLoader.qrImage(named: "qr-wechat-mp", ext: "jpg")
        let openWeChatZoom: () -> Void = { [weak self] in
            self?.showFeedbackQRZoomModal(
                title: L("微信公众号反馈", ja: "WeChat 公式アカウント", en: "WeChat Official Account"),
                subtitle: L("微信扫一扫关注公众号，直接在后台发消息留言反馈问题", ja: "WeChat でスキャンしてフォロー・メッセージ送信できます", en: "Scan with WeChat to follow and send feedback via direct message"),
                image: wechatQRImage,
                copyLabel: nil,
                copyValue: nil
            )
        }
        wechatCard.place(FeedbackQRButton(image: wechatQRImage, accessibilityLabel: L("放大微信公众号二维码", ja: "WeChat 公式 QR を拡大", en: "Zoom WeChat Official Account QR Code"), action: openWeChatZoom), 10, 12, 114, 114)
        wechatCard.place(GlassBadgePill(text: L("3 · 公众号", ja: "4 · WeChat", en: "4 · WeChat"), tint: .systemGreen, fontSize: 9.5), 134, 12, 72, 18)
        wechatCard.addText(L("微信公众号", ja: "WeChat 公式", en: "WeChat MP"), 134, 35, 108, 18, size: 13, weight: .semibold, alignment: .left)
        wechatCard.addText(L("微信扫码关注\n发消息留言反馈", ja: "WeChat でスキャン\nメッセージで相談", en: "Scan in WeChat\nSend a message"), 134, 55, 108, 34, size: 10.5, secondary: true, alignment: .left)
        let zoomWeChatBtn = LaunchActionButton(L("放大二维码", ja: "QR を拡大", en: "Zoom QR"), symbol: "plus.magnifyingglass") { _ in
            openWeChatZoom()
        }
        zoomWeChatBtn.font = .systemFont(ofSize: 11, weight: .medium)
        wechatCard.place(zoomWeChatBtn, 134, 98, 106, 26)

        // X (Twitter) DM — promoted to #2 in Japanese & English modes, #4 in Chinese mode
        let xStrip = FeedbackCardView(cornerRadius: 12, tone: isGlobalFeedback ? .neutral : .subtle)
        body.place(xStrip, 20, xStripY, 516, 40)

        let xBadgeTint = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? NSColor.white.withAlphaComponent(0.82) : NSColor.black.withAlphaComponent(0.65)
        }
        let xBadge = GlassBadgePill(text: L("4 · X 私信", ja: "2 · X 推奨", en: "2 · X Preferred"), tint: isGlobalFeedback ? .systemBlue : xBadgeTint, fontSize: 10)
        let xBadgeW = max(74, ceil(xBadge.fittingSize.width) + 2)
        xStrip.place(xBadge, 12, 10, xBadgeW, 20)
        let xHandleX = 12 + xBadgeW + 8
        xStrip.addText("\(LocalSystemInspector.feedbackXHandle) · x.com/xiaoyuboi", xHandleX, 11, max(160, 300 - xHandleX), 18, size: 11.5, secondary: true, alignment: .left)

        let copyXBtn = LaunchActionButton(L("复制链接", ja: "コピー", en: "Copy"), symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.feedbackXProfileURL) == true {
                sender.title = L("已复制", ja: "完了", en: "Copied")
            }
        }
        copyXBtn.font = .systemFont(ofSize: 11, weight: .medium)
        xStrip.place(copyXBtn, 308, 7, 88, 26)

        let openXBtn = LaunchActionButton(L("打开 X 私信", ja: "X で DM", en: "DM on X"), symbol: "arrow.up.right") { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.feedbackXProfileURL)
            FloatingPasteHUD.shared.show(
                message: L("已打开 X 主页（\(LocalSystemInspector.feedbackXHandle)），可发私信联系作者", ja: "X プロフィール（\(LocalSystemInspector.feedbackXHandle)）を開きました", en: "Opened X profile (\(LocalSystemInspector.feedbackXHandle)) — send a DM to reach the author"),
                symbol: "paperplane.fill",
                tint: .controlAccentColor
            )
        }
        openXBtn.font = .systemFont(ofSize: 11, weight: .medium)
        xStrip.place(openXBtn, 402, 7, 102, 26)
    }

    private func showFeedbackQRZoomModal(
        title: String,
        subtitle: String,
        image: NSImage?,
        copyLabel: String?,
        copyValue: String?
    ) {
        let modalW: CGFloat = 348
        let modalH: CGFloat = 356
        let body = presentPopover(width: modalW, height: modalH)

        body.addText(title, 34, 14, modalW - 68, 24, size: 16.5, weight: .semibold)
        body.addText(subtitle, 20, 40, modalW - 40, 32, size: 11.5, secondary: true)

        let qrTile = NSView()
        qrTile.wantsLayer = true
        qrTile.layer?.backgroundColor = NSColor.white.cgColor
        qrTile.layer?.cornerRadius = 14
        qrTile.layer?.cornerCurve = .continuous
        qrTile.layer?.borderWidth = 0.75
        qrTile.layer?.borderColor = NSColor.black.withAlphaComponent(0.09).cgColor
        let qrImgView = NSImageView()
        qrImgView.image = image
        qrImgView.imageScaling = .scaleProportionallyUpOrDown
        qrImgView.frame = NSRect(x: 8, y: 8, width: 204, height: 204)
        qrTile.addSubview(qrImgView)
        body.place(qrTile, 64, 78, 220, 220)

        if let copyLabel, let copyValue {
            let backBtn = LaunchActionButton(L("返回问题反馈", ja: "お問合せへ戻る", en: "Back to Support"), symbol: "chevron.left") { [weak self] _ in
                self?.showFeedbackModal()
            }
            backBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(backBtn, 22, 310, 146, 32)

            let copyBtn = LaunchActionButton(copyLabel, symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard(copyValue) == true {
                    sender.title = L("已复制", ja: "コピー済み", en: "Copied")
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 180, 310, 146, 32)
        } else {
            let backBtn = LaunchActionButton(L("返回问题反馈", ja: "お問合せへ戻る", en: "Back to Support"), symbol: "chevron.left", primary: true) { [weak self] _ in
                self?.showFeedbackModal()
            }
            backBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(backBtn, 94, 310, 160, 32)
        }
    }

    func showAbout() {
        guard !busyOperation && !updater.isBusyInstalling else { NSSound.beep(); return }
        let modalW: CGFloat = 616
        let modalH: CGFloat = 372
        let padX: CGFloat = 22
        let contentW: CGFloat = modalW - padX * 2
        let body = presentPopover(width: modalW, height: modalH)

        // Subtle top-left pink ambient glow matching Touyin official website's About Author card
        let ambientGlow = AboutAmbientGlowView(frame: NSRect(x: 0, y: 0, width: modalW, height: modalH))
        body.addSubview(ambientGlow, positioned: .below, relativeTo: body.subviews.first)

        // 1) Top Author Identity Block (Touyin website `.author-top`: single Xiaoyu avatar + Bilibili UP badge + UID + bio + topics)
        let avatarSide: CGFloat = 66
        let xiaoyuAvatarBtn = AboutAvatarButton(
            image: FeedbackAssetLoader.bundledImage(named: "author-avatar", ext: "jpg"),
            accessibilityLabel: L("小宇主页", ja: "小宇プロフィール", en: "Xiaoyu Profile"),
            toolTip: L("小宇 · B 站 UP 主 / 独立开发者（点击打开 B 站主页）", ja: "小宇 · Bilibili クリエイター（Bilibili を開く）", en: "Xiaoyu · Bilibili Creator (Open Bilibili)")
        ) { [weak self] in
            self?.openExternalURL(LocalSystemInspector.authorBilibiliURL)
        }
        body.place(xiaoyuAvatarBtn, padX, 24, avatarSide, avatarSide)

        let idX: CGFloat = padX + avatarSide + 16
        let topRightSafeW: CGFloat = (modalW - 52) - idX
        let fullIdentityW: CGFloat = (modalW - padX) - idX

        let appName = L("Mac解锁助手", ja: "MacOverseas", en: "MacOverseas")
        let kickerText = L(
            "关于作者  ·  \(appName) v\(updater.currentVersion)",
            ja: "作者について  ·  \(appName) v\(updater.currentVersion)",
            en: "About the Author  ·  \(appName) v\(updater.currentVersion)"
        )
        body.addText(
            kickerText,
            idX, 15, topRightSafeW, 15,
            size: 10.8, weight: .semibold, secondary: true, alignment: .left
        )

        let authorName = L("小宇", ja: "小宇", en: "Xiaoyu")
        let nameField = body.addText(
            authorName,
            idX, 32, 160, 25,
            size: 19, weight: .bold, alignment: .left
        )
        let nameW = ceil((authorName as NSString).size(withAttributes: [.font: nameField.font!]).width)
        nameField.frame = NSRect(x: idX, y: 32, width: nameW + 4, height: 25)

        let biliBadge = AboutBiliBadgeView(
            text: L("B 站 UP 主", ja: "Bilibili UP主", en: "Bilibili Creator")
        )
        let biliSize = biliBadge.fittingSize
        body.place(biliBadge, idX + nameW + 10, 35, biliSize.width, biliSize.height)

        let roleText = L("独立开发者", ja: "個人開発者", en: "Indie Developer")
        let metaAttr = NSMutableAttributedString(
            string: roleText,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        metaAttr.append(NSAttributedString(
            string: "  ·  ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        ))
        metaAttr.append(NSAttributedString(
            string: "UID: 82363089",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        ))
        let metaField = NSTextField(labelWithAttributedString: metaAttr)
        metaField.alignment = .left
        body.place(metaField, idX, 59, fullIdentityW, 15)

        let bioText = L(
            "一名喜欢捣鼓 AI、黑科技的 UP 主。在做内容也在做产品，希望能对你有帮助。",
            ja: "AI やテックを探求するクリエイター。動画発信と製品開発を届けています。",
            en: "Creator & indie dev exploring AI & tech. Making videos and tools that help."
        )
        let bioField = body.addText(
            bioText,
            idX, 78, fullIdentityW, 18,
            size: 12, weight: .regular, alignment: .left
        )
        bioField.textColor = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? NSColor.white.withAlphaComponent(0.88) : NSColor.black.withAlphaComponent(0.82)
        }
        let bioNeededH = max(17, ceil(bioField.sizeThatFits(NSSize(width: fullIdentityW, height: 40)).height))
        bioField.frame = NSRect(x: idX, y: 78, width: fullIdentityW, height: min(34, bioNeededH))

        let topicsY = min(102, bioField.frame.maxY + 6)
        let topicLabels = [
            "# AI",
            L("# 自媒体", ja: "# クリエイター", en: "# Creator"),
        ]
        var topicX = idX
        for topic in topicLabels {
            let pill = AboutTopicPillView(text: topic)
            let pillSize = pill.fittingSize
            body.place(pill, topicX, topicsY, pillSize.width, pillSize.height)
            topicX += pillSize.width + 6
        }

        // 2) Full-Width 4-Column Apple Dock Social Bar (Touyin website `.author-dock-grid`)
        let dockCardY: CGFloat = 132
        let dockCardH: CGFloat = 88
        let dockCard = FeedbackCardView(cornerRadius: 15, tone: .subtle)
        body.place(dockCard, padX, dockCardY, contentW, dockCardH)

        let dockPadX: CGFloat = 10
        let dockGap: CGFloat = 8
        let dockW: CGFloat = floor((contentW - dockPadX * 2 - dockGap * 3) / 4)
        let dockH: CGFloat = 76
        let dockY: CGFloat = 6
        let copiedShort = L("已复制 ✓", ja: "コピー ✓", en: "Copied ✓")

        let wechatDock = AboutSocialDockButton(
            title: L("公众号", ja: "WeChat", en: "WeChat"),
            subtitle: LocalSystemInspector.authorWechatAccount,
            image: FeedbackAssetLoader.bundledImage(named: "icon-social-wechat", ext: "png"),
            fallbackSymbol: "message.fill",
            toolTip: L("点击复制微信公众号：\(LocalSystemInspector.authorWechatAccount)", ja: "クリックして WeChat 公式名をコピー：\(LocalSystemInspector.authorWechatAccount)", en: "Click to copy WeChat Official Account: \(LocalSystemInspector.authorWechatAccount)")
        ) { [weak self] btn in
            guard let self else { return }
            if self.copyToPasteboard(LocalSystemInspector.authorWechatAccount) {
                btn.flashCopied(copiedShort)
                FloatingPasteHUD.shared.show(
                    message: L("已复制公众号「\(LocalSystemInspector.authorWechatAccount)」，去微信搜一搜关注", ja: "WeChat 公式「\(LocalSystemInspector.authorWechatAccount)」をコピーしました", en: "Copied WeChat Official Account: \(LocalSystemInspector.authorWechatAccount)"),
                    symbol: "checkmark.circle.fill",
                    tint: .systemGreen
                )
            }
        }
        dockCard.place(wechatDock, dockPadX, dockY, dockW, dockH)

        let biliDock = AboutSocialDockButton(
            title: L("B 站", ja: "Bilibili", en: "Bilibili"),
            subtitle: L("关注 ↗", ja: "開く ↗", en: "Follow ↗"),
            image: FeedbackAssetLoader.bundledImage(named: "icon-social-bilibili", ext: "png"),
            fallbackSymbol: "play.tv.fill",
            toolTip: L("打开小宇 B 站主页（UID: 82363089）", ja: "小宇の Bilibili チャンネルを開く", en: "Open Xiaoyu's Bilibili channel")
        ) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.authorBilibiliURL)
        }
        dockCard.place(biliDock, dockPadX + (dockW + dockGap) * 1, dockY, dockW, dockH)

        let xDock = AboutSocialDockButton(
            title: "X",
            subtitle: LocalSystemInspector.feedbackXHandle,
            image: FeedbackAssetLoader.bundledImage(named: "icon-social-x", ext: "png"),
            fallbackSymbol: "at",
            plateStyle: .darkRing,
            toolTip: L("打开小宇 X 主页（\(LocalSystemInspector.feedbackXHandle)）", ja: "X プロフィール（\(LocalSystemInspector.feedbackXHandle)）を開く", en: "Open X profile (\(LocalSystemInspector.feedbackXHandle))")
        ) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.feedbackXProfileURL)
        }
        dockCard.place(xDock, dockPadX + (dockW + dockGap) * 2, dockY, dockW, dockH)

        let qqDock = AboutSocialDockButton(
            title: "QQ",
            subtitle: L("点击复制", ja: "コピー", en: "Copy ID"),
            image: FeedbackAssetLoader.bundledImage(named: "icon-social-qq", ext: "png"),
            fallbackSymbol: "person.2.fill",
            plateStyle: .whiteSquircle,
            toolTip: L("点击复制小宇 QQ 号：\(LocalSystemInspector.authorQQNumber)", ja: "クリックして QQ 番号をコピー：\(LocalSystemInspector.authorQQNumber)", en: "Click to copy QQ ID: \(LocalSystemInspector.authorQQNumber)")
        ) { [weak self] btn in
            guard let self else { return }
            if self.copyToPasteboard(LocalSystemInspector.authorQQNumber) {
                btn.flashCopied(copiedShort)
                FloatingPasteHUD.shared.show(
                    message: L("已复制 QQ 号：\(LocalSystemInspector.authorQQNumber)", ja: "QQ 番号をコピーしました：\(LocalSystemInspector.authorQQNumber)", en: "Copied QQ ID: \(LocalSystemInspector.authorQQNumber)"),
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemBlue
                )
            }
        }
        dockCard.place(qqDock, dockPadX + (dockW + dockGap) * 3, dockY, dockW, dockH)

        // 3) Full-Width Warm Amber Support Banner: Studio's Official Self-Operated Shop (shop.xiaoyu.ing)
        let shopBanner = AboutShopBannerButton(
            title: L("宇数小店", ja: "Yushu ショップ", en: "Yushu Shop"),
            tagText: L("工作室自营 · 支持我们", ja: "公式ショップ · 応援", en: "Official Shop · Support Us"),
            domainDisplay: "shop.xiaoyu.ing",
            subtitle: L(
                "一站式 AI 周边与实用服务，点开看看 · 你的支持助力软件持续免费维护",
                ja: "各種 AI 関連サービスを展開中 · ご利用が無料公開・開発の支えになります",
                en: "Curated AI services & perks · Click to explore & support free updates"
            ),
            ctaText: L("逛逛小店 ↗", ja: "ショップへ ↗", en: "Visit Shop ↗"),
            toolTip: L(
                "打开宇数工作室自营小店：https://shop.xiaoyu.ing（精选 AI 实用服务，支持软件持续免费维护）",
                ja: "Yushu Studio 公式ショップを開く：https://shop.xiaoyu.ing",
                en: "Open Yushu Studio Official Shop: https://shop.xiaoyu.ing"
            )
        ) { [weak self] in
            self?.openExternalURL(LocalSystemInspector.studioShopURL)
        }
        body.place(shopBanner, padX, 230, contentW, 54)

        // 4) Hairline Divider + Bottom Action Pill Row (Touyin website `.author-actions`)
        let actionsSep = NSBox()
        actionsSep.boxType = .separator
        body.place(actionsSep, padX, 296, contentW, 1)

        let actionFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        func measurePillWidth(_ button: LaunchActionButton, candidates: [String]) -> CGFloat {
            let maxTextW = candidates.reduce(CGFloat(0)) { best, label in
                max(best, ceil((label as NSString).size(withAttributes: [.font: actionFont]).width))
            }
            let iconW = ceil(button.image?.size.width ?? 0)
            return maxTextW + iconW + 28
        }

        let actionsY: CGFloat = 306
        let actionsH: CGFloat = 29
        let actionsGap: CGFloat = 8

        let githubBtn = LaunchActionButton(
            L("GitHub 主页 ↗", ja: "GitHub ↗", en: "GitHub ↗"),
            symbol: "chevron.left.forwardslash.chevron.right"
        ) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.projectHomeURL)
        }
        githubBtn.font = actionFont
        githubBtn.toolTip = LocalSystemInspector.projectHomeURL
        let githubW = measurePillWidth(githubBtn, candidates: [githubBtn.title])
        body.place(githubBtn, padX, actionsY, githubW, actionsH)

        let websiteBtn = LaunchActionButton(
            L("宇数官网 ↗", ja: "公式サイト ↗", en: "yushu.ing ↗"),
            symbol: "globe",
            symbolTint: .systemBlue
        ) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.studioWebsiteURL)
        }
        websiteBtn.font = actionFont
        websiteBtn.toolTip = L("打开宇数工作室官网：https://yushu.ing", ja: "Yushu Studio 公式サイトを開く：https://yushu.ing", en: "Open Yushu Studio Official Website: https://yushu.ing")
        let websiteW = measurePillWidth(websiteBtn, candidates: [websiteBtn.title])
        body.place(websiteBtn, githubBtn.frame.maxX + actionsGap, actionsY, websiteW, actionsH)

        let emailDefaultTitle = L(
            "联系邮箱 \(LocalSystemInspector.authorFeedbackEmail)",
            ja: "メール \(LocalSystemInspector.authorFeedbackEmail)",
            en: "Email \(LocalSystemInspector.authorFeedbackEmail)"
        )
        var emailResetWork: DispatchWorkItem?
        let emailBtn = LaunchActionButton(
            emailDefaultTitle,
            symbol: "envelope.fill",
            symbolTint: .systemOrange
        ) { [weak self] sender in
            guard let self else { return }
            if self.copyToPasteboard(LocalSystemInspector.authorFeedbackEmail) {
                emailResetWork?.cancel()
                sender.title = copiedShort
                let work = DispatchWorkItem { [weak sender] in
                    sender?.title = emailDefaultTitle
                }
                emailResetWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
                FloatingPasteHUD.shared.show(
                    message: L("已复制联系邮箱：\(LocalSystemInspector.authorFeedbackEmail)", ja: "メールアドレスをコピーしました：\(LocalSystemInspector.authorFeedbackEmail)", en: "Copied email: \(LocalSystemInspector.authorFeedbackEmail)"),
                    symbol: "envelope.badge.fill",
                    tint: .systemGreen
                )
            }
        }
        emailBtn.font = actionFont
        emailBtn.toolTip = L("点击复制联系邮箱：\(LocalSystemInspector.authorFeedbackEmail)", ja: "クリックしてメールアドレスをコピー：\(LocalSystemInspector.authorFeedbackEmail)", en: "Click to copy email: \(LocalSystemInspector.authorFeedbackEmail)")
        let emailW = measurePillWidth(emailBtn, candidates: [emailDefaultTitle, copiedShort])
        body.place(emailBtn, websiteBtn.frame.maxX + actionsGap, actionsY, emailW, actionsH)

        let updateBtnTitle: String = {
            if let newVer = updater.headerPillVersion {
                return L("新版本 v\(newVer)", ja: "新着 v\(newVer)", en: "New v\(newVer)")
            }
            return L("检查更新", ja: "更新確認", en: "Updates")
        }()
        let updateBtn = LaunchActionButton(
            updateBtnTitle,
            symbol: "arrow.down.circle.fill",
            symbolTint: .systemGreen
        ) { [weak self] _ in
            guard let self else { return }
            let shouldCheck: Bool
            switch self.updater.state {
            case .available, .readyToInstall, .downloading, .installing: shouldCheck = false
            default: shouldCheck = true
            }
            self.openUpdateModal(triggerCheck: shouldCheck)
        }
        updateBtn.font = actionFont
        updateBtn.toolTip = L("检查 GitHub Releases 最新版本 (⌘U)", ja: "GitHub Releases の最新版を確認 (⌘U)", en: "Check GitHub Releases for updates (⌘U)")
        let updateW = measurePillWidth(updateBtn, candidates: [updateBtnTitle])
        body.place(updateBtn, modalW - padX - updateW, actionsY, updateW, actionsH)

        // 5) Compact Single-Line Legal & Open-Source Credits Strip
        let footerField = body.addText(
            L(
                "© 2026 宇数工作室 · 济南宇数文化传播有限公司 · GPL-3.0 开源 · 致谢 enableMacosAI & MacGPS",
                ja: "© 2026 Yushu Studio · 済南宇数文化伝播有限公司 · GPL-3.0 · 謝辞 enableMacosAI & MacGPS",
                en: "© 2026 Yushu Studio · GPL-3.0 Open Source · Credits: enableMacosAI & MacGPS"
            ),
            padX, 346, contentW, 15,
            size: 9.8, secondary: true, alignment: .left
        )
        footerField.textColor = .tertiaryLabelColor
    }

    func showIdeaSubmissionModal(returnToStarContext: StarPromptContext = .manualSupport) {
        guard !busyOperation && !updater.isBusyInstalling else { NSSound.beep(); return }
        let modalW: CGFloat = 452
        let modalH: CGFloat = 248
        let body = presentPopover(width: modalW, height: modalH)

        let iconPlate = NSView()
        iconPlate.wantsLayer = true
        iconPlate.layer?.cornerRadius = 11
        iconPlate.layer?.cornerCurve = .continuous
        iconPlate.layer?.backgroundColor = NSColor.systemPurple.withAlphaComponent(0.14).cgColor
        iconPlate.layer?.borderWidth = 0.75
        iconPlate.layer?.borderColor = NSColor.systemPurple.withAlphaComponent(0.32).cgColor
        body.place(iconPlate, 20, 16, 36, 36)

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: "lightbulb.max.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .semibold))
        iconView.contentTintColor = .systemPurple
        iconView.imageAlignment = .alignCenter
        iconView.frame = NSRect(x: 4, y: 4, width: 28, height: 28)
        iconPlate.addSubview(iconView)

        body.addText(
            L("提交新软件想法 / 需求", ja: "新アプリ・機能のアイデア提案", en: "Submit a Software Idea"),
            66, 16, modalW - 118, 20,
            size: 15.5, weight: .bold, alignment: .left
        )
        body.addText(
            L(
                "有其他想做的工具、脑洞或定制需求？欢迎发邮件告诉我们。",
                ja: "作ってほしいツールやアイデアがあれば、メールでお聞かせください。",
                en: "Have a tool idea or request? Email us—great ideas get prioritized."
            ),
            66, 38, modalW - 92, 30,
            size: 11, secondary: true, alignment: .left
        )

        let cardW: CGFloat = modalW - 40
        let card = FeedbackCardView(cornerRadius: 13, tone: .neutral)
        body.place(card, 20, 74, cardW, 104)

        let mailIcon = NSImageView()
        mailIcon.image = NSImage(systemSymbolName: "envelope.badge.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        mailIcon.contentTintColor = .systemPurple
        mailIcon.imageAlignment = .alignCenter
        card.place(mailIcon, 14, 13, 22, 22)

        let emailLabel = card.addText(
            LocalSystemInspector.ideaSubmissionEmail,
            42, 14, cardW - 122, 20,
            size: 13.5, weight: .semibold, alignment: .left
        )
        emailLabel.font = .monospacedSystemFont(ofSize: 13.5, weight: .semibold)
        emailLabel.isSelectable = true

        let recPill = GlassBadgePill(
            text: L("推荐邮件", ja: "メール推奨", en: "Email"),
            tint: .systemPurple,
            fontSize: 10
        )
        let recW = max(56, ceil(recPill.fittingSize.width) + 4)
        card.place(recPill, cardW - recW - 14, 14, recW, 20)

        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
        card.place(sep, 14, 45, cardW - 28, 0.5)

        card.addText(
            L(
                "邮件里简单写清：想解决什么痛点、期望平台（macOS / iOS / Web 等）和核心想法即可，无需复杂文档。",
                ja: "解決したい課題・希望プラットフォーム（macOS / iOS / Web 等）・簡単なイメージを添えてお送りください。",
                en: "Briefly share the problem to solve, target platform (macOS / iOS / Web), and your core idea—no formal spec needed."
            ),
            14, 54, cardW - 28, 38,
            size: 11, secondary: true, alignment: .left
        )

        let backBtn = LaunchActionButton(L("返回", ja: "戻る", en: "Back"), symbol: "chevron.left") { [weak self] _ in
            self?.showStarSupportModal(context: returnToStarContext)
        }
        backBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(backBtn, 20, 198, 92, 32)

        let copyBtn = LaunchActionButton(L("复制邮箱", ja: "メールコピー", en: "Copy Email"), symbol: "doc.on.doc") { [weak self] _ in
            guard let self else { return }
            if self.copyToPasteboard(LocalSystemInspector.ideaSubmissionEmail) {
                FloatingPasteHUD.shared.show(
                    message: L(
                        "已复制投递邮箱：\(LocalSystemInspector.ideaSubmissionEmail)，打开任意邮箱发送即可",
                        ja: "提案用メールアドレスをコピーしました：\(LocalSystemInspector.ideaSubmissionEmail)",
                        en: "Copied idea email: \(LocalSystemInspector.ideaSubmissionEmail)"
                    ),
                    symbol: "envelope.badge.fill",
                    tint: .systemGreen
                )
            }
        }
        copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(copyBtn, 120, 198, 138, 32)

        let sendBtn = LaunchActionButton(L("打开邮件发送", ja: "メールで送る", en: "Send via Mail"), symbol: "paperplane.fill", primary: true) { [weak self] _ in
            guard let self else { return }
            if let mailto = LocalSystemInspector.ideaSubmissionMailtoURL() {
                self.openExternalURL(mailto.absoluteString)
            } else {
                self.openExternalURL("mailto:\(LocalSystemInspector.ideaSubmissionEmail)")
            }
        }
        sendBtn.font = .systemFont(ofSize: 12, weight: .semibold)
        body.place(sendBtn, 266, 198, 166, 32)
    }

    private func performDestination(_ dest: LaunchNextAction.Destination, for scenario: ScenarioID) {
        switch dest {
        case .builtInLocation(let preset, let sw):
            confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: sw)
        case .builtInSwitchRegionToUS:
            let res = BuiltInLocaleHelper.switchRegion(to: "US", defaults: defaults)
            if res.verified {
                showNotice(
                    title: L("系统地区已切为美国（保留原语言）", ja: "システム地域を US へ切替済み（言語維持）", en: "System Region Switched to US"),
                    details: L(
                        "已免密码将 AppleLocale 从 \(res.previous) 切换为 \(res.updated)（已自动备份，可在「安全回退」免密码随时还原）。",
                        ja: "パスワード不要で AppleLocale を \(res.previous) から \(res.updated) へ変更しました（自動バックアップ済み・「安全な復元」からパスワード不要でいつでも復元可）。",
                        en: "Changed AppleLocale from \(res.previous) to \(res.updated) without a password (backed up automatically; restorable anytime in Safe Restore)."
                    ),
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                    primaryAction: { [weak self] in self?.refreshAll() }
                )
            } else {
                showNotice(
                    title: L("系统地区切换未生效", ja: "システム地域の切替を確認できませんでした", en: "Region Switch Not Verified"),
                    details: L(
                        "写入后复读 AppleLocale 仍为 \(res.updated)，请在「系统设置 → 通用 → 语言与地区」手动将地区改为「美国」。",
                        ja: "変更後の AppleLocale が \(res.updated) のままです。「システム設定 → 一般 → 言語と地域」から手動で地域を「アメリカ合衆国」へ変更してください。",
                        en: "AppleLocale still reads \(res.updated). Open System Settings → General → Language & Region to set Region to United States manually."
                    ),
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    primaryTitle: L("打开语言与地区设置", ja: "言語と地域の設定を開く", en: "Open Settings"),
                    primaryAction: { [weak self] in
                        self?.recheckOnReturn = scenario
                        self?.openExternalURL("x-apple.systempreferences:com.apple.Localization-Settings.extension")
                    }
                )
            }
        case .builtInResetMapsCache:
            runMapsCacheResetAsync()
        case .builtInRegionSpoofInstall:
            confirmAndRunRegionSpoof(.install, for: scenario)
        case .builtInRegionSpoofRefresh:
            confirmAndRunRegionSpoof(.refresh, for: scenario)
        case .builtInRegionSpoofUnlockAndRefresh:
            confirmAndRunRegionSpoof(.unlockAndRefresh, for: scenario)
        case .builtInRecoveryGuide:
            showRecoveryModeGuideModal(for: scenario)
        case .copyBootArgsCleanup:
            let cmd = #"ba=$(nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//'); new=$(printf '%s\n' "$ba" | /usr/bin/awk '{out=""; for(i=1;i<=NF;i++){t=tolower($i); if(t=="amfi_get_out_of_my_way" || index(t,"amfi_get_out_of_my_way=")==1 || t=="amfi=0x80") continue; out=(out==""?$i:out" "$i)} print out}'); if [ -z "$new" ]; then sudo nvram -d boot-args; else sudo nvram boot-args="$new"; fi"#
            _ = copyToPasteboard(cmd)
            showNotice(
                title: L("已复制精准清理命令", ja: "クリーンアップコマンドをコピー済み", en: "Cleanup Command Copied"),
                details: L(
                    "已复制仅移除 AMFI 绕过参数（自动保留其他 boot-args）的终端命令。在终端粘贴执行并重启 Mac 后点刷新即可。",
                    ja: "他の boot-args を保持したまま AMFI 回避引数のみを削除するコマンドをコピーしました。ターミナルで実行し、Mac を再起動してから再診断してください。",
                    en: "Copied a targeted command that removes only AMFI bypass flags while keeping your other boot-args. Run it in Terminal, restart your Mac, and recheck."
                ),
                glyph: "terminal.fill",
                tint: .controlAccentColor,
                primaryTitle: L("知道了", ja: "了解", en: "Got It")
            )
        case .settings(let url):
            recheckOnReturn = scenario
            openExternalURL(url)
        case .networkApp:
            recheckOnReturn = scenario
            if let path = state?.snapshot.detectedProxyAppPath {
                openApplication(URL(fileURLWithPath: path))
            } else if let name = state?.snapshot.detectedProxyAppName {
                openApplication(URL(fileURLWithPath: "/Applications/\(name).app"))
            } else {
                openExternalURL("x-apple.systempreferences:com.apple.Network-Settings.extension")
            }
        }
    }

    private func launchAssistant(
        _ target: ResolvedAITarget,
        fullPrompt: String,
        compactPrompt: String,
        cachedPromptPath: String?,
        statusLine: NSTextField?
    ) {
        let launchURL = AIHandoffPayloadBuilder.buildLaunchURL(
            for: target,
            fullPrompt: fullPrompt,
            compactPrompt: compactPrompt,
            cachedPromptPath: cachedPromptPath
        )
        if target.isDesktop {
            if let deepLink = launchURL, NSWorkspace.shared.open(deepLink) {
                let msg = L(
                    "已打开 \(target.displayName) 并自动传入指令（完整版也在剪贴板，如未出现可 ⌘V）",
                    ja: "\(target.displayName) を開いてプロンプトを自動入力しました（全文はクリップボードにもあります）",
                    en: "Opened \(target.displayName) and prefilled prompt (full version also on clipboard — press ⌘V if needed)"
                )
                statusLine?.stringValue = msg
                FloatingPasteHUD.shared.show(message: msg, symbol: "bolt.fill", tint: .systemBlue)
                return
            }
            if let appURL = target.appURL {
                openApplication(appURL)
                if isAutoPasteEnabled {
                    statusLine?.stringValue = L(
                        "正在打开 \(target.displayName) 并自动粘贴（不自动发送）…",
                        ja: "\(target.displayName) を開いて自動貼り付け中（自動送信なし）…",
                        en: "Opening \(target.displayName) and auto-pasting (never auto-sends)…"
                    )
                    AutoPasteHelper.scheduleVerifiedPaste(expectedAppURL: appURL, delaySeconds: 0.75) { pasted in
                        if pasted {
                            let msg = L(
                                "已自动粘贴到 \(target.displayName)（核对后按回车发送；若输入框未聚焦可再按 ⌘V）",
                                ja: "\(target.displayName) へ自動貼り付けしました（内容確認後に Enter で送信してください）",
                                en: "Auto-pasted into \(target.displayName) (review and press Return to send, or press ⌘V if unfocused)"
                            )
                            statusLine?.stringValue = msg
                            FloatingPasteHUD.shared.show(message: msg, symbol: "checkmark.circle.fill", tint: .systemGreen)
                        } else {
                            let msg = L(
                                "指令已复制，在 \(target.displayName) 输入框按 ⌘V 粘贴即可",
                                ja: "コピー済みです。\(target.displayName) の入力欄で ⌘V を押してください",
                                en: "Prompt copied — press ⌘V in \(target.displayName) to paste"
                            )
                            statusLine?.stringValue = msg
                            FloatingPasteHUD.shared.show(message: msg, symbol: "doc.on.clipboard.fill", tint: .systemBlue)
                        }
                    }
                } else {
                    let msg = L(
                        "指令已复制，在 \(target.displayName) 输入框按 ⌘V 粘贴（可开启软件内「自动 ⌘V」）",
                        ja: "コピー済みです。\(target.displayName) の入力欄で ⌘V を押してください（「自動 ⌘V」も有効にできます）",
                        en: "Prompt copied — press ⌘V in \(target.displayName) (or enable Auto ⌘V in-app)"
                    )
                    statusLine?.stringValue = msg
                    FloatingPasteHUD.shared.show(message: msg, symbol: "doc.on.clipboard.fill", tint: .systemBlue)
                }
            }
            return
        }
        if let webURL = launchURL {
            if NSWorkspace.shared.open(webURL) {
                let msg = target.supportsAutoPrefill
                    ? L("已在浏览器打开 \(target.displayName) 并自动填入指令（剪贴板已保留完整版）", ja: "ブラウザで \(target.displayName) を開き自動入力しました（全文もコピー済み）", en: "Opened \(target.displayName) in browser and prefilled prompt (full version also copied)")
                    : L("指令已复制，在 \(target.displayName) 输入框点击并按 ⌘V 粘贴即可", ja: "コピー済みです。\(target.displayName) の入力欄をクリックして ⌘V を押してください", en: "Prompt copied — click the input box in \(target.displayName) and press ⌘V")
                statusLine?.stringValue = msg
                FloatingPasteHUD.shared.show(
                    message: msg,
                    symbol: target.supportsAutoPrefill ? "bolt.fill" : "doc.on.clipboard.fill",
                    tint: .systemBlue
                )
            } else {
                showNotice(
                    title: L("未能打开链接", ja: "リンクを開けませんでした", en: "Couldn't Open Link"),
                    details: L("请稍后重试，或直接打开浏览器按 ⌘V 粘贴。", ja: "しばらくしてから再試行するか、ブラウザで ⌘V を押してください。", en: "Please try again later, or open your browser and press ⌘V to paste."),
                    glyph: "exclamationmark.circle",
                    tint: .systemOrange
                )
            }
        }
    }

    private func launchAvailableTarget(_ target: ScenarioLaunchTarget) {
        dismissOverlay()
        #if LAUNCHPAD_TEST
        lastLaunchedTarget = target
        return
        #else
        switch target.action {
        case .application(let path, let bundleID):
            if FileManager.default.fileExists(atPath: path) {
                openApplication(URL(fileURLWithPath: path))
            } else if let bundleID, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                openApplication(appURL)
            } else {
                openApplication(URL(fileURLWithPath: path))
            }
        case .url(let urlString):
            openExternalURL(urlString)
        }
        #endif
    }

    private func openExternalMacGPS() {
        guard let info = LocalSystemInspector.findMacGPSInstallInfo() else {
            openExternalURL(LocalSystemInspector.macGPSReleaseURL)
            return
        }
        openApplication(URL(fileURLWithPath: info.path))
    }

    private func openApplication(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
            if err != nil {
                DispatchQueue.main.async {
                    self?.recheckOnReturn = nil
                    self?.showNotice(
                        title: L("未能打开应用", ja: "アプリを開けませんでした", en: "Couldn't Open App"),
                        details: L("请确认应用已安装后重试。", ja: "アプリがインストールされているか確認して再試行してください。", en: "Make sure the app is installed and try again."),
                        glyph: "exclamationmark.circle",
                        tint: .systemOrange
                    )
                }
            }
        }
    }

    private func openExternalURL(_ string: String) {
        #if LAUNCHPAD_TEST
        lastOpenedExternalURL = string
        return
        #else
        guard let url = URL(string: string), NSWorkspace.shared.open(url) else {
            recheckOnReturn = nil
            recheckQwenBridgeOnReturn = false
            showNotice(
                title: L("未能打开链接", ja: "リンクを開けませんでした", en: "Couldn't Open Link"),
                details: L("请稍后重试。", ja: "しばらくしてから再試行してください。", en: "Please try again later."),
                glyph: "exclamationmark.circle",
                tint: .systemOrange
            )
            return
        }
        #endif
    }

    private func launchMacOS273Downloader() {
        let showLaunchedNotice = { [weak self] in
            self?.recheckOnReturn = .appleIntelligence
            self?.showNotice(
                title: L("已在终端启动 27.3 下载", ja: "端末で 27.3 取得を開始", en: "Downloading 27.3 in Terminal"),
                details: L(
                    "终端正在通过苹果官方命令下载 macOS 27.3（26C62，约 18 GB），完成后会自动弹出安装器。\n\n升级进入 27.3 后，记得在「系统设置 → 软件更新」关闭「自动安装 macOS 更新」，再回到本软件重新检测。",
                    ja: "端末で Apple 公式コマンドにより macOS 27.3（26C62・約 18 GB）を取得中です。完了するとインストーラが自動で開きます。\n\n更新後は「システム設定 → ソフトウェアアップデート」で自動インストールをオフにしてください。",
                    en: "Terminal is fetching exact macOS 27.3 (26C62, ~18 GB) via Apple's official command and will auto-launch the installer when done.\n\nAfter upgrading, turn off \"Install macOS updates\" in Software Update settings, then recheck here."
                ),
                glyph: "terminal.fill",
                tint: .systemGreen,
                primaryTitle: L("好的", ja: "OK", en: "OK"),
                secondaryTitle: L("复制命令", ja: "コマンドコピー", en: "Copy Command"),
                secondaryButtonAction: { [weak self] sender in
                    if self?.copyToPasteboard(MacOS273InstallerBuilder.cliCommand) == true {
                        sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                    }
                }
            )
        }
        let showFallbackNotice = { [weak self] in
            self?.showNotice(
                title: L("未能自动打开终端", ja: "ターミナルを開けませんでした", en: "Couldn't Open Terminal"),
                details: L(
                    "请点下方复制命令，手动打开「终端」粘贴并回车执行，即可精准下载 macOS 27.3（26C62）官方安装器。",
                    ja: "下のボタンからコマンドをコピーし、「ターミナル」に貼り付けて実行すると macOS 27.3（26C62）を取得できます。",
                    en: "Copy the command below, open Terminal, paste and press Return to download the official macOS 27.3 (26C62) installer."
                ),
                glyph: "exclamationmark.circle",
                tint: .systemOrange,
                primaryTitle: L("好的", ja: "OK", en: "OK"),
                secondaryTitle: L("复制命令", ja: "コマンドコピー", en: "Copy Command"),
                secondaryButtonAction: { [weak self] sender in
                    if self?.copyToPasteboard(MacOS273InstallerBuilder.cliCommand) == true {
                        sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                    }
                }
            )
        }

        #if LAUNCHPAD_TEST
        let targetDir = testCommandScriptDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("MacOverseas-273-Test-\(UUID().uuidString)")
        do {
            let scriptURL = try MacOS273InstallerBuilder.writeCommandScript(to: targetDir)
            lastLaunchedCommandScriptURL = scriptURL
            showLaunchedNotice()
        } catch {
            lastLaunchedCommandScriptURL = nil
            showFallbackNotice()
        }
        return
        #else
        guard let scriptURL = try? MacOS273InstallerBuilder.writeCommandScript() else {
            showFallbackNotice()
            return
        }
        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        if FileManager.default.fileExists(atPath: terminalURL.path) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.open([scriptURL], withApplicationAt: terminalURL, configuration: cfg) { _, err in
                DispatchQueue.main.async {
                    if err == nil {
                        showLaunchedNotice()
                    } else if NSWorkspace.shared.open(scriptURL) {
                        showLaunchedNotice()
                    } else {
                        showFallbackNotice()
                    }
                }
            }
        } else if NSWorkspace.shared.open(scriptURL) {
            showLaunchedNotice()
        } else {
            showFallbackNotice()
        }
        #endif
    }

    private static func kickstartUserServices(_ labels: [String]) -> Int {
        var count = 0
        for svc in labels {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = ["kickstart", "-k", svc]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                if proc.terminationStatus == 0 { count += 1 }
            }
        }
        return count
    }

    private func refreshPCCDaemons() {
        let cooldown: TimeInterval = 300
        let lastTS = defaults.double(forKey: lastPCCRefreshKey)
        let elapsed = Date().timeIntervalSince1970 - lastTS
        if lastTS > 0 && elapsed >= 0 && elapsed < cooldown {
            let remain = Int(ceil(cooldown - elapsed))
            showNotice(
                title: L("请稍等冷却", ja: "クールダウン中です", en: "Cooldown Active"),
                details: L(
                    "为防止触发 Apple 32001 限流，请在 \(remain / 60) 分 \(remain % 60) 秒后再刷新 PCC 服务。",
                    ja: "Apple の 32001 レート制限を防ぐため、あと \(remain / 60) 分 \(remain % 60) 秒待ってから PCC を更新してください。",
                    en: "To avoid Apple 32001 rate limiting, wait \(remain / 60)m \(remain % 60)s before refreshing PCC services again."
                ),
                glyph: "clock.badge.exclamationmark",
                tint: .systemOrange
            )
            return
        }
        defaults.set(Date().timeIntervalSince1970, forKey: lastPCCRefreshKey)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let uid = getuid()
            let svcs = [
                "gui/\(uid)/com.apple.privatecloudcomputed",
                "gui/\(uid)/com.apple.networkserviceproxy",
                "gui/\(uid)/com.apple.swtransparencyd",
                "gui/\(uid)/com.apple.generativeexperiencesd",
            ]
            let count = Self.kickstartUserServices(svcs)
            DispatchQueue.main.async {
                guard let self else { return }
                let msg = count > 0
                    ? L("已刷新 \(count) 项 Siri / PCC 服务（5 分钟内请勿重复点击）。", ja: "\(count) 件の Siri / PCC サービスを再起動しました（5 分以内の連続実行はお控えください）。", en: "Refreshed \(count) Siri / PCC service(s) (avoid repeating within 5 minutes).")
                    : L("本机暂未找到可刷新的 PCC 服务。", ja: "再起動可能な PCC サービスが見つかりませんでした。", en: "No refreshable PCC services were found on this Mac.")
                self.showNotice(title: L("PCC 服务刷新完成", ja: "PCC サービス更新完了", en: "PCC Refresh Complete"), details: msg, glyph: "checkmark.circle.fill", tint: .systemGreen)
            }
        }
    }

    // MARK: - Auto-Update Status Row & Liquid Glass Update Modal

    private func pillMetrics(title: String, font: NSFont, iconWidth: CGFloat, minW: CGFloat, maxW: CGFloat) -> CGFloat {
        let textW = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        return min(maxW, max(minW, textW + iconWidth + 28))
    }

    private func updatePillAppearance(compact: Bool) -> (title: String, symbol: String, tint: NSColor, tooltip: String) {
        if updater.isReadyToRestart, let ver = updater.headerPillVersion {
            let title = compact
                ? L("重启更新", ja: "再起動更新", en: "Restart")
                : L("重启更新 v\(ver)", ja: "再起動 v\(ver)", en: "Restart v\(ver)")
            let tip = L(
                "v\(ver) 已下载并校验通过，点击立即重启安装",
                ja: "v\(ver) の検証が完了しました。クリックして再起動・適用します",
                en: "v\(ver) verified and ready — click to restart and install"
            )
            return (title, "arrow.clockwise.circle.fill", .systemGreen, tip)
        }
        let ver = updater.headerPillVersion ?? ""
        let title = compact
            ? "v\(ver)"
            : L("新版本 v\(ver)", ja: "新着 v\(ver)", en: "Update v\(ver)")
        let tip = L(
            "发现新版本 v\(ver)（当前 v\(updater.currentVersion)），点击查看更新说明并一键更新 (⌘U)",
            ja: "新バージョン v\(ver) が利用可能です（現在 v\(updater.currentVersion)）。クリックして確認・更新 (⌘U)",
            en: "Version v\(ver) is available (current v\(updater.currentVersion)). Click to review & update (⌘U)"
        )
        return (title, "arrow.down.circle.fill", .systemBlue, tip)
    }

    private func computeStatusBadgeMaxWidth(showRouteGuide: Bool, showUpdatePill: Bool) -> CGFloat {
        let rightLimit: CGFloat = 424
        let leftOrigin: CGFloat = 28
        let gap: CGFloat = 6
        var reserved: CGFloat = 0
        if showRouteGuide {
            let guideFont = routeGuideButton?.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let guideTitle = L("路线怎么选？", ja: "ルート比較", en: "Compare Routes")
            reserved += pillMetrics(title: guideTitle, font: guideFont, iconWidth: 14, minW: 84, maxW: 136) + gap
        }
        if showUpdatePill {
            let pillFont = updatePillButton?.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let info = updatePillAppearance(compact: showRouteGuide)
            reserved += pillMetrics(title: info.title, font: pillFont, iconWidth: 14, minW: 60, maxW: 122) + gap
        }
        return min(250, max(110, rightLimit - leftOrigin - reserved))
    }

    private func layoutStatusRow() {
        guard statusBadge != nil, routeGuideButton != nil, updatePillButton != nil else { return }
        let showRouteGuide = !checking && (state?.shouldOfferAIRouteGuide == true)
        let showUpdatePill = updater.shouldShowHeaderPill

        let rightLimit: CGFloat = 424
        let gap: CGFloat = 6
        var cursorX = 28 + lastStatusBadgeWidth

        routeGuideButton.isHidden = !showRouteGuide
        routeGuideButton.isEnabled = overlay == nil && showRouteGuide
        if showRouteGuide {
            let guideTitle = L("路线怎么选？", ja: "ルート比較", en: "Compare Routes")
            let guideFont = routeGuideButton.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let iconW = routeGuideButton.image?.size.width ?? 14
            let guideW = pillMetrics(title: guideTitle, font: guideFont, iconWidth: iconW, minW: 84, maxW: 136)
            let maxXAllowed: CGFloat
            if showUpdatePill {
                let info = updatePillAppearance(compact: true)
                let updFont = updatePillButton.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
                let updW = pillMetrics(title: info.title, font: updFont, iconWidth: 14, minW: 60, maxW: 108)
                maxXAllowed = rightLimit - updW - gap
            } else {
                maxXAllowed = rightLimit
            }
            let guideX = min(maxXAllowed - guideW, cursorX + gap)
            routeGuideButton.frame = NSRect(x: guideX.rounded(), y: 80, width: guideW.rounded(), height: 20)
            cursorX = routeGuideButton.frame.maxX
        }

        let wasHidden = updatePillButton.isHidden
        updatePillButton.isHidden = !showUpdatePill
        updatePillButton.isEnabled = overlay == nil && showUpdatePill
        if showUpdatePill {
            let info = updatePillAppearance(compact: showRouteGuide)
            updatePillButton.updateAppearance(title: info.title, symbol: info.symbol, symbolTint: info.tint)
            updatePillButton.toolTip = info.tooltip
            let updFont = updatePillButton.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let iconW = updatePillButton.image?.size.width ?? 14
            let updW = pillMetrics(title: info.title, font: updFont, iconWidth: iconW, minW: 60, maxW: 122)
            let updX = min(rightLimit - updW, cursorX + gap)
            updatePillButton.frame = NSRect(x: updX.rounded(), y: 80, width: updW.rounded(), height: 20)
            if wasHidden {
                GlassMotion.enter(updatePillButton, scale: 0.96, drop: 3)
            }
        }
    }

    private func handleUpdateStateChanged() {
        if let state, !checking {
            let badgeTint: NSColor = (state.snapshot.probes.pepGcc == "CN" || state.snapshot.probes.pepGcc == nil)
                ? .systemOrange
                : (state.snapshot.regionClass.isChinaMainland ? .controlAccentColor : .systemGreen)
            let upperW = computeStatusBadgeMaxWidth(
                showRouteGuide: state.shouldOfferAIRouteGuide,
                showUpdatePill: updater.shouldShowHeaderPill
            )
            lastStatusBadgeWidth = statusBadge?.update(text: state.compactStatusChipText, tint: badgeTint, width: 110...upperW) ?? lastStatusBadgeWidth
        }
        layoutStatusRow()
        if updateModalActive {
            renderUpdateModal()
        }
    }

    func openUpdateModal(triggerCheck: Bool) {
        guard !busyOperation && !updater.isBusyInstalling else { NSSound.beep(); return }
        if triggerCheck || updater.state == .idle {
            switch updater.state {
            case .checking, .downloading, .installing:
                break
            default:
                updater.checkForUpdates(silent: false)
            }
        }
        updateModalActive = true
        renderUpdateModal()
    }

    private func currentUpdateStuckReason() -> AppUpdateStuckReason? {
        #if LAUNCHPAD_TEST
        if let override = testStuckReasonOverride { return override }
        return nil
        #else
        return AppBundleUpdater.stuckReason(for: AppBundleUpdater.currentBundleURL())
        #endif
    }

    private func formatByteCount(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        }
        let kb = max(1.0, Double(bytes) / 1024.0)
        return String(format: "%.0f KB", kb)
    }

    private func formatDownloadDetail(step: AppUpdateStep, done: Int64, total: Int64, speed: Double) -> String {
        switch step {
        case .verifyingChecksum:
            return L("正在核对 GitHub 官方 SHA-256 校验值…", ja: "GitHub 公式 SHA-256 を検証中…", en: "Checking official GitHub SHA-256 checksum…")
        case .unpackingAndVerifying:
            return L("正在解压 .zip 并验证签名与完整性…", ja: "アーカイブを展開しコード署名を検証中…", en: "Unpacking archive & verifying code signature…")
        case .switchingToAPIRoute:
            return L("保留已下载进度，通过 api.github.com 续传…", ja: "取得済みデータを保持し api.github.com で再開中…", en: "Resuming existing bytes via api.github.com…")
        case .retrying, .downloading:
            var parts: [String] = []
            if total > 0 {
                let pct = min(100, Int((Double(done) * 100.0 / Double(total)).rounded()))
                parts.append("\(pct)%")
                parts.append("\(formatByteCount(done)) / \(formatByteCount(total))")
            } else if done > 0 {
                parts.append(formatByteCount(done))
            }
            if speed >= 1024 {
                parts.append("\(formatByteCount(Int64(speed)))/s")
            }
            return parts.isEmpty ? L("正在建立加密连接…", ja: "HTTPS 接続を確立中…", en: "Establishing HTTPS connection…") : parts.joined(separator: " · ")
        }
    }

    private func renderKindKey(for updateState: AppUpdateState) -> String {
        switch updateState {
        case .idle, .checking: return "checking"
        case .upToDate(let v, _): return "upToDate:\(v)"
        case .available(let r): return "available:\(r.version):\(r.checksumTrustedByGitHub):\(currentUpdateStuckReason().map { "\($0)" } ?? "ok")"
        case .downloading(let r, _, _, _, _): return "downloading:\(r.version)"
        case .readyToInstall(let r, _, _): return "ready:\(r.version)"
        case .installing(let r): return "installing:\(r.version)"
        case .failed(let msg, let r, let m, let rd): return "failed:\(msg):\(r?.version ?? ""):\(m ?? ""):\(rd)"
        }
    }

    private func renderUpdateModal() {
        let curState = updater.state
        let kindKey = renderKindKey(for: curState)

        // Smooth in-place progress bar update during active download (zero overlay flicker)
        if case .downloading(_, let step, let done, let total, let speed) = curState,
           updateModalActive,
           updateModalRenderedKind == kindKey,
           let bar = updateProgressBar,
           let stepLbl = updateProgressStepLabel,
           let detailLbl = updateProgressDetailLabel {
            stepLbl.stringValue = step.localizedLabel
            detailLbl.stringValue = formatDownloadDetail(step: step, done: done, total: total, speed: speed)
            if case .downloading = step, total > 0 {
                if bar.isIndeterminate {
                    bar.stopAnimation(nil)
                    bar.isIndeterminate = false
                }
                bar.maxValue = Double(total)
                bar.doubleValue = Double(min(done, total))
            } else if !bar.isIndeterminate {
                bar.isIndeterminate = true
                bar.startAnimation(nil)
            }
            return
        }

        let mirrorActive = !updater.mirrorPrefix.isEmpty
        let mirrorBtnTitle = mirrorActive
            ? L("镜像已启用", ja: "ミラー有効", en: "Mirror On")
            : L("加速镜像", ja: "ミラー設定", en: "Mirror")

        func attachAutoCheckAndMirrorRow(in body: FlippedView, y: CGFloat, modalW: CGFloat, includeSkipFor release: AppUpdateRelease? = nil) {
            let checkBox = ClosureCheckBox(
                title: L("启动时自动检查更新", ja: "起動時に自動確認", en: "Check on launch"),
                on: updater.autoCheckEnabled
            )
            checkBox.onToggle = { [weak self] on in
                self?.updater.autoCheckEnabled = on
            }
            body.place(checkBox, 22, y + 2, 186, 20)

            var rightX = modalW - 22
            if let release {
                let skipTitle = L("忽略此版本", ja: "スキップ", en: "Skip Version")
                let skipW: CGFloat = AppLanguageManager.current == .en ? 92 : 84
                let skipBtn = ClosureSmallButton(title: skipTitle) { [weak self] in
                    self?.updater.skipCurrentAvailableVersion()
                    self?.dismissOverlay()
                }
                skipBtn.toolTip = L("不再在主界面顶部提醒 v\(release.version)", ja: "v\(release.version) の通知バッジを非表示にします", en: "Hide header update pill for v\(release.version)")
                rightX -= skipW
                body.place(skipBtn, rightX, y, skipW, 24)
                rightX -= 8
            }

            let mirrorW: CGFloat = mirrorActive ? 98 : 88
            let mirrorBtn = ClosureSmallButton(
                title: mirrorBtnTitle,
                symbol: mirrorActive ? "checkmark.circle.fill" : "network",
                toolTip: L("可选：配置自备 https:// GitHub 加速镜像前缀（留空直连）", ja: "任意：カスタム https:// GitHub ミラーを設定（空欄で直結）", en: "Optional: configure a custom https:// GitHub mirror prefix")
            ) { [weak self] in
                self?.showUpdateMirrorModal()
            }
            rightX -= mirrorW
            body.place(mirrorBtn, rightX, y, mirrorW, 24)
        }

        let modalW: CGFloat = 468
        switch curState {
        case .idle, .checking:
            let body = presentPopover(width: modalW, height: 214)
            updateModalActive = true
            updateModalRenderedKind = kindKey
            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .medium))
            emblem.contentTintColor = .controlAccentColor
            body.place(emblem, (modalW - 44) / 2, 24, 44, 44)
            GlassMotion.breathe(emblem.layer, active: true)
            body.addText(L("正在检查新版本…", ja: "アップデートを確認中…", en: "Checking for Updates…"), 24, 78, modalW - 48, 24, size: 17, weight: .semibold)
            body.addText(
                L("当前版本 v\(updater.currentVersion) · 正在连接 GitHub Releases", ja: "現在 v\(updater.currentVersion) · GitHub Releases へ接続中", en: "Current v\(updater.currentVersion) · Checking GitHub Releases"),
                24, 108, modalW - 48, 22, size: 12.5, secondary: true
            )
            body.place(LaunchActionButton(L("关闭", ja: "閉じる", en: "Close")) { [weak self] _ in
                self?.dismissOverlay()
            }, (modalW - 136) / 2, 158, 136, 34)

        case .upToDate(let currentVer, _):
            let body = presentPopover(width: modalW, height: 238)
            updateModalActive = true
            updateModalRenderedKind = kindKey
            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "checkmark.seal.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .medium))
            emblem.contentTintColor = .systemGreen
            body.place(emblem, (modalW - 44) / 2, 20, 44, 44)
            body.addText(
                L("已是最新版本 v\(currentVer)", ja: "最新バージョンです（v\(currentVer)）", en: "You're Up to Date (v\(currentVer))"),
                22, 72, modalW - 44, 24, size: 17, weight: .semibold
            )
            body.addText(
                L("当前已运行 GitHub 最新正式版，所有配置与还原备份均完好。", ja: "GitHub の最新リリースを使用中です。", en: "Running the latest official GitHub release."),
                22, 102, modalW - 44, 24, size: 12.5, secondary: true
            )
            attachAutoCheckAndMirrorRow(in: body, y: 144, modalW: modalW)
            body.place(LaunchActionButton(L("重新检查", ja: "再確認", en: "Check Again")) { [weak self] _ in
                self?.updater.checkForUpdates(silent: false)
            }, 34, 184, 190, 34)
            body.place(LaunchActionButton(L("好的", ja: "OK", en: "OK"), primary: true) { [weak self] _ in
                self?.dismissOverlay()
            }, 244, 184, 190, 34)

        case .available(let release):
            let stuck = currentUpdateStuckReason()
            let body = presentPopover(width: modalW, height: 336)
            updateModalActive = true
            updateModalRenderedKind = kindKey

            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 32, weight: .semibold))
            emblem.contentTintColor = .systemBlue
            body.place(emblem, 20, 16, 40, 40)

            body.addText(
                L("发现新版本 v\(release.version)", ja: "新バージョン v\(release.version)", en: "Update Available · v\(release.version)"),
                68, 15, modalW - 104, 24, size: 17, weight: .bold, alignment: .left
            )
            var metaParts = ["v\(updater.currentVersion) → v\(release.version)"]
            if let sz = release.zipAsset?.size, sz > 0 { metaParts.append(formatByteCount(sz)) }
            if release.checksumTrustedByGitHub {
                metaParts.append(L("SHA-256 校验", ja: "SHA-256 検証", en: "SHA-256 Verified"))
            } else {
                metaParts.append(L("经镜像探测", ja: "ミラー検出", en: "Mirror Discovery"))
            }
            let subLbl = body.addText(metaParts.joined(separator: " · "), 68, 40, modalW - 92, 18, size: 11.5, secondary: true, alignment: .left)
            subLbl.lineBreakMode = .byTruncatingTail
            subLbl.maximumNumberOfLines = 1

            if let stuck {
                let warnCard = FeedbackCardView(cornerRadius: 12, tone: .neutral)
                body.place(warnCard, 20, 68, modalW - 40, 74)
                let warnText = NSTextField(wrappingLabelWithString: stuck.localizedGuidance)
                warnText.font = .systemFont(ofSize: 11.5, weight: .medium)
                warnText.textColor = .systemOrange
                warnText.isSelectable = false
                warnCard.place(warnText, 12, 10, modalW - 64, 54)

                let scroll = body.place(NSScrollView(), 20, 150, modalW - 40, 78)
                let tv = makeDocumentTextView(in: scroll)
                tv.font = .systemFont(ofSize: 11.5)
                tv.string = release.notes.isEmpty
                    ? L("点击下方前往发布页下载新版 DMG，拖入「应用程序」文件夹即可自动更新。", ja: "リリースページから最新版 DMG をダウンロードし、「アプリケーション」へ配置してください。", en: "Download the latest DMG from GitHub and move it to /Applications.")
                    : release.notes
            } else if !release.checksumTrustedByGitHub {
                let warnCard = FeedbackCardView(cornerRadius: 12, tone: .neutral)
                body.place(warnCard, 20, 68, modalW - 40, 160)
                let warnText = NSTextField(wrappingLabelWithString: AppUpdateError.untrustedMirrorOnly.localizedDescription)
                warnText.font = .systemFont(ofSize: 12, weight: .regular)
                warnText.textColor = .systemOrange
                warnText.isSelectable = false
                warnCard.place(warnText, 14, 16, modalW - 68, 128)
            } else {
                let scroll = body.place(NSScrollView(), 20, 68, modalW - 40, 160)
                scroll.wantsLayer = true
                scroll.layer?.cornerRadius = 10
                scroll.layer?.cornerCurve = .continuous
                let tv = makeDocumentTextView(in: scroll)
                tv.font = .systemFont(ofSize: 12)
                tv.string = release.notes.isEmpty
                    ? L("本次版本包含功能改进与问题修复，已完成 SHA-256 发布校验。", ja: "このリリースには機能改善と不具合修正が含まれています。", en: "This release includes improvements and bug fixes.")
                    : release.notes
            }

            attachAutoCheckAndMirrorRow(in: body, y: 238, modalW: modalW, includeSkipFor: release)

            if let stuck {
                if stuck == .translocated || stuck == .readOnlyVolume {
                    body.place(LaunchActionButton(L("打开「应用程序」", ja: "アプリフォルダを開く", en: "Open Applications"), symbol: "folder") { [weak self] _ in
                        self?.openExternalURL("file:///Applications")
                    }, 22, 280, 198, 34)
                    body.place(LaunchActionButton(L("前往发布页下载", ja: "リリースページを開く", en: "Open Release Page"), symbol: "safari", primary: true) { [weak self] _ in
                        self?.openExternalURL(release.releasePageURL)
                        self?.dismissOverlay()
                    }, 232, 280, 214, 34)
                } else {
                    body.place(LaunchActionButton(L("关闭", ja: "閉じる", en: "Close")) { [weak self] _ in
                        self?.dismissOverlay()
                    }, 22, 280, 198, 34)
                    body.place(LaunchActionButton(L("前往发布页下载", ja: "リリースページを開く", en: "Open Release Page"), symbol: "safari", primary: true) { [weak self] _ in
                        self?.openExternalURL(release.releasePageURL)
                        self?.dismissOverlay()
                    }, 232, 280, 214, 34)
                }
            } else if !release.checksumTrustedByGitHub {
                body.place(LaunchActionButton(L("前往发布页下载", ja: "リリースページを開く", en: "Open Release Page"), symbol: "safari") { [weak self] _ in
                    self?.openExternalURL(release.releasePageURL)
                    self?.dismissOverlay()
                }, 22, 280, 200, 34)
                body.place(LaunchActionButton(L("直连 GitHub 重试", ja: "GitHub 直結で再試行", en: "Retry Direct"), symbol: "arrow.clockwise", primary: true) { [weak self] _ in
                    self?.updater.checkForUpdates(silent: false)
                }, 234, 280, 212, 34)
            } else {
                body.place(LaunchActionButton(L("浏览器下载", ja: "ブラウザで開く", en: "Release Page"), symbol: "safari") { [weak self] _ in
                    self?.openExternalURL(release.releasePageURL)
                    self?.dismissOverlay()
                }, 22, 280, 176, 34)
                body.place(LaunchActionButton(L("立即下载并更新", ja: "ダウンロードして更新", en: "Download & Update"), symbol: "arrow.down.circle.fill", primary: true) { [weak self] _ in
                    self?.updater.startDownloadAndStage(release: release)
                }, 210, 280, 236, 34)
            }

        case .downloading(let release, let step, let done, let total, let speed):
            let body = presentPopover(width: modalW, height: 224, allowDismiss: false)
            updateModalActive = true
            updateModalRenderedKind = kindKey

            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 32, weight: .semibold))
            emblem.contentTintColor = .systemBlue
            body.place(emblem, 20, 18, 40, 40)

            body.addText(
                L("正在更新至 v\(release.version)", ja: "v\(release.version) へ更新中", en: "Updating to v\(release.version)"),
                68, 17, modalW - 92, 24, size: 17, weight: .bold, alignment: .left
            )
            let stepLbl = body.addText(step.localizedLabel, 68, 42, modalW - 92, 18, size: 12, secondary: true, alignment: .left)
            stepLbl.lineBreakMode = .byTruncatingTail
            stepLbl.maximumNumberOfLines = 1

            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.minValue = 0
            if case .downloading = step, total > 0 {
                bar.isIndeterminate = false
                bar.maxValue = Double(total)
                bar.doubleValue = Double(min(done, total))
            } else {
                bar.isIndeterminate = true
                bar.startAnimation(nil)
            }
            body.place(bar, 24, 92, modalW - 48, 18)

            let detailLbl = body.addText(
                formatDownloadDetail(step: step, done: done, total: total, speed: speed),
                24, 118, modalW - 48, 20, size: 11.5, secondary: true, alignment: .center
            )
            detailLbl.lineBreakMode = .byTruncatingTail
            detailLbl.maximumNumberOfLines = 1

            updateProgressBar = bar
            updateProgressStepLabel = stepLbl
            updateProgressDetailLabel = detailLbl

            body.place(LaunchActionButton(L("取消下载", ja: "キャンセル", en: "Cancel")) { [weak self] _ in
                self?.updater.cancelDownload()
            }, (modalW - 148) / 2, 166, 148, 34)

        case .readyToInstall(let release, _, _):
            let body = presentPopover(width: modalW, height: 242)
            updateModalActive = true
            updateModalRenderedKind = kindKey

            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .semibold))
            emblem.contentTintColor = .systemGreen
            body.place(emblem, (modalW - 44) / 2, 18, 44, 44)

            body.addText(
                L("v\(release.version) 已验证就绪", ja: "v\(release.version) の準備が完了", en: "v\(release.version) Ready to Install"),
                22, 68, modalW - 44, 24, size: 17, weight: .bold
            )
            body.addText(
                L(
                    "已完成 SHA-256 完整性与代码签名校验。点击下方将原子替换并自动重启（现有设置与系统还原备份完整保留；选「稍后重启」也会在下次退出时自动更新）。",
                    ja: "SHA-256 とコード署名検証が完了しました。下のボタンで自動置換して再起動します（設定やバックアップは保持されます）。",
                    en: "SHA-256 & code signature verified. Click below to swap atomically and relaunch (settings & system backups preserved; choosing Later installs on quit)."
                ),
                24, 98, modalW - 48, 66, size: 12, secondary: true
            )

            body.place(LaunchActionButton(L("稍后重启", ja: "あとで再起動", en: "Later")) { [weak self] _ in
                self?.dismissOverlay()
            }, 24, 184, 188, 34)
            body.place(LaunchActionButton(L("立即重启并更新", ja: "再起動して更新", en: "Restart & Update"), symbol: "arrow.clockwise.circle.fill", primary: true) { [weak self] _ in
                self?.triggerInstallAndRestart()
            }, 224, 184, 220, 34)

        case .installing(let release):
            showBusyModal(
                title: L("正在安装 v\(release.version)…", ja: "v\(release.version) を適用中…", en: "Installing v\(release.version)…"),
                detail: L("正在安全替换应用包并准备自动重新打开…", ja: "アプリを安全に置換し再起動を準備中…", en: "Replacing app bundle safely and preparing relaunch…")
            )
            updateModalActive = true
            updateModalRenderedKind = kindKey

        case .failed(let message, let release, _, let canRetryDirect):
            let body = presentPopover(width: modalW, height: 266)
            updateModalActive = true
            updateModalRenderedKind = kindKey

            let emblem = NSImageView()
            emblem.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
            emblem.contentTintColor = .systemOrange
            body.place(emblem, (modalW - 44) / 2, 16, 44, 42)

            body.addText(L("自动更新未完成", ja: "アップデートに失敗しました", en: "Update Failed"), 22, 62, modalW - 44, 24, size: 17, weight: .semibold)
            body.addText(message, 24, 90, modalW - 48, 72, size: 12, secondary: true)

            attachAutoCheckAndMirrorRow(in: body, y: 172, modalW: modalW)

            let releaseURL = release?.releasePageURL ?? AppUpdateClient.releasesPageURL
            body.place(LaunchActionButton(L("前往发布页", ja: "リリースページ", en: "Releases Page"), symbol: "safari") { [weak self] _ in
                self?.openExternalURL(releaseURL)
                self?.dismissOverlay()
            }, 24, 212, 188, 34)

            if canRetryDirect {
                body.place(LaunchActionButton(L("直连 GitHub 重试", ja: "GitHub 直結で再試行", en: "Retry Direct"), symbol: "arrow.clockwise", primary: true) { [weak self] _ in
                    guard let self else { return }
                    if let release {
                        self.updater.startDownloadAndStage(release: release, bypassMirror: true)
                    } else {
                        self.updater.checkForUpdates(silent: false)
                    }
                }, 224, 212, 220, 34)
            } else {
                body.place(LaunchActionButton(L("重试", ja: "再試行", en: "Retry"), symbol: "arrow.clockwise", primary: true) { [weak self] _ in
                    guard let self else { return }
                    if let release {
                        self.updater.startDownloadAndStage(release: release)
                    } else {
                        self.updater.checkForUpdates(silent: false)
                    }
                }, 224, 212, 220, 34)
            }
        }
    }

    private func showUpdateMirrorModal() {
        let modalW: CGFloat = 468
        let body = presentPopover(width: modalW, height: 228)
        updateModalActive = false

        body.addText(
            L("配置 GitHub 加速镜像（可选）", ja: "GitHub ミラー設定（任意）", en: "Custom GitHub Mirror (Optional)"),
            22, 18, modalW - 44, 24, size: 16.5, weight: .bold, alignment: .left
        )
        body.addText(
            L(
                "仅用于加速下载 GitHub 更新包，仍严格校验 GitHub 官方 SHA-256；留空即直连 GitHub。",
                ja: "ダウンロード高速化のみに使用し、GitHub 公式 SHA-256 で厳格検証します。空欄で直結。",
                en: "Used only to speed up GitHub archive downloads; GitHub's SHA-256 is still strictly verified. Leave blank for direct."
            ),
            22, 46, modalW - 44, 34, size: 11.5, secondary: true, alignment: .left
        )

        let field = NSTextField(string: updater.mirrorPrefix)
        field.placeholderString = "https://mirror.example/"
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.bezelStyle = .roundedBezel
        body.place(field, 22, 92, modalW - 44, 26)

        let errorLbl = body.addText("", 22, 124, modalW - 44, 34, size: 11.5, alignment: .left)
        errorLbl.textColor = .systemRed

        body.place(LaunchActionButton(L("返回", ja: "戻る", en: "Back")) { [weak self] _ in
            self?.openUpdateModal(triggerCheck: false)
        }, 22, 174, 114, 34)
        body.place(LaunchActionButton(L("恢复直连", ja: "直結に戻す", en: "Use Direct")) { [weak self] _ in
            self?.updater.mirrorPrefix = ""
            self?.openUpdateModal(triggerCheck: false)
        }, 148, 174, 138, 34)
        body.place(LaunchActionButton(L("保存", ja: "保存", en: "Save"), primary: true) { [weak self] _ in
            guard let self else { return }
            switch AppUpdateMirror.normalizeAndValidate(field.stringValue) {
            case .success(let normalized):
                self.updater.mirrorPrefix = normalized
                self.openUpdateModal(triggerCheck: false)
            case .failure(let err):
                errorLbl.stringValue = err.localizedDescription
            }
        }, 298, 174, 148, 34)
        window.makeFirstResponder(field)
    }

    private func triggerInstallAndRestart() {
        guard !busyOperation else { NSSound.beep(); return }
        updater.installAndRestart { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.terminatingForUpdate = true
                #if !LAUNCHPAD_TEST
                NSApp.terminate(nil)
                #endif
            case .failure:
                if !self.updateModalActive {
                    self.openUpdateModal(triggerCheck: false)
                }
            }
        }
    }
}

#if !LAUNCHPAD_TEST
@main enum MacOverseasMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
