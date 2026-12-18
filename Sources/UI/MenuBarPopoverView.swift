import AppKit
import Foundation
import SwiftUI

final class MenuBarPopoverViewModel: ObservableObject {
    @Published var isEnabled: Bool = true
    @Published var remainingPauseSeconds: Int = 0
    @Published var mode: GuardMode = .popupConfirm
    @Published var monitoredAppCount: Int = 0
    @Published var ruleCount: Int = 0
    @Published var externalRulesLoaded: Bool = false
    @Published var lastEventSummary: String = ""

    var onToggleEnabled: ((Bool) -> Void)?
    var onTogglePause5Min: (() -> Void)?
    var onSelectMode: ((GuardMode) -> Void)?
    var onTestPopup: (() -> Void)?
    var onReloadRules: (() -> Void)?
    var onHideMenuBarIcon: (() -> Void)?
    var onOpenConfigDir: (() -> Void)?
    var onOpenLogDir: (() -> Void)?
    var onOpenMainWindow: (() -> Void)?
    var onQuit: (() -> Void)?

    var isGuardActive: Bool {
        isEnabled && remainingPauseSeconds == 0
    }

    var statusText: String {
        if !isEnabled { return L10n.t("防护已关闭", "Protection Off") }
        if remainingPauseSeconds > 0 {
            let m = remainingPauseSeconds / 60
            let s = remainingPauseSeconds % 60
            return L10n.isEnglish
                ? String(format: "Paused · %d:%02d left", m, s)
                : String(format: "已暂停 · 剩余 %d:%02d", m, s)
        }
        return L10n.t("实时防护中", "Real-Time Protection Active")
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
}

struct MenuBarPopoverView: View {
    @ObservedObject var vm: MenuBarPopoverViewModel
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            // 1. Control Center Header (Status + Master Switch)
            HStack(spacing: Space.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(vm.statusColor.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: vm.statusSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(vm.statusColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("PrivacyGuard")
                        .font(.headline)
                    Text(vm.statusText)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { vm.isEnabled },
                    set: { vm.onToggleEnabled?($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }

            // 2. Interception Mode Segmented Switcher (always-blue active pill)
            PopoverModeSegmentedControl(
                selection: vm.mode,
                isEnabled: vm.isGuardActive,
                popupTitle: l10n.t("弹窗确认", "Popup Confirm"),
                silentTitle: l10n.t("静默脱敏", "Silent Redact")
            ) { newMode in
                vm.onSelectMode?(newMode)
            }

            // 3. Compact Status Strip
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Label(
                        l10n.t("监控 \(vm.monitoredAppCount) 个应用", "\(vm.monitoredAppCount) Apps"),
                        systemImage: "app.badge.checkmark"
                    )
                    Spacer()
                    Label(
                        vm.externalRulesLoaded
                            ? l10n.t("\(vm.ruleCount) 条规则（含外部）", "\(vm.ruleCount) Rules (+Custom)")
                            : l10n.t("\(vm.ruleCount) 条内置规则", "\(vm.ruleCount) Built-in Rules"),
                        systemImage: "shield.lefthalf.filled"
                    )
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)

                let summaryDisplay = vm.lastEventSummary.isEmpty
                    ? l10n.t("暂无拦截记录", "No interceptions yet")
                    : vm.lastEventSummary
                Text(l10n.t("最近：\(summaryDisplay)", "Latest: \(summaryDisplay)"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(summaryDisplay)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )

            Divider()

            // 4. Quick Actions
            VStack(spacing: 2) {
                if vm.isEnabled {
                    PopoverActionRow(
                        title: vm.remainingPauseSeconds > 0
                            ? l10n.t("立即恢复防护", "Resume Protection Now")
                            : l10n.t("暂停防护 5 分钟", "Pause for 5 Minutes"),
                        symbol: vm.remainingPauseSeconds > 0 ? "play.circle" : "pause.circle"
                    ) {
                        vm.onTogglePause5Min?()
                    }
                }

                PopoverActionRow(
                    title: l10n.t("测试拦截弹窗", "Test Interception Popup"),
                    symbol: "macwindow.badge.plus"
                ) {
                    vm.onTestPopup?()
                }

                PopoverActionRow(
                    title: l10n.t("重新加载规则", "Reload Rules"),
                    symbol: "arrow.clockwise"
                ) {
                    vm.onReloadRules?()
                }

                PopoverActionRow(
                    title: l10n.t("隐藏菜单栏图标（纯后台）", "Hide Menu Bar Icon"),
                    symbol: "eye.slash"
                ) {
                    vm.onHideMenuBarIcon?()
                }

                PopoverActionRow(
                    title: l10n.t("打开配置目录", "Open Config Folder"),
                    symbol: "gearshape.2"
                ) {
                    vm.onOpenConfigDir?()
                }

                PopoverActionRow(
                    title: l10n.t("查看审计日志目录", "Open Audit Logs Folder"),
                    symbol: "folder"
                ) {
                    vm.onOpenLogDir?()
                }
            }

            Divider()

            // 5. Footer: Main Window + Quit
            HStack(spacing: Space.sm) {
                PopoverFooterButton(
                    title: l10n.t("打开主界面…", "Open Main Window…"),
                    symbol: "slider.horizontal.3"
                ) {
                    vm.onOpenMainWindow?()
                }

                Spacer()

                PopoverFooterButton(
                    title: l10n.t("退出", "Quit"),
                    symbol: "power",
                    destructive: true
                ) {
                    vm.onQuit?()
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 296)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PopoverModeSegmentedControl: View {
    let selection: GuardMode
    let isEnabled: Bool
    let popupTitle: String
    let silentTitle: String
    let onSelect: (GuardMode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            segmentButton(title: popupTitle, mode: .popupConfirm)
            segmentButton(title: silentTitle, mode: .silentRedact)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
        .opacity(isEnabled ? 1.0 : 0.5)
        .disabled(!isEnabled)
    }

    private func segmentButton(title: String, mode: GuardMode) -> some View {
        let isSelected = (selection == mode)
        return Button {
            guard selection != mode else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                onSelect(mode)
            }
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(isSelected ? Color(nsColor: .systemBlue) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PopoverActionRow: View {
    let title: String
    let symbol: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(hovering ? .primary : .secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, Space.sm)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct PopoverFooterButton: View {
    let title: String
    let symbol: String
    var destructive: Bool = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                Text(title)
                    .font(.callout)
            }
            .foregroundStyle(destructive && hovering ? Color.red : Color.primary)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
