import AppKit
import Foundation
import SwiftUI

// MARK: - Tab 1: General Settings (Pure Native Form .grouped)

struct GeneralSettingsDetailView: View {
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

// MARK: - Tab 2: Monitored Apps

struct MonitoredAppsDetailView: View {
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

// MARK: - Tab 3: Sensitive Rules

struct SensitiveRulesDetailView: View {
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

// MARK: - Tab 4: Audit Logs

struct AuditLogsDetailView: View {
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

// MARK: - Tab 5: Live Redaction Sandbox

struct SandboxDetailView: View {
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
