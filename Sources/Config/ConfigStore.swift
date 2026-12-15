import Foundation

struct AppConfig: Codable {
    var mode: GuardMode
    var enabled: Bool
    var autoDiscoverAIApps: Bool
    var maxScanSizeKB: Int                // 0 = unlimited; default 2048 (2 MB)
    var language: AppLanguage             // UI language ("zh-Hans" | "en")
    var monitoredApps: [String: String]   // bundleID -> displayName
    var disabledApps: [String]            // user explicitly unchecked bundleIDs

    enum CodingKeys: String, CodingKey {
        case mode, enabled, autoDiscoverAIApps, maxScanSizeKB, language, monitoredApps, disabledApps
    }

    init(
        mode: GuardMode,
        enabled: Bool,
        autoDiscoverAIApps: Bool,
        maxScanSizeKB: Int = 2048,
        language: AppLanguage = AppLanguage.systemDefault,
        monitoredApps: [String: String],
        disabledApps: [String]
    ) {
        self.mode = mode
        self.enabled = enabled
        self.autoDiscoverAIApps = autoDiscoverAIApps
        self.maxScanSizeKB = maxScanSizeKB
        self.language = language
        self.monitoredApps = monitoredApps
        self.disabledApps = disabledApps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppConfig.defaultConfig()
        self.mode = try c.decodeIfPresent(GuardMode.self, forKey: .mode) ?? def.mode
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? def.enabled
        self.autoDiscoverAIApps = try c.decodeIfPresent(Bool.self, forKey: .autoDiscoverAIApps) ?? def.autoDiscoverAIApps
        self.maxScanSizeKB = try c.decodeIfPresent(Int.self, forKey: .maxScanSizeKB) ?? def.maxScanSizeKB
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? def.language
        self.monitoredApps = try c.decodeIfPresent([String: String].self, forKey: .monitoredApps) ?? def.monitoredApps
        self.disabledApps = try c.decodeIfPresent([String].self, forKey: .disabledApps) ?? def.disabledApps
    }

    static func defaultConfig() -> AppConfig {
        return AppConfig(
            mode: .popupConfirm,
            enabled: true,
            autoDiscoverAIApps: true,
            maxScanSizeKB: 2048,
            language: AppLanguage.systemDefault,
            monitoredApps: [
                "com.openai.codex": "Codex",
                "com.openai.chat": "ChatGPT",
                "com.deepseek.dsh": "DeepSeek (dsh)",
                "com.moonshot.kimi": "Kimi",
                "com.anthropic.claudefordesktop": "Claude"
            ],
            disabledApps: []
        )
    }
}

final class ConfigStore {
    let configURL: URL
    private(set) var config: AppConfig

    init(directory: URL? = nil) {
        let dir: URL
        if let directory = directory {
            dir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            dir = appSupport.appendingPathComponent("PrivacyGuard", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.configURL = dir.appendingPathComponent("config.json")
        self.config = AppConfig.defaultConfig()
        load()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: configURL.path),
              let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            LocalizationManager.shared.setLanguage(config.language)
            save()
            return
        }
        self.config = decoded
        LocalizationManager.shared.setLanguage(decoded.language)
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    func setMode(_ mode: GuardMode) {
        config.mode = mode
        save()
    }

    func setEnabled(_ enabled: Bool) {
        config.enabled = enabled
        save()
    }

    func setAutoDiscover(_ enabled: Bool) {
        config.autoDiscoverAIApps = enabled
        save()
    }

    func setMaxScanSizeKB(_ kb: Int) {
        config.maxScanSizeKB = max(0, kb)
        save()
    }

    func setLanguage(_ language: AppLanguage) {
        config.language = language
        LocalizationManager.shared.setLanguage(language)
        save()
    }

    func isMonitored(bundleID: String) -> Bool {
        return config.monitoredApps[bundleID] != nil
    }

    func isManuallyDisabled(bundleID: String) -> Bool {
        return config.disabledApps.contains(bundleID)
    }

    func setMonitored(bundleID: String, displayName: String, monitored: Bool) {
        if monitored {
            config.monitoredApps[bundleID] = displayName
            config.disabledApps.removeAll { $0 == bundleID }
        } else {
            config.monitoredApps.removeValue(forKey: bundleID)
            if !config.disabledApps.contains(bundleID) {
                config.disabledApps.append(bundleID)
            }
        }
        save()
    }

    @discardableResult
    func registerAutoDiscoveredApp(bundleID: String, displayName: String) -> Bool {
        guard config.autoDiscoverAIApps else { return false }
        guard !isManuallyDisabled(bundleID: bundleID) else { return false }
        if config.monitoredApps[bundleID] == nil {
            config.monitoredApps[bundleID] = displayName
            save()
            return true
        }
        return false
    }
}
