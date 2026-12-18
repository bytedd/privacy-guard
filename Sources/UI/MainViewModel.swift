import AppKit
import Foundation
import ServiceManagement
import SwiftUI

// MARK: - Shared Status Presentation (Single Source of Truth for Main Window & Menu Bar)

struct GuardStatusPresentation {
    let isEnabled: Bool
    let remainingPauseSeconds: Int

    var isGuardActive: Bool {
        isEnabled && remainingPauseSeconds == 0
    }

    var symbol: String {
        if !isEnabled { return "shield.slash.fill" }
        if remainingPauseSeconds > 0 { return "pause.circle.fill" }
        return "checkmark.shield.fill"
    }

    var color: Color {
        if !isEnabled { return .red }
        if remainingPauseSeconds > 0 { return .orange }
        return .green
    }

    func text(compact: Bool = false) -> String {
        if !isEnabled {
            return L10n.t("防护已关闭", "Protection Off")
        }
        if remainingPauseSeconds > 0 {
            let m = remainingPauseSeconds / 60
            let s = remainingPauseSeconds % 60
            if compact {
                return L10n.isEnglish
                    ? String(format: "Paused (%d:%02d left)", m, s)
                    : String(format: "已暂停（剩余 %d:%02d）", m, s)
            }
            return L10n.isEnglish
                ? String(format: "Paused · %d:%02d left", m, s)
                : String(format: "已暂停 · 剩余 %d:%02d", m, s)
        }
        return compact
            ? L10n.t("实时防护中", "Real-Time Protection")
            : L10n.t("实时防护中", "Real-Time Protection Active")
    }
}

// MARK: - Navigation & Row Models

enum MainTab: String, CaseIterable, Identifiable {
    case general
    case apps
    case rules
    case logs
    case sandbox

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return L10n.t("通用设置", "General")
        case .apps: return L10n.t("监控应用", "Monitored Apps")
        case .rules: return L10n.t("敏感规则", "Detection Rules")
        case .logs: return L10n.t("审计日志", "Audit Logs")
        case .sandbox: return L10n.t("沙盒演示", "Live Sandbox")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .apps: return "app.badge.checkmark"
        case .rules: return "shield.lefthalf.filled"
        case .logs: return "clock.arrow.circlepath"
        case .sandbox: return "wand.and.stars"
        }
    }

    static let coreTabs: [MainTab] = [.general, .apps, .rules, .logs]
}

struct AppRowItem: Identifiable {
    let id: String
    let name: String
    let bundleID: String
    let icon: NSImage?
    let isRunning: Bool
    let isMonitored: Bool
}

struct RuleRowItem: Identifiable {
    let id: String
    let name: String
    let category: String
    let styleLabel: String
    let priority: Int
}

// MARK: - Main ViewModel

final class MainViewModel: ObservableObject {
    let configStore: ConfigStore
    let scanner: ScannerService
    let appDiscovery: AppDiscovery
    let monitor: ClipboardMonitor
    let auditLogger: AuditLogger

    var onTriggerTestPopup: (() -> Void)?
    var onStateChanged: (() -> Void)?
    weak var hostWindow: NSWindow?

    @Published var selectedTab: MainTab? = .general {
        didSet {
            guard selectedTab != oldValue else { return }
            DispatchQueue.main.async { [weak self] in
                self?.refreshForActiveTab()
            }
        }
    }

    // Guard & Settings State
    @Published var isEnabled: Bool = true
    @Published var remainingPauseSeconds: Int = 0
    @Published var mode: GuardMode = .popupConfirm
    @Published var maxScanSizeKB: Int = 2048
    @Published var launchAtLogin: Bool = false
    @Published var showMainWindowOnLoginLaunch: Bool = true
    @Published var showMenuBarIcon: Bool = true
    @Published var autoDiscoverAIApps: Bool = true
    @Published var language: AppLanguage = LocalizationManager.shared.language

    // Counts
    @Published var monitoredAppCount: Int = 0
    @Published var activeRuleCount: Int = 0
    @Published var auditEventCount: Int = 0

