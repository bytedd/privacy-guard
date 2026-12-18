import AppKit
import Foundation
import SwiftUI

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

// MARK: - Shared Empty Row

struct EmptyListRow: View {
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
