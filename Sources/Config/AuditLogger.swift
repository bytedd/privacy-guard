import Foundation

struct AuditEvent: Codable {
    let timestamp: String
    let action: String
    let appBundleID: String
    let appName: String
    let ruleIDs: [String]
    let matchCount: Int
    let originalLength: Int
}

final class AuditLogger {
    let logFileURL: URL
    private let ioQueue = DispatchQueue(label: "org.privacyguard.app.audit-io", qos: .utility)
    private let stateLock = NSLock()
    private let maxInMemoryEvents = 200
    private let maxLogFileBytes: UInt64 = 2 * 1024 * 1024 // 2 MB cap
    private let keepLinesOnRotate = 1000

    private var cachedEvents: [AuditEvent] = []
    private var totalCount: Int = 0
    private let isoFormatter: ISO8601DateFormatter

    var eventCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return totalCount
    }

    init(logDirectory: URL? = nil) {
        let logDir: URL
        if let logDirectory = logDirectory {
            logDir = logDirectory
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            logDir = home.appendingPathComponent("Library/Logs/PrivacyGuard", isDirectory: true)
        }
        try? FileManager.default.createDirectory(
            at: logDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        self.logFileURL = logDir.appendingPathComponent("audit.jsonl")
        self.isoFormatter = ISO8601DateFormatter()
        self.isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        loadInitialCacheAsync()
    }

    private func loadInitialCacheAsync() {
        let fileURL = self.logFileURL
        let maxInMem = self.maxInMemoryEvents
        ioQueue.async { [weak self] in
            guard let self = self,
                  let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                return
            }
            let decoder = JSONDecoder()
            let lines = content.split(separator: "\n", omittingEmptySubsequences: true)
            var events: [AuditEvent] = []
            for line in lines.suffix(maxInMem).reversed() {
                if let data = line.data(using: .utf8),
                   let event = try? decoder.decode(AuditEvent.self, from: data) {
                    events.append(event)
                }
            }
            self.stateLock.lock()
            self.cachedEvents = Array((self.cachedEvents + events).prefix(maxInMem))
            self.totalCount += lines.count
            self.stateLock.unlock()
        }
    }

    func record(
        action: String,
        appBundleID: String,
        appName: String,
        result: ScanResult
    ) {
        stateLock.lock()
        let timestamp = isoFormatter.string(from: Date())
        // Strictly metadata only — never log raw clipboard text or matched values.
        let event = AuditEvent(
            timestamp: timestamp,
            action: action,
            appBundleID: appBundleID,
            appName: appName,
            ruleIDs: result.summaries.map { $0.ruleID },
            matchCount: result.matches.count,
            originalLength: result.originalLength
        )
        cachedEvents.insert(event, at: 0)
        if cachedEvents.count > maxInMemoryEvents {
            cachedEvents.removeLast(cachedEvents.count - maxInMemoryEvents)
        }
        totalCount += 1
        stateLock.unlock()

        let fileURL = self.logFileURL
        let maxBytes = self.maxLogFileBytes
        let keepLines = self.keepLinesOnRotate

        ioQueue.async { [weak self] in
            guard let data = try? JSONEncoder().encode(event),
                  var line = String(data: data, encoding: .utf8) else {
                return
            }
            line.append("\n")
            guard let lineData = line.data(using: .utf8) else { return }

            let fm = FileManager.default
            if fm.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: lineData)
            } else {
                try? lineData.write(to: fileURL, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            }

            // Rotate/truncate if log file grows beyond 2 MB
            if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
               let size = attrs[.size] as? UInt64,
               size > maxBytes,
               let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                let lines = content.split(separator: "\n", omittingEmptySubsequences: true)
                let kept = lines.suffix(keepLines)
                let trimmed = kept.joined(separator: "\n") + "\n"
                if (try? trimmed.write(to: fileURL, atomically: true, encoding: .utf8)) != nil {
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
                    if let self = self {
                        self.stateLock.lock()
                        self.totalCount = kept.count
                        self.stateLock.unlock()
                    }
                }
            }
        }
    }

    func readRecentEvents(limit: Int = 80) -> [AuditEvent] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return Array(cachedEvents.prefix(limit))
    }
}
