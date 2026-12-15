import AppKit
import Foundation
import SwiftUI

struct RuleDemoTemplate: Identifiable {
    let rule: PIIRule
    let summary: String
    let sampleText: String

    var id: String { rule.id }

    static let presets: [RuleDemoTemplate] = [
        RuleDemoTemplate(
            rule: PIIRule(
                id: "internal_corp_domain",
                name: "公司内网域名",
                category: "内部资产",
                pattern: #"\b[a-zA-Z0-9-]+\.(?:internal|corp|intra)\.[a-zA-Z0-9.-]+\b"#,
                placeholder: "CORP_DOMAIN",
                style: .placeholder,
                priority: 72,
                enabled: true
            ),
            summary: "匹配 *.internal.* / *.corp.* / *.intra.* 内网服务域名",
            sampleText: "gitlab.corp.example.com"
        ),
        RuleDemoTemplate(
            rule: PIIRule(
                id: "custom_employee_id",
                name: "员工工号",
                category: "个人隐私",
                pattern: #"\bEMP-\d{6}\b"#,
                placeholder: "EMP_ID",
                style: .placeholder,
                priority: 65,
                enabled: true
            ),
            summary: "匹配 EMP- 开头的 6 位员工编号",
            sampleText: "EMP-042819"
        ),
        RuleDemoTemplate(
            rule: PIIRule(
                id: "internal_webhook",
                name: "企业微信/飞书 Webhook",
                category: "密钥凭证",
                pattern: #"https://qyapi\.weixin\.qq\.com/cgi-bin/webhook/send\?key=[A-Za-z0-9-]+|https://open\.feishu\.cn/open-apis/bot/v2/hook/[A-Za-z0-9-]+"#,
                placeholder: "WEBHOOK_URL",
                style: .placeholder,
                priority: 86,
                enabled: true
            ),
            summary: "防止群机器人 Webhook 地址连同 key 泄露给外部模型",
            sampleText: "https://open.feishu.cn/open-apis/bot/v2/hook/abc123-def456"
        ),
        RuleDemoTemplate(
            rule: PIIRule(
                id: "aliyun_access_key",
                name: "阿里云 AccessKey",
                category: "密钥凭证",
                pattern: #"\bLTAI[A-Za-z0-9]{12,20}\b"#,
                placeholder: "ALIYUN_AK",
                style: .placeholder,
                priority: 88,
                enabled: true
            ),
            summary: "匹配 LTAI 开头的阿里云 AccessKey ID",
            sampleText: "LTAI5tAbCdEfGh123456"
        ),
        RuleDemoTemplate(
            rule: PIIRule(
                id: "cn_license_plate",
                name: "中国车牌号",
                category: "个人隐私",
                pattern: #"[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼][A-Z][A-HJ-NP-Z0-9]{5,6}"#,
                placeholder: "PLATE",
                style: .partialMask,
                priority: 60,
                enabled: true
            ),
            summary: "匹配普通蓝牌及新能源绿牌（局部掩码）",
            sampleText: "沪AD12345"
        )
    ]
}

