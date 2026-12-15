import AppKit
import Foundation
import ServiceManagement
import SwiftUI

// MARK: - Navigation & Row Models

enum MainTab: String, CaseIterable, Identifiable {
    case general = "通用设置"
    case apps = "监控应用"
    case rules = "敏感规则"
    case logs = "审计日志"
    case sandbox = "沙盒演示"

    var id: Self { self }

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
    @Published var autoDiscoverAIApps: Bool = true

    // Counts
    @Published var monitoredAppCount: Int = 0
    @Published var activeRuleCount: Int = 0
    @Published var auditEventCount: Int = 0

    // Sandbox
    static let defaultSandboxSample =
        "联系张三 13812345678，邮箱 dev@company.com\nAPI Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456\n内网数据库: mysql://root:MyPass123@10.20.30.40:3306/app\n证件号: 11010519491231002X"

    @Published var sandboxInput: String = MainViewModel.defaultSandboxSample
    @Published var sandboxAttributedOutput: AttributedString = AttributedString("")
    @Published var sandboxSummaries: [ScanFindingSummary] = []

    // Lists
    @Published var appSearchQuery: String = ""
    @Published var appItems: [AppRowItem] = []

    @Published var selectedRuleCategory: String = "全部"
    @Published var ruleItems: [RuleRowItem] = []
    @Published var ruleSourceDescription: String = ""
    @Published var isCustomRulesSheetPresented: Bool = false

    @Published var logEvents: [AuditEvent] = []

    let scanSizeOptions: [(title: String, kb: Int)] = [
        ("512 KB", 512),
        ("1 MB", 1024),
        ("2 MB（默认）", 2048),
        ("5 MB", 5120),
        ("不限制", 0)
    ]

    var activeTab: MainTab {
        selectedTab ?? .general
    }

    var isGuardActive: Bool {
        isEnabled && remainingPauseSeconds == 0
    }

