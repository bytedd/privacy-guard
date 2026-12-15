import Foundation

enum GuardMode: String, Codable, CaseIterable {
    case popupConfirm = "popup_confirm"
    case silentRedact = "silent_redact"

    var displayName: String {
        switch self {
        case .popupConfirm:
            return L10n.t("弹窗确认（默认）", "Popup Confirm (Default)")
        case .silentRedact:
            return L10n.t("静默自动脱敏", "Silent Auto-Redact")
        }
    }
}

enum RedactionStyle: String, Codable {
    case placeholder
    case partialMask
}

struct PIIRule: Codable, Hashable {
    let id: String
    let name: String
    let category: String
    let pattern: String
    let placeholder: String
    let style: RedactionStyle
    let priority: Int
    let enabled: Bool

    init(
        id: String,
        name: String,
        category: String,
        pattern: String,
        placeholder: String,
        style: RedactionStyle = .placeholder,
        priority: Int = 50,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.pattern = pattern
        self.placeholder = placeholder
        self.style = style
        self.priority = priority
        self.enabled = enabled
    }
}

struct ExternalRuleFile: Codable {
    let version: Int?
    let rules: [PIIRule]
}

struct MatchSpan: Codable, Equatable {
    let ruleID: String
    let ruleName: String
    let category: String
    let placeholder: String
    let style: RedactionStyle
    let priority: Int
    let startUTF16: Int
    let lengthUTF16: Int
    let redactedStartUTF16: Int
    let redactedLengthUTF16: Int
    let matchedText: String
    let replacementText: String
}

struct ScanFindingSummary: Codable, Equatable {
    let ruleID: String
    let ruleName: String
    let category: String
    let count: Int
}

struct ScanResult: Codable, Equatable {
    let hasSensitiveData: Bool
    let originalLength: Int
    let redactedText: String
    let matches: [MatchSpan]
    let summaries: [ScanFindingSummary]

    var summaryDescription: String {
        L10n.summaryDescription(for: summaries)
    }
}

struct MonitoredAppInfo: Codable, Equatable, Hashable {
    let bundleID: String
    let displayName: String
    let autoDiscovered: Bool
}
