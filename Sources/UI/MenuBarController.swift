import AppKit
import Foundation
import SwiftUI

final class MenuBarController: NSObject, NSPopoverDelegate, ClipboardMonitorDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let popoverVM = MenuBarPopoverViewModel()
    private let configStore: ConfigStore
    private let scanner: ScannerService
    private let appDiscovery: AppDiscovery
    private let monitor: ClipboardMonitor
    private let auditLogger: AuditLogger
    private let alertController = DiffAlertPanelController()

    var onOpenMainWindow: (() -> Void)?
    var onDataUpdated: (() -> Void)?

    private var alertResetWorkItem: DispatchWorkItem?
    private var globalClickMonitor: Any?
    private var popoverCountdownTimer: Timer?
    private var lastEventSummaryProvider: (() -> String)? = nil

    convenience init(services: AppServices) {
        self.init(
            configStore: services.configStore,
            scanner: services.scanner,
            appDiscovery: services.appDiscovery,
            monitor: services.monitor,
            auditLogger: services.auditLogger
        )
    }

    init(
        configStore: ConfigStore,
        scanner: ScannerService,
        appDiscovery: AppDiscovery,
        monitor: ClipboardMonitor,
        auditLogger: AuditLogger
    ) {
        self.configStore = configStore
        self.scanner = scanner
        self.appDiscovery = appDiscovery
        self.monitor = monitor
        self.auditLogger = auditLogger

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.popover = NSPopover()
        super.init()

        self.popover.behavior = .transient
        self.popover.animates = true
        self.popover.delegate = self
        let hostingController = NSHostingController(rootView: MenuBarPopoverView(vm: popoverVM))
        if #available(macOS 13.0, *) {
            hostingController.sizingOptions = [.preferredContentSize]
        }
        self.popover.contentViewController = hostingController

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        wirePopoverActions()
        self.monitor.delegate = self

        setMenuBarVisible(configStore.config.showMenuBarIcon)
        syncPopoverModel()
    }

    deinit {
        stopGlobalClickMonitor()
        stopPopoverCountdownTimer()
    }

    func setMenuBarVisible(_ visible: Bool) {
        if !visible && popover.isShown {
            closePopover()
        }
        statusItem.isVisible = visible
        if visible {
            updateStatusIcon(state: monitor.isPaused ? .paused : .active)
        }
    }

    func refreshIconFromState() {
        setMenuBarVisible(configStore.config.showMenuBarIcon)
        if configStore.config.showMenuBarIcon {
            updateStatusIcon(state: monitor.isPaused ? .paused : .active)
        }
        syncPopoverModel()
    }

    func triggerTestPopup() {
        guard !monitor.isPromptCurrentlyActive else {
            closePopover()
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        closePopover()
        monitor.setPromptActive(true)
        let sample = L10n.t(
            "测试文本：手机号 13812345678，API Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456",
            "Sample text: Phone 13812345678, API Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456"
        )
        let result = scanner.scan(sample, checkHotReload: false)
        flashAlertIcon()
        alertController.present(
            appName: L10n.t("沙盒模拟 (ChatGPT)", "Sandbox Preview (ChatGPT)"),
            appBundleID: "com.openai.chat",
            originalText: sample,
            result: result
        ) { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .replaceWithRedacted:
                self.lastEventSummaryProvider = { L10n.t("测试弹窗：已选择替换为脱敏文本", "Test popup: Kept redacted text") }
            case .allowOnce:
                self.lastEventSummaryProvider = { L10n.t("测试弹窗：已选择本次放行原文", "Test popup: Allowed original once") }
            case .pauseFiveMinutes:
                self.monitor.pauseFor(seconds: 300)
                self.lastEventSummaryProvider = { L10n.t("已暂停防护 5 分钟", "Paused protection for 5 min") }
            }
            self.monitor.setPromptActive(false)
            self.refreshIconFromState()
            self.onDataUpdated?()
        }
    }

    // MARK: - Popover Lifecycle

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    private func openPopover() {
        guard let button = statusItem.button else { return }
        syncPopoverModel()

        if let hostingController = popover.contentViewController as? NSHostingController<MenuBarPopoverView> {
            hostingController.view.layoutSubtreeIfNeeded()
            if #available(macOS 13.0, *) {
                let targetSize = hostingController.sizeThatFits(in: CGSize(width: 296, height: 800))
                if targetSize.width > 0, targetSize.height > 0 {
                    popover.contentSize = targetSize
                }
            } else {
                let fitting = hostingController.view.fittingSize
                if fitting.width > 0, fitting.height > 0 {
                    popover.contentSize = fitting
                }
            }
        }

        // NSStatusBarButton uses flipped coordinates (origin at top-left), so .maxY is its bottom edge below the menu bar.
        let preferredEdge: NSRectEdge = button.isFlipped ? .maxY : .minY
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: preferredEdge)
        popover.contentViewController?.view.window?.makeKey()
        startGlobalClickMonitor()
        syncPopoverCountdownTimer()
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        stopGlobalClickMonitor()
        stopPopoverCountdownTimer()
    }

    private func startGlobalClickMonitor() {
        stopGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if self?.popover.isShown == true {
                self?.closePopover()
            }
        }
    }

    private func stopGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func syncPopoverCountdownTimer() {
        let needTimer = popover.isShown && monitor.remainingPauseSeconds > 0
        if needTimer {
            guard popoverCountdownTimer == nil else { return }
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.syncPopoverModel()
                if self.monitor.remainingPauseSeconds == 0 {
                    self.stopPopoverCountdownTimer()
                }
            }
            t.tolerance = 0.25
            RunLoop.main.add(t, forMode: .common)
            popoverCountdownTimer = t
        } else {
            stopPopoverCountdownTimer()
        }
    }

    private func stopPopoverCountdownTimer() {
        popoverCountdownTimer?.invalidate()
        popoverCountdownTimer = nil
    }

    private func syncPopoverModel() {
        popoverVM.isEnabled = configStore.config.enabled
        popoverVM.remainingPauseSeconds = monitor.remainingPauseSeconds
        popoverVM.mode = configStore.config.mode
        popoverVM.monitoredAppCount = configStore.config.monitoredApps.count
        popoverVM.ruleCount = scanner.ruleEngine.compiledRules.count
        popoverVM.externalRulesLoaded = scanner.ruleEngine.externalRulesLoaded
        popoverVM.lastEventSummary = lastEventSummaryProvider?() ?? ""
    }

    private func wirePopoverActions() {
        popoverVM.onToggleEnabled = { [weak self] enabled in
            guard let self = self else { return }
            if enabled {
                self.monitor.resumeNow()
            } else {
                self.configStore.setEnabled(false)
                self.monitor.notifyConfigurationChanged()
            }
            self.refreshIconFromState()
            self.syncPopoverCountdownTimer()
            self.onDataUpdated?()
        }

        popoverVM.onTogglePause5Min = { [weak self] in
            guard let self = self else { return }
            if self.monitor.remainingPauseSeconds > 0 {
                self.monitor.resumeNow()
            } else {
                self.monitor.pauseFor(seconds: 300)
            }
            self.refreshIconFromState()
            self.syncPopoverCountdownTimer()
            self.onDataUpdated?()
        }

        popoverVM.onSelectMode = { [weak self] mode in
            guard let self = self else { return }
            self.configStore.setMode(mode)
            self.syncPopoverModel()
            self.onDataUpdated?()
        }

        popoverVM.onTestPopup = { [weak self] in
            self?.triggerTestPopup()
        }

        popoverVM.onReloadRules = { [weak self] in
            guard let self = self else { return }
            self.scanner.reloadRules()
            let count = self.scanner.ruleEngine.compiledRules.count
            self.lastEventSummaryProvider = { L10n.t("已重新加载 \(count) 条规则", "Reloaded \(count) rules") }
            self.syncPopoverModel()
            self.onDataUpdated?()
        }

        popoverVM.onHideMenuBarIcon = { [weak self] in
            guard let self = self else { return }
            self.configStore.setShowMenuBarIcon(false)
            self.setMenuBarVisible(false)
            self.onDataUpdated?()
        }

        popoverVM.onOpenConfigDir = { [weak self] in
            guard let self = self else { return }
            self.closePopover()
            NSWorkspace.shared.open(self.configStore.configURL.deletingLastPathComponent())
        }

        popoverVM.onOpenLogDir = { [weak self] in
            guard let self = self else { return }
            self.closePopover()
            NSWorkspace.shared.open(self.auditLogger.logFileURL.deletingLastPathComponent())
        }

        popoverVM.onOpenMainWindow = { [weak self] in
            self?.closePopover()
            self?.onOpenMainWindow?()
        }

        popoverVM.onQuit = { [weak self] in
            guard let self = self else { return }
            self.closePopover()
            self.stopGlobalClickMonitor()
            self.stopPopoverCountdownTimer()
            self.monitor.stop()
            self.configStore.flushPendingSaves()
            // Truly terminate the process (does not revert to silent background mode).
            NSApp.terminate(nil)
        }
    }

    // MARK: - Status Icon

    private func updateStatusIcon(state: MenuBarIconState) {
        guard let button = statusItem.button else { return }
        button.image = IconLoader.menuBarIcon(for: state)
        button.imagePosition = .imageOnly
        switch state {
        case .active:
            button.toolTip = L10n.t("PrivacyGuard — 防护中", "PrivacyGuard — Active")
        case .paused:
            button.toolTip = L10n.t("PrivacyGuard — 已暂停", "PrivacyGuard — Paused")
        case .alert:
            button.toolTip = L10n.t("PrivacyGuard — 已拦截敏感信息", "PrivacyGuard — Sensitive Data Intercepted")
        }
    }

    private func flashAlertIcon() {
        alertResetWorkItem?.cancel()
        updateStatusIcon(state: .alert)
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.updateStatusIcon(state: self.monitor.isPaused ? .paused : .active)
        }
        alertResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    // MARK: - ClipboardMonitorDelegate

    func monitorDidChangeState(_ monitor: ClipboardMonitor) {
        refreshIconFromState()
        syncPopoverCountdownTimer()
        onDataUpdated?()
    }

    func monitorDidDetectSensitiveContent(
        _ monitor: ClipboardMonitor,
        originalText: String,
        result: ScanResult,
        appName: String,
        appBundleID: String
    ) {
        flashAlertIcon()
        lastEventSummaryProvider = { L10n.t("\(appName)：\(result.summaryDescription)", "\(appName): \(result.summaryDescription)") }
        syncPopoverModel()

        alertController.present(
            appName: appName,
            appBundleID: appBundleID,
            originalText: originalText,
            result: result
        ) { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .replaceWithRedacted:
                self.monitor.confirmRedacted(
                    redactedText: result.redactedText,
                    result: result,
                    appBundleID: appBundleID,
                    appName: appName
                )
                self.lastEventSummaryProvider = { L10n.t("已脱敏（\(appName)）：\(result.summaryDescription)", "Redacted (\(appName)): \(result.summaryDescription)") }
            case .allowOnce:
                self.monitor.restoreAndAllowOnce(
                    originalText: originalText,
                    result: result,
                    appBundleID: appBundleID,
                    appName: appName
                )
                self.lastEventSummaryProvider = { L10n.t("已放行（\(appName)）：\(result.summaryDescription)", "Allowed (\(appName)): \(result.summaryDescription)") }
            case .pauseFiveMinutes:
                self.monitor.restoreOriginalText(originalText)
                self.monitor.pauseFor(seconds: 300)
                self.lastEventSummaryProvider = { L10n.t("已暂停防护 5 分钟", "Paused protection for 5 min") }
            }
            self.monitor.setPromptActive(false)
            self.syncPopoverModel()
            self.onDataUpdated?()
        }
    }

    func monitorDidSilentRedact(
        _ monitor: ClipboardMonitor,
        result: ScanResult,
        appName: String,
        appBundleID: String
    ) {
        flashAlertIcon()
        lastEventSummaryProvider = { L10n.t("静默脱敏（\(appName)）：\(result.summaryDescription)", "Silent Redact (\(appName)): \(result.summaryDescription)") }
        syncPopoverModel()
        onDataUpdated?()
    }
}
