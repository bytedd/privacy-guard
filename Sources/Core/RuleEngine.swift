import Foundation

struct CompiledRule {
    let rule: PIIRule
    let regex: NSRegularExpression
}

final class RuleEngine {
    static let defaultExternalRulePath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.datasec/pii-rules.json"
    }()

    private let lock = NSLock()
    private var _compiledRules: [CompiledRule] = []
    private var _externalRulesLoaded: Bool = false
    private var _externalRuleCount: Int = 0
    private var lastExternalModDate: Date?
    private var lastStatCheckDate: Date?
    private let statCheckThrottleInterval: TimeInterval = 5.0
    let externalRulePath: String

    var compiledRules: [CompiledRule] {
        lock.lock()
        defer { lock.unlock() }
        return _compiledRules
    }

    var externalRulesLoaded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _externalRulesLoaded
    }

    var externalRuleCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _externalRuleCount
    }

    init(externalRulePath: String = RuleEngine.defaultExternalRulePath) {
        self.externalRulePath = externalRulePath
        reloadRules()
    }

    static func builtInRules() -> [PIIRule] {
        return [
            // 1. Private Keys & Certificates (highest priority)
            PIIRule(
                id: "private_key_block",
                name: "私钥块",
                category: "密钥凭证",
                pattern: #"-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----[\s\S]+?-----END (?:RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----"#,
                placeholder: "PRIVATE_KEY",
                style: .placeholder,
                priority: 100
            ),
            // 2. Database Connection Strings with Credentials
            PIIRule(
                id: "db_connection_uri",
                name: "数据库连接串",
                category: "内部资产",
                pattern: #"(?:mysql|postgres|postgresql|mongodb(?:\+srv)?|redis|rediss|amqp)://[^\s:@/]+:[^\s@/]+@[^\s/]+"#,
                placeholder: "DB_URI",
                style: .placeholder,
                priority: 95
            ),
            // 3. LLM & Cloud API Keys
            PIIRule(
                id: "anthropic_api_key",
                name: "Anthropic API Key",
                category: "密钥凭证",
                pattern: #"\bsk-ant-[A-Za-z0-9_-]{20,}\b"#,
                placeholder: "ANTHROPIC_KEY",
                style: .placeholder,
                priority: 92
            ),
            PIIRule(
                id: "openai_api_key",
                name: "OpenAI/DeepSeek API Key",
                category: "密钥凭证",
                pattern: #"\bsk-(?:proj-)?[A-Za-z0-9_-]{20,}\b"#,
                placeholder: "API_KEY",
                style: .placeholder,
                priority: 90
            ),
            PIIRule(
                id: "github_token",
                name: "GitHub Token",
                category: "密钥凭证",
                pattern: #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b|\bgithub_pat_[A-Za-z0-9_]{30,}\b"#,
                placeholder: "GITHUB_TOKEN",
                style: .placeholder,
                priority: 90
            ),
            PIIRule(
                id: "aws_access_key",
                name: "AWS Access Key",
                category: "密钥凭证",
                pattern: #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#,
                placeholder: "AWS_ACCESS_KEY",
                style: .placeholder,
                priority: 88
            ),
            PIIRule(
                id: "jwt_token",
                name: "JWT Token",
                category: "密钥凭证",
                pattern: #"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b"#,
                placeholder: "JWT_TOKEN",
                style: .placeholder,
                priority: 85
            ),
            PIIRule(
                id: "bearer_token",
                name: "Bearer Token",
                category: "密钥凭证",
                pattern: #"(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{16,}\b"#,
                placeholder: "BEARER_TOKEN",
                style: .placeholder,
                priority: 84
            ),
            PIIRule(
                id: "generic_secret_kv",
                name: "敏感配置键值对",
                category: "密钥凭证",
                pattern: #"(?i)(?<![A-Za-z0-9_])["']?(?:[A-Za-z0-9_-]{0,48}(?:password|passwd|pwd|secret|api_?key|access_?token|auth_?token|private_?key))["']?\s*[:=]\s*["']?[^\s"',;}{]{6,}["']?"#,
                placeholder: "SECRET_KV",
                style: .placeholder,
                priority: 80
            ),
            // 4. Personal Identifiable Information (PII)
            PIIRule(
                id: "cn_id_card",
                name: "中国身份证号",
                category: "个人隐私",
                pattern: #"(?<![0-9])[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[0-9Xx](?![0-9])"#,
                placeholder: "ID_CARD",
                style: .partialMask,
                priority: 75
            ),
            PIIRule(
                id: "cn_mobile_phone",
                name: "中国手机号",
                category: "个人隐私",
                pattern: #"(?<![0-9])(?:\+?86[-\s]?)?1[3-9]\d{9}(?![0-9])"#,
                placeholder: "PHONE",
                style: .partialMask,
                priority: 70
            ),
            PIIRule(
                id: "bank_card",
                name: "银行卡号",
                category: "个人隐私",
                pattern: #"(?<![0-9])(?:62\d{14,17}|4\d{15}|5[1-5]\d{14})(?![0-9])"#,
                placeholder: "BANK_CARD",
                style: .partialMask,
                priority: 68
            ),
            PIIRule(
                id: "email_address",
                name: "电子邮箱",
                category: "个人隐私",
                pattern: #"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b"#,
                placeholder: "EMAIL",
                style: .placeholder,
                priority: 60
            ),
            // 5. Network / Internal Infrastructure
            PIIRule(
                id: "ipv4_address",
                name: "IPv4 地址",
                category: "网络资产",
                pattern: #"(?<![0-9.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![0-9.])"#,
                placeholder: "IP_ADDR",
                style: .placeholder,
                priority: 50
            )
        ]
    }

    @discardableResult
    func reloadIfModified() -> Bool {
        let now = Date()
        lock.lock()
        if let lastCheck = lastStatCheckDate, now.timeIntervalSince(lastCheck) < statCheckThrottleInterval {
            lock.unlock()
            return false
        }
        lastStatCheckDate = now
        let prevModDate = lastExternalModDate
        let wasLoaded = _externalRulesLoaded
        lock.unlock()

        guard FileManager.default.fileExists(atPath: externalRulePath) else {
            if wasLoaded {
                reloadRules()
                return true
            }
            return false
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: externalRulePath),
              let modDate = attrs[.modificationDate] as? Date else {
            return false
        }
        if prevModDate != modDate {
            reloadRules()
            return true
        }
        return false
    }

    func reloadRules() {
        var ruleMap: [String: PIIRule] = [:]
        for r in Self.builtInRules() {
            ruleMap[r.id] = r
        }

        var loadedExternal = false
        var extCount = 0
        var modDate: Date? = nil

        if FileManager.default.fileExists(atPath: externalRulePath),
           let data = try? Data(contentsOf: URL(fileURLWithPath: externalRulePath)) {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: externalRulePath),
               let m = attrs[.modificationDate] as? Date {
                modDate = m
            }

            let decoder = JSONDecoder()
            var loaded: [PIIRule] = []
            if let wrapped = try? decoder.decode(ExternalRuleFile.self, from: data) {
                loaded = wrapped.rules
            } else if let array = try? decoder.decode([PIIRule].self, from: data) {
                loaded = array
            }

            if !loaded.isEmpty {
                loadedExternal = true
                extCount = loaded.count
                for r in loaded {
                    ruleMap[r.id] = r
                }
            }
        }

        let sortedRules = ruleMap.values
            .filter { $0.enabled }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                return lhs.id < rhs.id
            }

        var compiled: [CompiledRule] = []
        for rule in sortedRules {
            if let regex = try? NSRegularExpression(pattern: rule.pattern, options: []) {
                compiled.append(CompiledRule(rule: rule, regex: regex))
            }
        }

        lock.lock()
        self._compiledRules = compiled
        self._externalRulesLoaded = loadedExternal
        self._externalRuleCount = extCount
        self.lastExternalModDate = modDate
        self.lastStatCheckDate = Date()
        lock.unlock()
    }

    func loadExternalRules() -> [PIIRule] {
        guard FileManager.default.fileExists(atPath: externalRulePath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: externalRulePath)) else {
            return []
        }
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(ExternalRuleFile.self, from: data) {
            return wrapped.rules
        }
        if let array = try? decoder.decode([PIIRule].self, from: data) {
            return array
        }
        return []
    }

    func saveExternalRules(_ rules: [PIIRule]) throws {
        let url = URL(fileURLWithPath: externalRulePath)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let payload = ExternalRuleFile(version: 1, rules: rules)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        reloadRules()
    }
}
