import AppKit
import Foundation
import ServiceManagement
import SwiftUI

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

// MARK: - View Model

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

    var isGuardActive: Bool {
        isEnabled && remainingPauseSeconds == 0
    }

    var statusText: String {
        if !isEnabled { return L10n.t("防护已关闭", "Protection Off") }
        if remainingPauseSeconds > 0 {
            let m = remainingPauseSeconds / 60
            let s = remainingPauseSeconds % 60
            return L10n.isEnglish
                ? String(format: "Paused (%d:%02d left)", m, s)
                : String(format: "已暂停（剩余 %d:%02d）", m, s)
        }
        return L10n.t("实时防护中", "Real-Time Protection")
    }

    var statusSymbol: String {
        if !isEnabled { return "shield.slash.fill" }
        if remainingPauseSeconds > 0 { return "pause.circle.fill" }
        return "checkmark.shield.fill"
    }

    var statusColor: Color {
        if !isEnabled { return .red }
        if remainingPauseSeconds > 0 { return .orange }
        return .green
    }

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
        isEnabled = configStore.config.enabled
        remainingPauseSeconds = monitor.remainingPauseSeconds
        mode = configStore.config.mode
        maxScanSizeKB = configStore.config.maxScanSizeKB
        autoDiscoverAIApps = configStore.config.autoDiscoverAIApps
        language = configStore.config.language
        showMainWindowOnLoginLaunch = configStore.config.showMainWindowOnLoginLaunch
        showMenuBarIcon = configStore.config.showMenuBarIcon
        monitoredAppCount = configStore.config.monitoredApps.count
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
        let total = scanner.ruleEngine.compiledRules.count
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

        ruleItems = scanner.ruleEngine.compiledRules.map { compiled in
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

// MARK: - Native BAMA App Shell (NavigationSplitView + System Sidebar + Native Toolbar)

struct ModernMainView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        NavigationSplitView {
            List(selection: $vm.selectedTab) {
                Section(l10n.t("防护中心", "Protection")) {
                    ForEach(MainTab.coreTabs) { tab in
                        Label(tab.title, systemImage: tab.symbol)
                            .badge(badgeCount(for: tab))
                            .tag(tab)
                    }
                }

                Section(l10n.t("工具", "Tools")) {
                    Label(MainTab.sandbox.title, systemImage: MainTab.sandbox.symbol)
                        .tag(MainTab.sandbox)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 192, ideal: 212, max: 248)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Divider()
                    HStack(spacing: Space.sm) {
                        Image(systemName: vm.statusSymbol)
                            .foregroundColor(vm.statusColor)
                            .font(.callout)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vm.statusText)
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text(l10n.t("纯本地运行 · 零上传", "100% Local · Zero Upload"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.md)
                }
            }
        } detail: {
            detailContent
                .navigationTitle(vm.activeTab.title)
                .toolbar {
                    detailToolbar
                }
        }
        .frame(minWidth: 800, minHeight: 540)
        .sheet(isPresented: $vm.isCustomRulesSheetPresented) {
            CustomRulesSheetView(vm: vm)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch vm.activeTab {
        case .general:
            GeneralSettingsDetailView(vm: vm)
        case .apps:
            MonitoredAppsDetailView(vm: vm)
        case .rules:
            SensitiveRulesDetailView(vm: vm)
        case .logs:
            AuditLogsDetailView(vm: vm)
        case .sandbox:
            SandboxDetailView(vm: vm)
        }
    }

    // Keep the tab switch inside a single ToolbarItemGroup's @ViewBuilder:
    // switching between opaque `some ToolbarContent` branches in @ToolbarContentBuilder
    // causes exponential type-checker blowup ("unable to type-check in reasonable time").
    private var detailToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            switch vm.activeTab {
            case .general:
                generalToolbar
            case .apps:
                appsToolbar
            case .rules:
                rulesToolbar
            case .logs:
                logsToolbar
            case .sandbox:
                sandboxToolbar
            }
        }
    }

    @ViewBuilder
    private var generalToolbar: some View {
        if vm.isEnabled {
            Button {
                vm.togglePause5Minutes()
            } label: {
                generalPauseLabel
            }
            .help(vm.remainingPauseSeconds > 0
                ? l10n.t("立即恢复剪贴板防护", "Resume clipboard protection immediately")
                : l10n.t("临时暂停剪贴板防护 5 分钟", "Pause clipboard protection for 5 minutes"))
        }
    }

    private var generalPauseLabel: some View {
        let isPaused = vm.remainingPauseSeconds > 0
        return Label(
            isPaused ? l10n.t("立即恢复", "Resume Now") : l10n.t("暂停 5 分钟", "Pause 5 min"),
            systemImage: isPaused ? "play.fill" : "pause.fill"
        )
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private var appsToolbar: some View {
        Button {
            vm.scanAndRefreshApps()
        } label: {
            Label(l10n.t("扫描并刷新", "Scan & Refresh"), systemImage: "arrow.clockwise")
        }
        .help(l10n.t("扫描本机已安装的 AI 客户端并刷新运行中应用列表", "Scan installed AI apps and refresh running apps"))
    }

    @ViewBuilder
    private var rulesToolbar: some View {
        Button {
            vm.reloadRules()
        } label: {
            Label(l10n.t("重新加载", "Reload"), systemImage: "arrow.clockwise")
        }
        .help(l10n.t("重新加载内置与外部脱敏规则", "Reload built-in and custom redaction rules"))

        Button {
            vm.isCustomRulesSheetPresented = true
        } label: {
            Label(l10n.t("自定义规则", "Custom Rules"), systemImage: "doc.badge.plus")
        }
        .help(l10n.t("打开自定义规则管理面板（含示例模板与增删改）", "Open Custom Rules Studio (templates, CRUD & live regex tester)"))
    }

    @ViewBuilder
    private var logsToolbar: some View {
        Button {
            vm.refreshLogs()
        } label: {
            Label(l10n.t("刷新日志", "Refresh Logs"), systemImage: "arrow.clockwise")
        }
        .help(l10n.t("刷新最新审计记录", "Refresh latest audit events"))

        Button {
            vm.openLogsFolder()
        } label: {
            Label(l10n.t("在访达中显示", "Show in Finder"), systemImage: "folder")
        }
        .help(l10n.t("打开本地审计日志目录", "Open local audit logs folder"))
    }

    @ViewBuilder
    private var sandboxToolbar: some View {
        Button {
            vm.resetSandboxSample()
        } label: {
            Label(l10n.t("重置示例", "Reset Sample"), systemImage: "arrow.uturn.backward")
                .labelStyle(.titleAndIcon)
        }
        .help(l10n.t("恢复默认脱敏测试文本", "Restore default redaction sample text"))

        Button {
            vm.onTriggerTestPopup?()
        } label: {
            Label(l10n.t("测试拦截弹窗", "Test Popup"), systemImage: "play.fill")
                .labelStyle(.titleAndIcon)
        }
        .help(l10n.t("使用模拟数据预览拦截确认弹窗", "Preview the interception confirmation dialog with sample data"))
    }

    private func badgeCount(for tab: MainTab) -> Int {
        switch tab {
        case .apps: return vm.monitoredAppCount
        case .rules: return vm.activeRuleCount
        case .logs: return vm.auditEventCount
        default: return 0
        }
    }
}

