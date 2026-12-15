import AppKit
import Foundation

enum MenuBarIconState {
    case active
    case paused
    case alert
}

enum IconLoader {
    static func menuBarIcon(for state: MenuBarIconState) -> NSImage? {
        let baseName: String
        let isTemplate: Bool
        let sfFallback: String

        switch state {
        case .active:
            baseName = "menubar_active"
            isTemplate = true
            sfFallback = "shield.lefthalf.filled"
        case .paused:
            baseName = "menubar_paused"
            isTemplate = true
            sfFallback = "shield.slash"
        case .alert:
            baseName = "menubar_alert"
            isTemplate = true
            sfFallback = "exclamationmark.shield.fill"
        }

        if let img = loadBundledImage(named: baseName) {
            img.size = NSSize(width: 18, height: 18)
            img.isTemplate = isTemplate
            return img
        }

        if let symbol = NSImage(systemSymbolName: sfFallback, accessibilityDescription: "PrivacyGuard") {
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            let configured = symbol.withSymbolConfiguration(config) ?? symbol
            configured.isTemplate = isTemplate
            return configured
        }
        return nil
    }

    static func appIcon() -> NSImage? {
        if let bundled = Bundle.main.image(forResource: "AppIcon") {
            return bundled
        }
        if let img = loadBundledImage(named: "AppIcon-1024") {
            return img
        }
        return NSApp.applicationIconImage
    }

    private static func loadBundledImage(named baseName: String) -> NSImage? {
        // 1. Standard .app bundle Resources (supports @2x automatically via NSImage(named:) or explicit URL)
        if let img = Bundle.main.image(forResource: baseName) {
            return img
        }

        // 2. Explicit search in Resources/Icons for dev runs
        let candidates: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("Icons"),
            Bundle.main.resourceURL,
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Icons")
        ].compactMap { $0 }

        for dir in candidates {
            let url2x = dir.appendingPathComponent("\(baseName)@2x.png")
            let url1x = dir.appendingPathComponent("\(baseName).png")
            if FileManager.default.fileExists(atPath: url2x.path),
               let rep2x = NSImageRep(contentsOf: url2x) {
                let image = NSImage(size: NSSize(width: rep2x.pixelsWide / 2, height: rep2x.pixelsHigh / 2))
                image.addRepresentation(rep2x)
                if FileManager.default.fileExists(atPath: url1x.path),
                   let rep1x = NSImageRep(contentsOf: url1x) {
                    image.addRepresentation(rep1x)
                }
                return image
            }
            if FileManager.default.fileExists(atPath: url1x.path),
               let img = NSImage(contentsOf: url1x) {
                return img
            }
        }
        return nil
    }
}