    // Sandbox
    static let defaultSandboxSampleZH =
        "联系张三 13812345678，邮箱 dev@company.com\nAPI Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456\n内网数据库: mysql://root:MyPass123@10.20.30.40:3306/app\n证件号: 11010519491231002X"
    static let defaultSandboxSampleEN =
        "Contact Alice 13812345678, email dev@company.com\nAPI Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456\nProd DB: mysql://root:MyPass123@10.20.30.40:3306/app\nID Card: 11010519491231002X"

    static var defaultSandboxSample: String {
        L10n.isEnglish ? defaultSandboxSampleEN : defaultSandboxSampleZH
    }

    @Published var sandboxInput: String = MainViewModel.defaultSandboxSample
    @Published var sandboxAttributedOutput: AttributedString = AttributedString("")
    @Published var sandboxSummaries: [ScanFindingSummary] = []
    private let sandboxScanQueue = DispatchQueue(label: "org.privacyguard.app.sandbox-scan", qos: .userInitiated)
    private var sandboxDebounceWorkItem: DispatchWorkItem?

    // Lists
    @Published var appSearchQuery: String = ""
    @Published var appItems: [AppRowItem] = []

    @Published var selectedRuleCategory: String = "全部"
    @Published var ruleItems: [RuleRowItem] = []
    @Published var ruleSourceDescription: String = ""
    @Published var isCustomRulesSheetPresented: Bool = false

    @Published var logEvents: [AuditEvent] = []

    var scanSizeOptions: [(title: String, kb: Int)] {
        [
            ("512 KB", 512),
            ("1 MB", 1024),
            (L10n.t("2 MB（默认）", "2 MB (Default)"), 2048),
            ("5 MB", 5120),
            (L10n.t("不限制", "Unlimited"), 0)
        ]
    }

    var activeTab: MainTab {
        selectedTab ?? .general
    }

    private var statusPresentation: GuardStatusPresentation {
        GuardStatusPresentation(isEnabled: isEnabled, remainingPauseSeconds: remainingPauseSeconds)
    }

    var isGuardActive: Bool { statusPresentation.isGuardActive }
    var statusText: String { statusPresentation.text(compact: true) }
    var statusSymbol: String { statusPresentation.symbol }
    var statusColor: Color { statusPresentation.color }