    var statusText: String {
        if !isEnabled { return "防护已关闭" }
        if remainingPauseSeconds > 0 {
            let m = remainingPauseSeconds / 60
            let s = remainingPauseSeconds % 60
            return String(format: "已暂停（剩余 %d:%02d）", m, s)
        }
        return "实时防护中"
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
        if scanner.ruleEngine.externalRulesLoaded {
            ruleSourceDescription = "共 \(scanner.ruleEngine.compiledRules.count) 条生效规则（含 \(scanner.ruleEngine.externalRuleCount) 条外部规则）"
        } else {
            ruleSourceDescription = "共 \(scanner.ruleEngine.compiledRules.count) 条内置规则，可通过 ~/.datasec/pii-rules.json 扩展"
        }

        ruleItems = scanner.ruleEngine.compiledRules.map { compiled in
            let r = compiled.rule
            let styleLabel = (r.style == .partialMask) ? "局部掩码" : "[\(r.placeholder)_N]"
            return RuleRowItem(
                id: r.id,
                name: r.name,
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
        let result = scanner.scan(sandboxInput, checkHotReload: false)
        sandboxSummaries = result.summaries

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
        sandboxAttributedOutput = attr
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
            alert.messageText = "无法更新开机自启设置"
            alert.informativeText = "请确认 PrivacyGuard.app 位于 /Applications 或 ~/Applications 目录，或在「系统设置 → 通用 → 登录项」中手动允许。\n\n详细信息：\(error.localizedDescription)"
            alert.addButton(withTitle: "好")
            if let win = hostWindow {
                alert.beginSheetModal(for: win, completionHandler: nil)
            } else {
                alert.runModal()
            }
        }
    }

    func setAutoDiscover(_ enabled: Bool) {
        configStore.setAutoDiscover(enabled)
        autoDiscoverAIApps = enabled
        if enabled {
            _ = appDiscovery.scanInstalledApplications()
        }
        refreshApps()
        refreshStatus()
        onStateChanged?()
    }

    func scanAndRefreshApps() {
        _ = appDiscovery.scanInstalledApplications()
        refreshApps()
        refreshStatus()
        onStateChanged?()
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

    var body: some View {
        NavigationSplitView {
            List(selection: $vm.selectedTab) {
                Section("防护中心") {
                    ForEach(MainTab.coreTabs) { tab in
                        Label(tab.rawValue, systemImage: tab.symbol)
                            .badge(badgeCount(for: tab))
                            .tag(tab)
                    }
                }

                Section("工具") {
                    Label(MainTab.sandbox.rawValue, systemImage: MainTab.sandbox.symbol)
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
                            Text("纯本地运行 · 零上传")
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
                .navigationTitle(vm.activeTab.rawValue)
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

    @ToolbarContentBuilder
    private var detailToolbar: some ToolbarContent {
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

    @ToolbarContentBuilder
    private var generalToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            if vm.isEnabled {
                Button {
                    vm.togglePause5Minutes()
                } label: {
                    generalPauseLabel
                }
                .help(vm.remainingPauseSeconds > 0 ? "立即恢复剪贴板防护" : "临时暂停剪贴板防护 5 分钟")
            }
        }
    }

    private var generalPauseLabel: some View {
        let isPaused = vm.remainingPauseSeconds > 0
        return Label(isPaused ? "立即恢复" : "暂停 5 分钟", systemImage: isPaused ? "play.fill" : "pause.fill")
            .labelStyle(.titleAndIcon)
    }

    @ToolbarContentBuilder
    private var appsToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                vm.scanAndRefreshApps()
            } label: {
                Label("扫描并刷新", systemImage: "arrow.clockwise")
            }
            .help("扫描本机已安装的 AI 客户端并刷新运行中应用列表")
        }
    }

    @ToolbarContentBuilder
    private var rulesToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                vm.reloadRules()
            } label: {
                Label("重新加载", systemImage: "arrow.clockwise")
            }
            .help("重新加载内置与外部脱敏规则")

            Button {
                vm.isCustomRulesSheetPresented = true
            } label: {
                Label("自定义规则", systemImage: "doc.badge.plus")
            }
            .help("打开自定义规则管理面板（含示例模板与增删改）")
        }
    }

    @ToolbarContentBuilder
    private var logsToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                vm.refreshLogs()
            } label: {
                Label("刷新日志", systemImage: "arrow.clockwise")
            }
            .help("刷新最新审计记录")

            Button {
                vm.openLogsFolder()
            } label: {
                Label("在访达中显示", systemImage: "folder")
            }
            .help("打开本地审计日志目录")
        }
    }

    @ToolbarContentBuilder
    private var sandboxToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                vm.resetSandboxSample()
            } label: {
                Label("重置示例", systemImage: "arrow.uturn.backward")
                    .labelStyle(.titleAndIcon)
            }
            .help("恢复默认脱敏测试文本")

            Button {
                vm.onTriggerTestPopup?()
            } label: {
                Label("测试拦截弹窗", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
            }
            .help("使用模拟数据预览拦截确认弹窗")
        }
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

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { vm.isEnabled },
                    set: { vm.setGuardEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("剪贴板实时防护")
                        Text(guardSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("当前状态") {
                    Label(vm.statusText, systemImage: vm.statusSymbol)
                        .foregroundStyle(vm.statusColor)
                        .font(.callout)
                }
            } header: {
                Text("防护状态")
            }

            Section {
                Picker("默认拦截方式", selection: Binding(
                    get: { vm.mode },
                    set: { vm.setMode($0) }
                )) {
                    Text("弹窗确认（默认）").tag(GuardMode.popupConfirm)
                    Text("静默自动脱敏").tag(GuardMode.silentRedact)
                }
                .disabled(!vm.isGuardActive)

                Picker("单次扫描大小上限", selection: Binding(
                    get: { vm.maxScanSizeKB },
                    set: { vm.setMaxScanSizeKB($0) }
                )) {
                    ForEach(vm.scanSizeOptions, id: \.kb) { opt in
                        Text(opt.title).tag(opt.kb)
                    }
                }
            } header: {
                Text("拦截与扫描策略")
            } footer: {
                Text("仅检测纯文本剪贴板并自动跳过图片；超过上限的超长文本仅检测前段上限内容。每份剪贴板内容最多扫描一次。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: Binding(
                    get: { vm.launchAtLogin },
                    set: { vm.setLaunchAtLogin($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录时自动启动")
                        Text("开机后自动在顶部菜单栏静默守护")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("系统集成")
            }
        }
        .formStyle(.grouped)
    }

    private var guardSubtitle: String {
        if !vm.isEnabled { return "已关闭，当前不会检测剪贴板敏感信息" }
        if vm.remainingPauseSeconds > 0 { return "已临时暂停，倒计时结束后自动恢复" }
        return "正在静默守护 \(vm.monitoredAppCount) 个已启用监控的应用"
    }
}

// MARK: - Tab 2: Monitored Apps (Native Form .grouped + .searchable + .contextMenu)

private struct MonitoredAppsDetailView: View {
    @ObservedObject var vm: MainViewModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { vm.autoDiscoverAIApps },
                    set: { vm.setAutoDiscover($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动发现常见 AI 客户端")
                        Text("自动识别 Codex、ChatGPT、DeepSeek/dsh、Kimi、Claude 等应用")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("自动发现")
            }

            Section {
                HStack(spacing: Space.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索应用名称或 Bundle ID", text: $vm.appSearchQuery)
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
                        title: vm.appSearchQuery.isEmpty ? "未发现可监控应用" : "没有匹配的应用",
                        subtitle: vm.appSearchQuery.isEmpty ? "点击工具栏右上角刷新按钮扫描本机应用" : "尝试更换搜索关键词"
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
                                        Text(item.isRunning ? "运行中" : "未运行")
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
                            Button(item.isMonitored ? "取消监控" : "开启监控") {
                                vm.setAppMonitored(bundleID: item.bundleID, name: item.name, monitored: !item.isMonitored)
                            }
                            Button("复制 Bundle ID") {
                                vm.copyToPasteboard(item.bundleID)
                            }
                        }
                    }
                }
            } header: {
                Text("应用列表（仅切入已开启应用时检测，其它应用零读取）")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Tab 3: Sensitive Rules (Native Form .grouped + Category Filter)

private struct SensitiveRulesDetailView: View {
    @ObservedObject var vm: MainViewModel

    var body: some View {
        Form {
            Section {
                Picker("规则分类筛选", selection: $vm.selectedRuleCategory) {
                    ForEach(vm.ruleCategories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("规则筛选")
            } footer: {
                Text(vm.ruleSourceDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(vm.filteredRules) { rule in
                    LabeledContent {
                        Label(rule.category, systemImage: iconForCategory(rule.category))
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
                                Text("脱敏：\(rule.styleLabel)")
                                Text("·")
                                Text("优先级 \(rule.priority)")
                                    .monospacedDigit()
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        Button("复制规则 ID") {
                            vm.copyToPasteboard(rule.id)
                        }
                    }
                }
            } header: {
                Text("已生效规则（\(vm.filteredRules.count)）")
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

    var body: some View {
        Form {
            Section {
                if vm.logEvents.isEmpty {
                    EmptyListRow(
                        symbol: "checkmark.shield",
                        title: "暂无拦截审计记录",
                        subtitle: "复制敏感文本切到受监控应用，或在工具栏点击测试弹窗即可体验"
                    )
                } else {
                    ForEach(Array(vm.logEvents.enumerated()), id: \.offset) { _, event in
                        let meta = actionMeta(for: event.action)
                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 2) {
                                Label(meta.title, systemImage: meta.symbol)
                                    .font(.caption)
                                    .foregroundStyle(meta.color)
                                Text("\(event.matchCount) 处命中")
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
                                    Text("\(event.originalLength) 字符")
                                        .monospacedDigit()
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button("复制审计摘要") {
                                vm.copyToPasteboard("\(event.timestamp) [\(meta.title)] \(event.appName) (\(event.appBundleID)) 命中: \(event.ruleIDs.joined(separator: ", "))")
                            }
                            Button("在访达中显示日志文件") {
                                vm.openLogsFolder()
                            }
                        }
                    }
                }
            } header: {
                Text("最近拦截记录")
            } footer: {
                Text("仅记录时间、目标应用与命中规则元数据，绝不落盘任何敏感原文。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func actionMeta(for action: String) -> (title: String, symbol: String, color: Color) {
        switch action {
        case "redacted": return ("弹窗脱敏", "checkmark.shield.fill", .green)
        case "allowed_once": return ("本次放行", "exclamationmark.triangle.fill", .orange)
        case "silent_redact": return ("静默脱敏", "wand.and.stars", .blue)
        default: return (action, "info.circle", .secondary)
        }
    }
}

// MARK: - Tab 5: Dedicated Live Redaction Sandbox (Strict 4pt BAMA Grid)

private struct SandboxDetailView: View {
    @ObservedObject var vm: MainViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HSplitView {
                // Left Pane: Input
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(alignment: .firstTextBaseline) {
                        Label("原文输入", systemImage: "doc.text")
                            .font(.headline)
                        Spacer()
                        Text("\(vm.sandboxInput.count) 字符")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    TextEditor(text: Binding(
                        get: { vm.sandboxInput },
                        set: { newVal in
                            vm.sandboxInput = newVal
                            vm.runSandboxScan()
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
                        Label("脱敏预览", systemImage: "checkmark.shield")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Spacer()
                        Text("绿色高亮为脱敏替换内容")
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
                    Label("未检测到敏感信息（纯本地实时分析）", systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.green)
                } else {
                    Label("命中规则：", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.sm) {
                            ForEach(vm.sandboxSummaries, id: \.ruleID) { item in
                                Text("\(item.ruleName) ×\(item.count)")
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
