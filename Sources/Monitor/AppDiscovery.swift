import AppKit
import Foundation

final class AppDiscovery {
    static let knownAIBundleIDs: Set<String> = [
        "com.openai.codex",
        "com.openai.chat",
        "com.deepseek.dsh",
        "com.deepseek.chat",
        "com.moonshot.kimi",
        "ai.moonshot.kimi",
        "com.kimi.desktop",
        "com.anthropic.claudefordesktop",
        "com.bytedance.doubao",
        "com.tencent.yuanbao",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf"
    ]

    static let aiKeywords: [String] = [
        "codex", "chatgpt", "deepseek", "kimi",
        "claude", "doubao", "yuanbao", "qwen", "tongyi",
        "cursor", "windsurf"
    ]

    private let configStore: ConfigStore

    init(configStore: ConfigStore) {
        self.configStore = configStore
    }

    func isRecognizedAIClient(bundleID: String, appName: String) -> Bool {
        let lowerBundle = bundleID.lowercased()
        if Self.knownAIBundleIDs.contains(lowerBundle) {
            return true
        }
        let lowerName = appName.lowercased()
        if lowerName == "dsh" {
            return true
        }
        for kw in Self.aiKeywords {
            if lowerBundle.contains(kw) || lowerName.contains(kw) {
                return true
            }
        }
        return false
    }

    @discardableResult
    func scanInstalledApplications() -> [MonitoredAppInfo] {
        guard configStore.config.autoDiscoverAIApps else { return [] }

        let searchDirs = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]

        var newlyAdded: [MonitoredAppInfo] = []
        let fm = FileManager.default

        for dir in searchDirs {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in entries where entry.pathExtension.lowercased() == "app" {
                let plistURL = entry.appendingPathComponent("Contents/Info.plist")
                guard let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
                      let bundleID = dict["CFBundleIdentifier"] as? String,
                      !bundleID.isEmpty else {
                    continue
                }
                let displayName = (dict["CFBundleDisplayName"] as? String)
                    ?? (dict["CFBundleName"] as? String)
                    ?? entry.deletingPathExtension().lastPathComponent

                if isRecognizedAIClient(bundleID: bundleID, appName: displayName) {
                    if configStore.registerAutoDiscoveredApp(bundleID: bundleID, displayName: displayName) {
                        newlyAdded.append(
                            MonitoredAppInfo(
                                bundleID: bundleID,
                                displayName: displayName,
                                autoDiscovered: true
                            )
                        )
                    }
                }
            }
        }

        // Also inspect currently running regular apps
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let info = inspectRunningApplication(app) {
                newlyAdded.append(info)
            }
        }

        return newlyAdded
    }

    @discardableResult
    func inspectRunningApplication(_ app: NSRunningApplication) -> MonitoredAppInfo? {
        guard configStore.config.autoDiscoverAIApps else { return nil }
        guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { return nil }
        // Never monitor ourselves
        if bundleID == Bundle.main.bundleIdentifier {
            return nil
        }
        let name = app.localizedName ?? bundleID
        guard isRecognizedAIClient(bundleID: bundleID, appName: name) else { return nil }

        if configStore.registerAutoDiscoveredApp(bundleID: bundleID, displayName: name) {
            return MonitoredAppInfo(bundleID: bundleID, displayName: name, autoDiscovered: true)
        }
        return nil
    }
}