struct CustomRulesSheetView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var customRules: [PIIRule] = []
    @State private var editingRuleID: String? = nil

    // Form fields
    @State private var ruleID: String = ""
    @State private var ruleName: String = ""
    @State private var category: String = "密钥凭证"
    @State private var style: RedactionStyle = .placeholder
    @State private var placeholder: String = "CUSTOM_PII"
    @State private var priority: Int = 70
    @State private var pattern: String = ""
    @State private var testInput: String = ""
    @State private var saveError: String? = nil

    private let categoryOptions = ["密钥凭证", "内部资产", "个人隐私", "网络资产", "自定义"]

    private var regexValidationError: String? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            _ = try NSRegularExpression(pattern: trimmed, options: [])
            return nil
        } catch {
            return "正则表达式语法有误：\(error.localizedDescription)"
        }
    }

    private var regexTestMatches: [String] {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !testInput.isEmpty,
              let regex = try? NSRegularExpression(pattern: trimmed, options: []) else {
            return []
        }
        let ns = testInput as NSString
        let matches = regex.matches(in: testInput, options: [], range: NSRange(location: 0, length: ns.length))
        return matches.prefix(5).compactMap {
            $0.range.length > 0 ? ns.substring(with: $0.range) : nil
        }
    }

    private var canSaveForm: Bool {
        let hasName = !ruleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasID = !effectiveRuleID.isEmpty
        let hasPattern = !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPlaceholder = (style == .partialMask) || !placeholder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasName && hasID && hasPattern && hasPlaceholder && regexValidationError == nil
    }

    private var effectiveRuleID: String {
        let raw = ruleID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            return raw.replacingOccurrences(of: " ", with: "_")
        }
        return ""
    }

    var body: some View {
        VStack(spacing: 0) {
            // Sheet Header
            HStack(alignment: .center, spacing: Space.md) {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义敏感规则")
                        .font(.headline)
                    Text("保存至 \(vm.scanner.ruleEngine.externalRulePath) · 修改后立即生效")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button("在访达中显示") {
                    vm.revealExternalRulesInFinder()
                }
                .buttonStyle(.link)
                .font(.caption)

                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.lg)

            Divider()

            // Main Two-Column Content: Left Demo Templates | Right User Rules & Editor
            HSplitView {
                leftDemoPane
                    .frame(minWidth: 270, idealWidth: 310, maxWidth: 350)

                rightCustomPane
                    .frame(minWidth: 440, maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: 840, height: 600)
        .onAppear {
            reloadFromDisk()
        }
    }

    // MARK: - Left Pane: Demo Templates

    private var leftDemoPane: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("规则示例模板")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("点击「添加示例」可直接导入右侧并保存，也可导入后再微调。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.lg)

            ScrollView {
                VStack(spacing: Space.md) {
                    ForEach(RuleDemoTemplate.presets) { demo in
                        let alreadyAdded = customRules.contains { $0.id == demo.rule.id }
                        VStack(alignment: .leading, spacing: Space.sm) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(demo.rule.name)
                                    .font(.callout)
                                    .fontWeight(.semibold)
                                Spacer()
                                Text(demo.rule.category)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                    .foregroundStyle(.secondary)
                            }

                            Text(demo.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(demo.rule.pattern)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                        .fill(Color(NSColor.textBackgroundColor))
                                )

                            HStack {
                                Text("示例：\(demo.sampleText)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                Spacer()
                                if alreadyAdded {
                                    Button("已添加 · 编辑") {
                                        if let existing = customRules.first(where: { $0.id == demo.rule.id }) {
                                            beginEditing(existing, sample: demo.sampleText)
                                        }
                                    }
                                    .controlSize(.small)
                                } else {
                                    Button("添加示例") {
                                        addDemoRule(demo)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(Space.md)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                .fill(Color(NSColor.controlBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                )
                        )
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.bottom, Space.lg)
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Right Pane: Saved Custom Rules + Add/Edit Form

    private var rightCustomPane: some View {
        VStack(spacing: 0) {
            // Top: User's Saved Custom Rules List
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    Text("我的自定义规则（\(customRules.count)）")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Spacer()
                    if editingRuleID != nil {
                        Button("新建规则") {
                            resetForm()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.lg)

                if customRules.isEmpty {
                    VStack(spacing: Space.xs) {
                        Image(systemName: "tray")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("暂无自定义规则")
                            .font(.callout)
                            .fontWeight(.medium)
                        Text("可从左侧一键导入示例，或在下方表单新建并保存")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 130)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .fill(Color.primary.opacity(0.03))
                    )
                    .padding(.horizontal, Space.lg)
                } else {
                    ScrollView {
                        VStack(spacing: Space.sm) {
                            ForEach(customRules, id: \.id) { rule in
                                customRuleRow(rule)
                            }
                        }
                        .padding(.horizontal, Space.lg)
                        .padding(.bottom, Space.sm)
                    }
                    .frame(minHeight: 130, maxHeight: 210)
                }
            }

            Divider()
                .padding(.top, Space.sm)

            // Bottom: Add / Edit Form
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    HStack {
                        Text(editingRuleID == nil ? "新增规则" : "编辑规则：\(editingRuleID ?? "")")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                        if let err = saveError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                        GridRow {
                            Text("规则名称")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            TextField("例如：员工工号", text: $ruleName)
                                .textFieldStyle(.roundedBorder)

                            Text("规则 ID")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .trailing)
                            TextField("例如：custom_emp_id", text: $ruleID)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .disabled(editingRuleID != nil)
                        }

                        GridRow {
                            Text("规则分类")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            Picker("", selection: $category) {
                                ForEach(categoryOptions, id: \.self) { cat in
                                    Text(cat).tag(cat)
                                }
                            }
                            .labelsHidden()

                            Text("优先级")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .trailing)
                            Stepper(value: $priority, in: 1...100) {
                                Text("\(priority)")
                                    .monospacedDigit()
                            }
                        }

                        GridRow {
                            Text("脱敏方式")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            Picker("", selection: $style) {
                                Text("占位符 [TAG_N]").tag(RedactionStyle.placeholder)
                                Text("局部掩码").tag(RedactionStyle.partialMask)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)

                            Text("占位符")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .trailing)
                            TextField("例如：EMP_ID", text: $placeholder)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .disabled(style == .partialMask)
                        }

                        GridRow {
                            Text("正则表达式")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            TextField(#"例如：\bEMP-\d{6}\b"#, text: $pattern)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .gridCellColumns(3)
                        }

                        GridRow {
                            Text("正则测试")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            TextField("输入一段文本实时测试上方正则是否命中", text: $testInput)
                                .textFieldStyle(.roundedBorder)
                                .gridCellColumns(3)
                        }
                    }

                    if let regexErr = regexValidationError {
                        Label(regexErr, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if !testInput.isEmpty {
                        if regexTestMatches.isEmpty {
                            Label("测试文本未命中当前正则", systemImage: "minus.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Label("命中示例：\(regexTestMatches.joined(separator: "、"))", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }

                    HStack {
                        if editingRuleID != nil {
                            Button("取消编辑") {
                                resetForm()
                            }
                        } else {
                            Button("清空") {
                                resetForm()
                            }
                        }

                        Spacer()

                        Button(editingRuleID == nil ? "保存并生效" : "更新并生效") {
                            saveFormRule()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSaveForm)
                    }
                }
                .padding(Space.lg)
            }
        }
    }

    private func customRuleRow(_ rule: PIIRule) -> some View {
        HStack(spacing: Space.md) {
            Toggle("", isOn: Binding(
                get: { rule.enabled },
                set: { toggleRuleEnabled(id: rule.id, enabled: $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    Text(rule.name)
                        .font(.callout)
                        .fontWeight(.medium)
                    Text(rule.id)
                        .font(.caption2)
                        .fontDesign(.monospaced)
                        .foregroundStyle(.secondary)
                }
                Text(rule.pattern)
                    .font(.caption2)
                    .fontDesign(.monospaced)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(rule.style == .partialMask ? "局部掩码" : "[\(rule.placeholder)_N]")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button("编辑") {
                beginEditing(rule)
            }
            .controlSize(.small)

            Button(role: .destructive) {
                deleteRule(id: rule.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .help("删除此自定义规则")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(editingRuleID == rule.id ? Color.accentColor.opacity(0.08) : Color(NSColor.controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(editingRuleID == rule.id ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    // MARK: - Actions

    private func reloadFromDisk() {
        customRules = vm.scanner.ruleEngine.loadExternalRules()
    }

    private func persistRules(_ updated: [PIIRule]) {
        do {
            try vm.scanner.ruleEngine.saveExternalRules(updated)
            customRules = updated
            saveError = nil
            vm.reloadRules()
        } catch {
            saveError = "保存失败：\(error.localizedDescription)"
        }
    }

    private func addDemoRule(_ demo: RuleDemoTemplate) {
        var updated = customRules
        if let idx = updated.firstIndex(where: { $0.id == demo.rule.id }) {
            updated[idx] = demo.rule
        } else {
            updated.append(demo.rule)
        }
        persistRules(updated)
        beginEditing(demo.rule, sample: demo.sampleText)
    }

    private func toggleRuleEnabled(id: String, enabled: Bool) {
        var updated = customRules
        guard let idx = updated.firstIndex(where: { $0.id == id }) else { return }
        let old = updated[idx]
        updated[idx] = PIIRule(
            id: old.id,
            name: old.name,
            category: old.category,
            pattern: old.pattern,
            placeholder: old.placeholder,
            style: old.style,
            priority: old.priority,
            enabled: enabled
        )
        persistRules(updated)
    }

    private func deleteRule(id: String) {
        let updated = customRules.filter { $0.id != id }
        if editingRuleID == id {
            resetForm()
        }
        persistRules(updated)
    }

    private func beginEditing(_ rule: PIIRule, sample: String = "") {
        editingRuleID = rule.id
        ruleID = rule.id
        ruleName = rule.name
        category = categoryOptions.contains(rule.category) ? rule.category : "自定义"
        style = rule.style
        placeholder = rule.placeholder
        priority = rule.priority
        pattern = rule.pattern
        if !sample.isEmpty {
            testInput = sample
        }
        saveError = nil
    }

    private func saveFormRule() {
        let finalID = effectiveRuleID
        let finalName = ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalPlaceholder = placeholder.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingEnabled = customRules.first(where: { $0.id == finalID })?.enabled ?? true

        let newRule = PIIRule(
            id: finalID,
            name: finalName,
            category: category,
            pattern: finalPattern,
            placeholder: finalPlaceholder.isEmpty ? "CUSTOM_PII" : finalPlaceholder,
            style: style,
            priority: priority,
            enabled: existingEnabled
        )

        var updated = customRules
        if let idx = updated.firstIndex(where: { $0.id == finalID }) {
            updated[idx] = newRule
        } else {
            updated.append(newRule)
        }
        persistRules(updated)
        resetForm()
    }

    private func resetForm() {
        editingRuleID = nil
        ruleID = ""
        ruleName = ""
        category = "密钥凭证"
        style = .placeholder
        placeholder = "CUSTOM_PII"
        priority = 70
        pattern = ""
        testInput = ""
        saveError = nil
    }
}