// MARK: - Tab 1: General Settings (Pure Native Form .grouped)

private struct GeneralSettingsDetailView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { vm.isEnabled },
                    set: { vm.setGuardEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("剪贴板实时防护", "Real-Time Clipboard Protection"))
                        Text(guardSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent(l10n.t("当前状态", "Status")) {
                    Label(vm.statusText, systemImage: vm.statusSymbol)
                        .foregroundStyle(vm.statusColor)
                        .font(.callout)
                }
            } header: {
                Text(l10n.t("防护状态", "Protection Status"))
            }

            Section {
                Picker(l10n.t("默认拦截方式", "Interception Mode"), selection: Binding(
                    get: { vm.mode },
                    set: { vm.setMode($0) }
                )) {
                    Text(l10n.t("弹窗确认（默认）", "Popup Confirm (Default)")).tag(GuardMode.popupConfirm)
                    Text(l10n.t("静默自动脱敏", "Silent Auto-Redact")).tag(GuardMode.silentRedact)
                }
                .disabled(!vm.isGuardActive)

                Picker(l10n.t("单次扫描大小上限", "Max Scan Size"), selection: Binding(
                    get: { vm.maxScanSizeKB },
                    set: { vm.setMaxScanSizeKB($0) }
                )) {
                    ForEach(vm.scanSizeOptions, id: \.kb) { opt in
                        Text(opt.title).tag(opt.kb)
                    }
                }
            } header: {
                Text(l10n.t("拦截与扫描策略", "Interception & Scanning"))
            } footer: {
                Text(l10n.t(
                    "仅检测纯文本剪贴板并自动跳过图片；超过上限的超长文本仅检测前段上限内容。每份剪贴板内容最多扫描一次。",
                    "Scans plain-text clipboard entries only and skips images. Oversized text is scanned up to the configured limit. Each clipboard payload is scanned at most once."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Picker(l10n.t("界面语言", "Language"), selection: Binding(
                    get: { vm.language },
                    set: { vm.setLanguage($0) }
                )) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.nativeDisplayName).tag(lang)
                    }
                }

                Toggle(isOn: Binding(
                    get: { vm.launchAtLogin },
                    set: { vm.setLaunchAtLogin($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("登录时自动启动", "Launch at Login"))
                        Text(l10n.t("开机登录 Mac 后自动启动 PrivacyGuard", "Automatically start PrivacyGuard when you log in"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: Binding(
                    get: { vm.showMainWindowOnLoginLaunch },
                    set: { vm.setShowMainWindowOnLoginLaunch($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("自启后显示主界面", "Show Main Window on Login Launch"))
                        Text(l10n.t("关闭后，开机自启时不会自动弹出主窗口", "When off, login launch stays hidden without opening the main window"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!vm.launchAtLogin)

                Toggle(isOn: Binding(
                    get: { vm.showMenuBarIcon },
                    set: { vm.setShowMenuBarIcon($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("在菜单栏显示图标", "Show Icon in Menu Bar"))
                        Text(l10n.t(
                            "关闭后将完全后台静默运行，不在菜单栏展示；需要时从「应用程序」重新打开即可",
                            "When off, runs completely silently in the background with no menu bar icon; reopen from Applications anytime"
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(l10n.t("语言与系统集成", "Language & System"))
            } footer: {
                Text(l10n.t(
                    "同时关闭「自启后显示主界面」和「在菜单栏显示图标」即可实现开机纯后台静默运行。从应用程序重新打开可随时恢复主界面，点击「退出」或 ⌘Q 将彻底退出程序。",
                    "Turn off both toggles above for completely invisible background launch at login. Reopen from Applications anytime, and Quit or ⌘Q always exits completely."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private var guardSubtitle: String {
        if !vm.isEnabled {
            return l10n.t("已关闭，当前不会检测剪贴板敏感信息", "Disabled — clipboard is not being scanned")
        }
        if vm.remainingPauseSeconds > 0 {
            return l10n.t("已临时暂停，倒计时结束后自动恢复", "Temporarily paused — resumes automatically when timer ends")
        }
        return l10n.t(
            "正在静默守护 \(vm.monitoredAppCount) 个已启用监控的应用",
            "Silently guarding \(vm.monitoredAppCount) monitored apps"
        )
    }
}

// MARK: - Tab 2: Monitored Apps (Native Form .grouped + .searchable + .contextMenu)

private struct MonitoredAppsDetailView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { vm.autoDiscoverAIApps },
                    set: { vm.setAutoDiscover($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("自动发现常见 AI 客户端", "Auto-Discover AI Clients"))
                        Text(l10n.t(
                            "自动识别 Codex、ChatGPT、DeepSeek/dsh、Kimi、Claude 等应用",
                            "Automatically detects Codex, ChatGPT, DeepSeek/dsh, Kimi, Claude, Cursor, etc."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(l10n.t("自动发现", "Auto-Discovery"))
            }

            Section {
                HStack(spacing: Space.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(l10n.t("搜索应用名称或 Bundle ID", "Search app name or Bundle ID"), text: $vm.appSearchQuery)
                        .textFieldStyle(.plain)
                    if !vm.appSearchQuery.isEmpty {
                        Button {
                            vm.appSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if vm.filteredApps.isEmpty {
                    EmptyListRow(
                        symbol: "app.badge.checkmark",
                        title: vm.appSearchQuery.isEmpty
                            ? l10n.t("未发现可监控应用", "No Monitored Apps Found")
                            : l10n.t("没有匹配的应用", "No Matching Apps"),
                        subtitle: vm.appSearchQuery.isEmpty
                            ? l10n.t("点击工具栏右上角刷新按钮扫描本机应用", "Click Refresh in the toolbar to scan installed apps")
                            : l10n.t("尝试更换搜索关键词", "Try a different search keyword")
                    )
                } else {
                    ForEach(vm.filteredApps) { item in
                        Toggle(isOn: Binding(
                            get: { item.isMonitored },
                            set: { vm.setAppMonitored(bundleID: item.bundleID, name: item.name, monitored: $0) }
                        )) {
                            HStack(spacing: Space.md) {
                                if let icon = item.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .interpolation(.high)
                                        .frame(width: 24, height: 24)
                                } else {
                                    Image(systemName: "app.dashed")
                                        .frame(width: 24, height: 24)
                                        .foregroundStyle(.secondary)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: Space.sm) {
                                        Text(item.name)
                                            .font(.body)
                                        Text(item.isRunning ? l10n.t("运行中", "Running") : l10n.t("未运行", "Offline"))
                                            .font(.caption2)
                                            .foregroundStyle(item.isRunning ? .green : .secondary)
                                    }
                                    Text(item.bundleID)
                                        .font(.caption)
                                        .fontDesign(.monospaced)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .help(item.bundleID)
                                }
                            }
                        }
                        .contextMenu {
                            Button(item.isMonitored ? l10n.t("取消监控", "Disable Monitoring") : l10n.t("开启监控", "Enable Monitoring")) {
                                vm.setAppMonitored(bundleID: item.bundleID, name: item.name, monitored: !item.isMonitored)
                            }
                            Button(l10n.t("复制 Bundle ID", "Copy Bundle ID")) {
                                vm.copyToPasteboard(item.bundleID)
                            }
                        }
                    }
                }
            } header: {
                Text(l10n.t(
                    "应用列表（仅切入已开启应用时检测，其它应用零读取）",
                    "Applications (Clipboard is read only when switching into enabled apps)"
                ))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Tab 3: Sensitive Rules (Native Form .grouped + Category Filter)

private struct SensitiveRulesDetailView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        Form {
            Section {
                Picker(l10n.t("规则分类筛选", "Category Filter"), selection: $vm.selectedRuleCategory) {
                    ForEach(vm.ruleCategories, id: \.self) { cat in
                        Text(l10n.categoryName(cat)).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(l10n.t("规则筛选", "Filter"))
            } footer: {
                Text(vm.ruleSourceDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                ForEach(vm.filteredRules) { rule in
                    LabeledContent {
                        Label(l10n.categoryName(rule.category), systemImage: iconForCategory(rule.category))
                            .font(.caption)
                            .foregroundStyle(colorForCategory(rule.category))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name)
                                .font(.body)
                            HStack(spacing: Space.xs) {
                                Text(rule.id)
                                    .fontDesign(.monospaced)
                                Text("·")
                                Text(l10n.t("脱敏：\(rule.styleLabel)", "Mask: \(rule.styleLabel)"))
                                Text("·")
                                Text(l10n.t("优先级 \(rule.priority)", "Priority \(rule.priority)"))
                                    .monospacedDigit()
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        Button(l10n.t("复制规则 ID", "Copy Rule ID")) {
                            vm.copyToPasteboard(rule.id)
                        }
                    }
                }
            } header: {
                Text(l10n.t("已生效规则（\(vm.filteredRules.count)）", "Active Rules (\(vm.filteredRules.count))"))
            }
        }
        .formStyle(.grouped)
    }

    private func colorForCategory(_ cat: String) -> Color {
        switch cat {
        case "密钥凭证": return .red
        case "内部资产", "网络资产": return .purple
        case "个人隐私": return .blue
        default: return .teal
        }
    }

    private func iconForCategory(_ cat: String) -> String {
        switch cat {
        case "密钥凭证": return "key.fill"
        case "内部资产", "网络资产": return "server.rack"
        case "个人隐私": return "person.text.rectangle"
        default: return "shield.fill"
        }
    }
}

// MARK: - Tab 4: Audit Logs (Native Form .grouped + .contextMenu)

private struct AuditLogsDetailView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        Form {
            Section {
                if vm.logEvents.isEmpty {
                    EmptyListRow(
                        symbol: "checkmark.shield",
                        title: l10n.t("暂无拦截审计记录", "No Interception Events Yet"),
                        subtitle: l10n.t(
                            "复制敏感文本切到受监控应用，或在工具栏点击测试弹窗即可体验",
                            "Copy sensitive text and switch to a monitored app, or trigger a test popup in Sandbox"
                        )
                    )
                } else {
                    ForEach(Array(vm.logEvents.enumerated()), id: \.offset) { _, event in
                        let meta = actionMeta(for: event.action)
                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 2) {
                                Label(meta.title, systemImage: meta.symbol)
                                    .font(.caption)
                                    .foregroundStyle(meta.color)
                                Text(l10n.t("\(event.matchCount) 处命中", "\(event.matchCount) matches"))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: Space.sm) {
                                    Text(event.appName)
                                        .font(.body)
                                    Text(event.appBundleID)
                                        .font(.caption)
                                        .fontDesign(.monospaced)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                HStack(spacing: Space.xs) {
                                    Text(event.timestamp)
                                        .fontDesign(.monospaced)
                                    Text("·")
                                    Text(event.ruleIDs.joined(separator: ", "))
                                        .lineLimit(1)
                                    Text("·")
                                    Text(l10n.t("\(event.originalLength) 字符", "\(event.originalLength) chars"))
                                        .monospacedDigit()
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button(l10n.t("复制审计摘要", "Copy Audit Summary")) {
                                vm.copyToPasteboard("\(event.timestamp) [\(meta.title)] \(event.appName) (\(event.appBundleID)) \(event.ruleIDs.joined(separator: ", "))")
                            }
                            Button(l10n.t("在访达中显示日志文件", "Reveal Log File in Finder")) {
                                vm.openLogsFolder()
                            }
                        }
                    }
                }
            } header: {
                Text(l10n.t("最近拦截记录", "Recent Interceptions"))
            } footer: {
                Text(l10n.t(
                    "仅记录时间、目标应用与命中规则元数据，绝不落盘任何敏感原文。",
                    "Logs timestamps, target apps, and rule IDs only — never writes plaintext secrets to disk."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private func actionMeta(for action: String) -> (title: String, symbol: String, color: Color) {
        switch action {
        case "redacted": return (l10n.t("弹窗脱敏", "Redacted"), "checkmark.shield.fill", .green)
        case "allowed_once": return (l10n.t("本次放行", "Allowed Once"), "exclamationmark.triangle.fill", .orange)
        case "silent_redact": return (l10n.t("静默脱敏", "Silent Redact"), "wand.and.stars", .blue)
        default: return (action, "info.circle", .secondary)
        }
    }
}

// MARK: - Tab 5: Dedicated Live Redaction Sandbox (Strict 4pt BAMA Grid)

private struct SandboxDetailView: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HSplitView {
                // Left Pane: Input
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(alignment: .firstTextBaseline) {
                        Label(l10n.t("原文输入", "Original Input"), systemImage: "doc.text")
                            .font(.headline)
                        Spacer()
                        Text(l10n.t("\(vm.sandboxInput.count) 字符", "\(vm.sandboxInput.count) chars"))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    TextEditor(text: Binding(
                        get: { vm.sandboxInput },
                        set: { newVal in
                            vm.sandboxInput = newVal
                            vm.scheduleSandboxScan()
                        }
                    ))
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(Space.sm)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .fill(Color(NSColor.textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                            )
                    )
                }
                .padding(.trailing, Space.md)
                .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)

                // Right Pane: Redacted Output
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(alignment: .firstTextBaseline) {
                        Label(l10n.t("脱敏预览", "Redacted Preview"), systemImage: "checkmark.shield")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(l10n.t("绿色高亮为脱敏替换内容", "Green highlights show redacted tokens"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ScrollView {
                        Text(vm.sandboxAttributedOutput)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Space.md)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .fill(Color(NSColor.textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                            )
                    )
                }
                .padding(.leading, Space.md)
                .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)

            // Bottom Status Bar (4pt grid)
            HStack(spacing: Space.sm) {
                if vm.sandboxSummaries.isEmpty {
                    Label(
                        l10n.t("未检测到敏感信息（纯本地实时分析）", "No sensitive data detected (100% local real-time scan)"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.callout)
                    .foregroundStyle(.green)
                } else {
                    Label(l10n.t("命中规则：", "Matched:"), systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.sm) {
                            ForEach(vm.sandboxSummaries, id: \.ruleID) { item in
                                Text("\(l10n.ruleName(id: item.ruleID, fallback: item.ruleName)) ×\(item.count)")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .monospacedDigit()
                                    .padding(.horizontal, Space.sm)
                                    .padding(.vertical, Space.xs)
                                    .background(
                                        Capsule()
                                            .fill(Color.orange.opacity(0.14))
                                    )
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(Color(NSColor.controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
            )
        }
        .padding(Space.margin)
    }
}

// MARK: - Shared Empty Row

private struct EmptyListRow: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
    }
}
