import Foundation

struct AppConfig: Codable {
    var mode: GuardMode
    var enabled: Bool
    var autoDiscoverAIApps: Bool
    var maxScanSizeKB: Int                // 0 = unlimited; default 2048 (2 MB)
    var language: AppLanguage             // UI language ("zh-Hans" | "en")
    var showMainWindowOnLoginLaunch: Bool // true = show main window on login launch (default); false = silent background/menu bar
    var showMenuBarIcon: Bool             // true = show status item in menu bar (default); false = completely silent background
    var monitoredApps: [String: String]   // bundleID -> displayName
    var disabledApps: [String]            // user explicitly unchecked bundleIDs

    enum CodingKeys: String, CodingKey {
        case mode, enabled, autoDiscoverAIApps, maxScanSizeKB, language, showMainWindowOnLoginLaunch, showMenuBarIcon, monitoredApps, disabledApps
    }

    init(
        mode: GuardMode,
        enabled: Bool,
        autoDiscoverAIApps: Bool,
        maxScanSizeKB: Int = 2048,
        language: AppLanguage = AppLanguage.systemDefault,
        showMainWindowOnLoginLaunch: Bool = true,
        showMenuBarIcon: Bool = true,
        monitoredApps: [String: String],
        disabledApps: [String]
    ) {
        self.mode = mode
        self.enabled = enabled
        self.autoDiscoverAIApps = autoDiscoverAIApps
        self.maxScanSizeKB = maxScanSizeKB
        self.language = language
        self.showMainWindowOnLoginLaunch = showMainWindowOnLoginLaunch
        self.showMenuBarIcon = showMenuBarIcon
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
        self.showMainWindowOnLoginLaunch = try c.decodeIfPresent(Bool.self, forKey: .showMainWindowOnLoginLaunch) ?? def.showMainWindowOnLoginLaunch
        self.showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? def.showMenuBarIcon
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
            showMainWindowOnLoginLaunch: true,
            showMenuBarIcon: true,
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
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "org.privacyguard.app.config-io", qos: .utility)
    private var _config: AppConfig

    var config: AppConfig {
        lock.lock()
        defer { lock.unlock() }
        return _config
    }

    init(directory: URL? = nil) {
        let dir: URL
        if let directory = directory {
            dir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            dir = appSupport.appendingPathComponent("PrivacyGuard", isDirectory: true)
        }
        try? FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        self.configURL = dir.appendingPathComponent("config.json")
        self._config = AppConfig.defaultConfig()
        load()
    }

    func load() {
        let loadedLanguage: AppLanguage
        if FileManager.default.fileExists(atPath: configURL.path),
           let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            lock.lock()
            self._config = decoded
            lock.unlock()
            loadedLanguage = decoded.language
        } else {
            lock.lock()
            loadedLanguage = self._config.language
            lock.unlock()
            save()
        }
        LocalizationManager.shared.setLanguage(loadedLanguage)
    }

    func save() {
        let snapshot = config
        let url = configURL
        ioQueue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }

    func flushPendingSaves() {
        ioQueue.sync {}
    }

    func setMode(_ mode: GuardMode) {
        lock.lock()
        _config.mode = mode
        lock.unlock()
        save()
    }

    func setEnabled(_ enabled: Bool) {
        lock.lock()
        _config.enabled = enabled
        lock.unlock()
        save()
    }

    func setAutoDiscover(_ enabled: Bool) {
        lock.lock()
        _config.autoDiscoverAIApps = enabled
        lock.unlock()
        save()
    }

    func setMaxScanSizeKB(_ kb: Int) {
        lock.lock()
        _config.maxScanSizeKB = max(0, kb)
        lock.unlock()
        save()
    }

    func setLanguage(_ language: AppLanguage) {
        lock.lock()
        _config.language = language
        lock.unlock()
        LocalizationManager.shared.setLanguage(language)
        save()
    }

    func setShowMainWindowOnLoginLaunch(_ show: Bool) {
        lock.lock()
        _config.showMainWindowOnLoginLaunch = show
        lock.unlock()
        save()
    }

    func setShowMenuBarIcon(_ show: Bool) {
        lock.lock()
        _config.showMenuBarIcon = show
        lock.unlock()
        save()
    }

    func isMonitored(bundleID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _config.monitoredApps[bundleID] != nil
    }

    func isManuallyDisabled(bundleID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _config.disabledApps.contains(bundleID)
    }

    func setMonitored(bundleID: String, displayName: String, monitored: Bool) {
        lock.lock()
        if monitored {
            _config.monitoredApps[bundleID] = displayName
            _config.disabledApps.removeAll { $0 == bundleID }
        } else {
            _config.monitoredApps.removeValue(forKey: bundleID)
            if !_config.disabledApps.contains(bundleID) {
                _config.disabledApps.append(bundleID)
            }
        }
        lock.unlock()
        save()
    }

    @discardableResult
    func registerAutoDiscoveredApp(bundleID: String, displayName: String) -> Bool {
        lock.lock()
        guard _config.autoDiscoverAIApps,
              !_config.disabledApps.contains(bundleID),
              _config.monitoredApps[bundleID] == nil else {
            lock.unlock()
            return false
        }
        _config.monitoredApps[bundleID] = displayName
        lock.unlock()
        save()
        return true
    }
}
