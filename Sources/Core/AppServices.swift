import Foundation

/// Central dependency container wiring all core services once at startup.
final class AppServices {
    let configStore: ConfigStore
    let scanner: ScannerService
    let auditLogger: AuditLogger
    let appDiscovery: AppDiscovery
    let monitor: ClipboardMonitor

    init(
        configDirectory: URL? = nil,
        logDirectory: URL? = nil,
        scanner: ScannerService = ScannerService()
    ) {
        self.configStore = ConfigStore(directory: configDirectory)
        self.scanner = scanner
        self.auditLogger = AuditLogger(logDirectory: logDirectory)
        self.appDiscovery = AppDiscovery(configStore: self.configStore)
        self.monitor = ClipboardMonitor(
            scanner: self.scanner,
            configStore: self.configStore,
            appDiscovery: self.appDiscovery,
            auditLogger: self.auditLogger
        )
    }

    func shutdown() {
        monitor.stop()
        configStore.flushPendingSaves()
    }
}
