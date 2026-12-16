import Foundation
import SwiftUI

extension Notification.Name {
    static let appLanguageDidChange = Notification.Name("org.privacyguard.app.languageDidChange")
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"

    var id: Self { self }

    var nativeDisplayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    static var systemDefault: AppLanguage {
        if let preferred = Locale.preferredLanguages.first?.lowercased(),
           preferred.hasPrefix("zh") {
            return .zhHans
        }
        return .en
    }
}

final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    @Published var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            NotificationCenter.default.post(name: .appLanguageDidChange, object: language)
        }
    }

    private init() {
        self.language = AppLanguage.systemDefault
    }

    var isEnglish: Bool {
        language == .en
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        guard language != newLanguage else { return }
        if Thread.isMainThread {
            self.language = newLanguage
        } else {
            DispatchQueue.main.async {
                self.language = newLanguage
            }
        }
    }

    func t(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }

    func categoryName(_ canonicalCategory: String) -> String {
        guard isEnglish else { return canonicalCategory }
        switch canonicalCategory {
        case "全部": return "All"
        case "密钥凭证": return "Credentials"
        case "内部资产": return "Internal Assets"
        case "个人隐私": return "Personal PII"
        case "网络资产": return "Network Assets"
        case "自定义": return "Custom"
        default: return canonicalCategory
        }
    }

    func ruleName(id: String, fallback: String) -> String {
        guard isEnglish else { return fallback }
        switch id {
        case "private_key_block": return "Private Key Block"
        case "db_connection_uri": return "Database Connection URI"
        case "anthropic_api_key": return "Anthropic API Key"
        case "openai_api_key": return "OpenAI / DeepSeek API Key"
        case "github_token": return "GitHub Token"
        case "aws_access_key": return "AWS Access Key"
        case "jwt_token": return "JWT Token"
        case "bearer_token": return "Bearer Token"
        case "generic_secret_kv": return "Secret Key-Value Pair"
        case "cn_id_card": return "China Resident ID"
        case "cn_mobile_phone": return "China Mobile Phone"
        case "bank_card": return "Bank Card Number"
        case "email_address": return "Email Address"
        case "ipv4_address": return "IPv4 Address"
        case "internal_corp_domain": return "Internal Corporate Domain"
        case "custom_employee_id": return "Employee ID"
        case "internal_webhook": return "WeCom / Feishu Webhook"
        case "aliyun_access_key": return "Alibaba Cloud AccessKey"
        case "cn_license_plate": return "China License Plate"
        default: return fallback
        }
    }

    func summaryDescription(for summaries: [ScanFindingSummary]) -> String {
        let sep = isEnglish ? ", " : "，"
        return summaries.map { "\(ruleName(id: $0.ruleID, fallback: $0.ruleName)) ×\($0.count)" }
            .joined(separator: sep)
    }
}

enum L10n {
    static var isEnglish: Bool { LocalizationManager.shared.isEnglish }

    static func t(_ zh: String, _ en: String) -> String {
        LocalizationManager.shared.t(zh, en)
    }

    static func category(_ canonical: String) -> String {
        LocalizationManager.shared.categoryName(canonical)
    }

    static func ruleName(id: String, fallback: String) -> String {
        LocalizationManager.shared.ruleName(id: id, fallback: fallback)
    }

    static func summaryDescription(for summaries: [ScanFindingSummary]) -> String {
        LocalizationManager.shared.summaryDescription(for: summaries)
    }
}