    var filteredApps: [AppRowItem] {
        let q = appSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appItems }
        return appItems.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }
    }

    var ruleCategories: [String] {
        var cats = ["全部"]
        for item in ruleItems where !cats.contains(item.category) {
            cats.append(item.category)
        }
        return cats
    }

    var filteredRules: [RuleRowItem] {
        guard selectedRuleCategory != "全部" else { return ruleItems }
        return ruleItems.filter { $0.category == selectedRuleCategory }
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
        refreshAll()
        runSandboxScan()
    }

    convenience init(services: AppServices) {
        self.init(
            configStore: services.configStore,
            scanner: services.scanner,
            appDiscovery: services.appDiscovery,
            monitor: services.monitor,
            auditLogger: services.auditLogger
        )
    }

    func refreshAll() {
        refreshStatus()
        refreshApps()
        refreshRules()
        refreshLogs()
    }

    func refreshForActiveTab() {
        refreshStatus()
        switch activeTab {
        case .general: break
        case .apps: refreshApps()
        case .rules: refreshRules()
        case .logs: refreshLogs()
        case .sandbox: runSandboxScan()
        }
    }

    func refreshStatus() {
        let cfg = configStore.config
        isEnabled = cfg.enabled
        remainingPauseSeconds = monitor.remainingPauseSeconds
        mode = cfg.mode
        maxScanSizeKB = cfg.maxScanSizeKB
        autoDiscoverAIApps = cfg.autoDiscoverAIApps
        language = cfg.language
        showMainWindowOnLoginLaunch = cfg.showMainWindowOnLoginLaunch
        showMenuBarIcon = cfg.showMenuBarIcon
        monitoredAppCount = cfg.monitoredApps.count
        activeRuleCount = scanner.ruleEngine.compiledRules.count
        auditEventCount = auditLogger.eventCount

        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } else {
            launchAtLogin = false
        }
    }

    func refreshApps() {
        var seen: Set<String> = []
        var items: [AppRowItem] = []
        let myBundleID = Bundle.main.bundleIdentifier

        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != myBundleID }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

        for app in running {
            guard let bid = app.bundleIdentifier, !seen.contains(bid) else { continue }
            seen.insert(bid)
            items.append(AppRowItem(
                id: bid,
                name: app.localizedName ?? bid,
                bundleID: bid,
                icon: app.icon,
                isRunning: true,
                isMonitored: configStore.isMonitored(bundleID: bid)
            ))
        }

        let offline = configStore.config.monitoredApps
            .filter { !seen.contains($0.key) }
            .sorted { $0.value < $1.value }

        for (bid, name) in offline {
            items.append(AppRowItem(
                id: bid,
                name: name,
                bundleID: bid,
                icon: NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil),
                isRunning: false,
                isMonitored: true
            ))
        }

        appItems = items
        monitoredAppCount = configStore.config.monitoredApps.count
    }

    func refreshRules() {
        let compiledRules = scanner.ruleEngine.compiledRules
        let total = compiledRules.count
        let ext = scanner.ruleEngine.externalRuleCount
        if scanner.ruleEngine.externalRulesLoaded {
            ruleSourceDescription = L10n.t(
                "共 \(total) 条生效规则（含 \(ext) 条外部规则）",
                "\(total) active rules (including \(ext) custom rules)"
            )
        } else {
            ruleSourceDescription = L10n.t(
                "共 \(total) 条内置规则，可通过 ~/.datasec/pii-rules.json 扩展",
                "\(total) built-in rules — extensible via ~/.datasec/pii-rules.json"
            )
        }

        ruleItems = compiledRules.map { compiled in
            let r = compiled.rule
            let styleLabel = (r.style == .partialMask)
                ? L10n.t("局部掩码", "Partial Mask")
                : "[\(r.placeholder)_N]"
            return RuleRowItem(
                id: r.id,
                name: L10n.ruleName(id: r.id, fallback: r.name),
                category: r.category,
                styleLabel: styleLabel,
                priority: r.priority
            )
        }
        activeRuleCount = ruleItems.count
    }

    func refreshLogs() {
        logEvents = auditLogger.readRecentEvents(limit: 80)
        auditEventCount = auditLogger.eventCount
    }

    func runSandboxScan() {
        sandboxDebounceWorkItem?.cancel()
        let result = scanner.scan(sandboxInput, checkHotReload: false)
        sandboxSummaries = result.summaries
        sandboxAttributedOutput = Self.buildSandboxAttributedOutput(from: result)
    }

    func scheduleSandboxScan() {
        sandboxDebounceWorkItem?.cancel()
        let inputSnapshot = sandboxInput
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.sandboxScanQueue.async { [weak self] in
                guard let self = self else { return }
                let result = self.scanner.scan(inputSnapshot, checkHotReload: false)
                let attr = Self.buildSandboxAttributedOutput(from: result)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.sandboxInput == inputSnapshot else { return }
                    self.sandboxSummaries = result.summaries
                    self.sandboxAttributedOutput = attr
                }
            }
        }
        sandboxDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private static func buildSandboxAttributedOutput(from result: ScanResult) -> AttributedString {
        var attr = AttributedString(result.redactedText)
        attr.font = .system(.body, design: .monospaced)
        attr.foregroundColor = Color(NSColor.labelColor)

        let nsStr = result.redactedText as NSString
        let totalLen = nsStr.length
        for span in result.matches {
            let r = NSRange(location: span.redactedStartUTF16, length: span.redactedLengthUTF16)
            guard r.location >= 0, NSMaxRange(r) <= totalLen,
                  let swiftRange = Range(r, in: result.redactedText),
                  let attrRange = Range(swiftRange, in: attr) else {
                continue
            }
            attr[attrRange].foregroundColor = Color(NSColor.systemGreen)
            attr[attrRange].backgroundColor = Color(NSColor.systemGreen.withAlphaComponent(0.15))
            attr[attrRange].font = .system(.body, design: .monospaced).weight(.semibold)
        }
        return attr
    }

    func resetSandboxSample() {
        sandboxInput = Self.defaultSandboxSample
        runSandboxScan()
    }

    // MARK: - Actions

    func setGuardEnabled(_ enabled: Bool) {
        if enabled {
            monitor.resumeNow()
        } else {
            configStore.setEnabled(false)
            monitor.notifyConfigurationChanged()
        }
        refreshStatus()
        onStateChanged?()
    }

    func togglePause5Minutes() {
        if monitor.remainingPauseSeconds > 0 {
            monitor.resumeNow()
        } else {
            monitor.pauseFor(seconds: 300)
        }
        refreshStatus()
        onStateChanged?()
    }

    func setMode(_ newMode: GuardMode) {
        configStore.setMode(newMode)
        mode = newMode
        onStateChanged?()
    }

    func setMaxScanSizeKB(_ kb: Int) {
        configStore.setMaxScanSizeKB(kb)
        maxScanSizeKB = kb
        onStateChanged?()
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        let wasDefaultSample = (sandboxInput == Self.defaultSandboxSampleZH || sandboxInput == Self.defaultSandboxSampleEN)
        configStore.setLanguage(newLanguage)
        language = newLanguage
        if wasDefaultSample {
            sandboxInput = Self.defaultSandboxSample
            runSandboxScan()
        }
        refreshRules()
        onStateChanged?()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.t("无法更新开机自启设置", "Unable to Update Launch at Login")
            alert.informativeText = L10n.t(
                "请确认 PrivacyGuard.app 位于 /Applications 或 ~/Applications 目录，或在「系统设置 → 通用 → 登录项」中手动允许。\n\n详细信息：\(error.localizedDescription)",
                "Make sure PrivacyGuard.app is in /Applications or ~/Applications, or enable it manually in System Settings → General → Login Items.\n\nDetails: \(error.localizedDescription)"
            )
            alert.addButton(withTitle: L10n.t("好", "OK"))
            if let win = hostWindow {
                alert.beginSheetModal(for: win, completionHandler: nil)
            } else {
                alert.runModal()
            }
        }
    }

    func setShowMainWindowOnLoginLaunch(_ show: Bool) {
        configStore.setShowMainWindowOnLoginLaunch(show)
        showMainWindowOnLoginLaunch = show
        onStateChanged?()
    }

    func setShowMenuBarIcon(_ show: Bool) {
        configStore.setShowMenuBarIcon(show)
        showMenuBarIcon = show
        onStateChanged?()
    }

    func setAutoDiscover(_ enabled: Bool) {
        configStore.setAutoDiscover(enabled)
        autoDiscoverAIApps = enabled
        if enabled {
            appDiscovery.scanInstalledApplicationsAsync { [weak self] _ in
                guard let self = self else { return }
                self.refreshApps()
                self.refreshStatus()
                self.onStateChanged?()
            }
        }
        refreshApps()
        refreshStatus()
        onStateChanged?()
    }

    func scanAndRefreshApps() {
        refreshApps()
        appDiscovery.scanInstalledApplicationsAsync { [weak self] _ in
            guard let self = self else { return }
            self.refreshApps()
            self.refreshStatus()
            self.onStateChanged?()
        }
    }

    func setAppMonitored(bundleID: String, name: String, monitored: Bool) {
        configStore.setMonitored(bundleID: bundleID, displayName: name, monitored: monitored)
        monitor.notifyConfigurationChanged()
        refreshApps()
        refreshStatus()
        onStateChanged?()
    }

    func reloadRules() {
        scanner.reloadRules()
        refreshRules()
        refreshStatus()
        runSandboxScan()
        onStateChanged?()
    }

    func revealExternalRulesInFinder() {
        let path = scanner.ruleEngine.externalRulePath
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(dir)
        }
    }

    func openLogsFolder() {
        NSWorkspace.shared.open(auditLogger.logFileURL.deletingLastPathComponent())
    }

    func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
