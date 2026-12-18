import Foundation

enum SelfTestRunner {
    static func run() -> Int32 {
        let engine = RuleEngine(externalRulePath: "/nonexistent/pii-rules.json")
        let scanner = ScannerService(ruleEngine: engine)

        struct Case {
            let name: String
            let input: String
            let expectSensitive: Bool
            let expectedSubstrings: [String]
            let forbiddenSubstrings: [String]
        }

        let cases: [Case] = [
            Case(
                name: "手机号与重复一致性",
                input: "联系张三 13812345678，备用还是 13812345678，邮箱 test.user@company.com",
                expectSensitive: true,
                expectedSubstrings: ["138****5678", "[EMAIL_1]"],
                forbiddenSubstrings: ["13812345678", "test.user@company.com"]
            ),
            Case(
                name: "OpenAI API Key 与数据库连接串优先级",
                input: "OPENAI_KEY=sk-proj-abcdefghijklmnopqrstuvwxyz123456 DB=mysql://admin:SuperSecret99@10.20.30.40:3306/prod",
                expectSensitive: true,
                expectedSubstrings: ["[API_KEY_1]", "[DB_URI_1]"],
                forbiddenSubstrings: ["sk-proj-abcdefghijklmnopqrstuvwxyz123456", "SuperSecret99", "10.20.30.40"]
            ),
            Case(
                name: "私钥块、GitHub Token、AWS Key、Anthropic Key 与 JWT 全覆盖",
                input: """
                -----BEGIN RSA PRIVATE KEY-----
                MIIEowIBAAKCAQEA0Z3VS5JJcds3xfn/ygWyF8PbnGy0AHB7Mhg
                -----END RSA PRIVATE KEY-----
                GH=ghp_1234567890abcdefghij1234567890
                AWS=AKIAIOSFODNN7EXAMPLE
                CLAUDE=sk-ant-api03-abcdefghijklmnopqrstuvwxyz123456
                JWT=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U
                """,
                expectSensitive: true,
                expectedSubstrings: ["[PRIVATE_KEY_1]", "[GITHUB_TOKEN_1]", "[AWS_ACCESS_KEY_1]", "[ANTHROPIC_KEY_1]", "[JWT_TOKEN_1]"],
                forbiddenSubstrings: ["MIIEowIBAAKCAQEA", "ghp_1234567890", "AKIAIOSFODNN7EXAMPLE", "sk-ant-api03", "eyJhbGciOiJIUzI1NiJ9"]
            ),
            Case(
                name: "占位符敏感配置键值对不误报",
                input: "password=\"changeme\" api_key=\"<YOUR_API_KEY>\" secret=\"********\" token=undefined",
                expectSensitive: false,
                expectedSubstrings: ["changeme", "<YOUR_API_KEY>"],
                forbiddenSubstrings: ["[SECRET_KV_1]"]
            ),
            Case(
                name: "合法身份证号校验通过（GB 11643-1999）",
                input: "证件号 11010519491231002X",
                expectSensitive: true,
                expectedSubstrings: ["110105********002X"],
                forbiddenSubstrings: ["11010519491231002X"]
            ),
            Case(
                name: "JSON 凭证、带前缀环境变量与 Bearer Token 覆盖",
                input: "{\"password\": \"MySuperSecret123\", \"api_key\": \"live_9876543210abcdef\"} DB_PASSWORD=SuperSecret99 CLIENT_SECRET=my_oauth_secret_9988 Authorization: Bearer tok_live_abcdefghijklmnop1234",
                expectSensitive: true,
                expectedSubstrings: ["[SECRET_KV_1]", "[BEARER_TOKEN_1]"],
                forbiddenSubstrings: ["MySuperSecret123", "live_9876543210abcdef", "SuperSecret99", "my_oauth_secret_9988", "tok_live_abcdefghijklmnop1234"]
            ),
            Case(
                name: "非法校验位与非法公历日期假身份证号不误报",
                input: "伪造编号 110101199001011234 与 2月31日假号 110105199002310023 不应触发脱敏",
                expectSensitive: false,
                expectedSubstrings: ["110101199001011234", "110105199002310023"],
                forbiddenSubstrings: ["********"]
            ),
            Case(
                name: "合法银行卡 Luhn 校验与假订单号过滤",
                input: "真实卡号 6222020200001234562 假单号 6222020200001234561",
                expectSensitive: true,
                expectedSubstrings: ["6222********4562", "6222020200001234561"],
                forbiddenSubstrings: ["6222020200001234562"]
            ),
            Case(
                name: "内网 IP 命中与回环/子网掩码忽略",
                input: "节点 192.168.10.25 掩码 255.255.255.0 回环 127.0.0.1",
                expectSensitive: true,
                expectedSubstrings: ["[IP_ADDR_1]", "255.255.255.0", "127.0.0.1"],
                forbiddenSubstrings: ["192.168.10.25"]
            ),
            Case(
                name: "含 Emoji 多字节 UTF-16 坐标与高亮对齐",
                input: "🔒紧急联系人📱 13988887777 📧 dev@example.org",
                expectSensitive: true,
                expectedSubstrings: ["🔒紧急联系人📱 139****7777 📧 [EMAIL_1]"],
                forbiddenSubstrings: ["13988887777", "dev@example.org"]
            ),
            Case(
                name: "普通技术文本无误报",
                input: "今天下午三点在会议室讨论 Go 微服务架构设计与分布式事务方案。",
                expectSensitive: false,
                expectedSubstrings: ["Go 微服务架构设计"],
                forbiddenSubstrings: ["[PHONE", "[API_KEY", "[EMAIL"]
            )
        ]

        var passed = 0
        for testCase in cases {
            let result = scanner.scan(testCase.input, checkHotReload: false)
            var ok = (result.hasSensitiveData == testCase.expectSensitive)
            for sub in testCase.expectedSubstrings where !result.redactedText.contains(sub) {
                ok = false
            }
            for sub in testCase.forbiddenSubstrings where result.redactedText.contains(sub) {
                ok = false
            }
            // Verify UTF-16 highlight span integrity on both original and redacted strings
            let origNS = testCase.input as NSString
            let redNS = result.redactedText as NSString
            for span in result.matches {
                let oRange = NSRange(location: span.startUTF16, length: span.lengthUTF16)
                let rRange = NSRange(location: span.redactedStartUTF16, length: span.redactedLengthUTF16)
                if NSMaxRange(oRange) > origNS.length || origNS.substring(with: oRange) != span.matchedText {
                    ok = false
                }
                if NSMaxRange(rRange) > redNS.length || redNS.substring(with: rRange) != span.replacementText {
                    ok = false
                }
            }
            if ok {
                passed += 1
                print("[PASS] \(testCase.name)")
            } else {
                fputs("[FAIL] \(testCase.name)\n  output: \(result.redactedText)\n", stderr)
            }
        }

        // Test UTF-8 safe prefix slicing across multi-byte CJK & Emoji boundaries
        let boundarySample = "🔒手机13812345678尾部文本"
        let (pref, suff) = ClipboardMonitor.splitPrefixByUTF8Bytes(boundarySample, maxBytes: 12)
        if pref.utf8.count <= 12 && (pref + suff) == boundarySample && !pref.isEmpty && !suff.isEmpty {
            passed += 1
            print("[PASS] 超长文本 UTF-8 多字节前段安全切片")
        } else {
            fputs("[FAIL] 超长文本 UTF-8 多字节前段安全切片\n", stderr)
        }

        // Test short-string partialMask (e.g., 7-char China License Plate preset)
        let platePassed = runLicensePlatePartialMaskTest()
        if platePassed {
            passed += 1
            print("[PASS] 短字符串局部掩码（车牌号 沪AD12345 -> 沪A****45）")
        } else {
            fputs("[FAIL] 短字符串局部掩码（车牌号）\n", stderr)
        }

        // Test backward-compatible AppConfig decoding (legacy config.json without language/maxScanSizeKB)
        let compatPassed = runLegacyConfigCompatibilityTest()
        if compatPassed {
            passed += 1
            print("[PASS] 旧版 config.json 向后兼容解码测试")
        } else {
            fputs("[FAIL] 旧版 config.json 向后兼容解码测试\n", stderr)
        }

        // Test bilingual switching, localization persistence, and audit zero-plaintext guarantee
        let uiChecksPassed = runViewModelAndBilingualQATests(scanner: scanner)
        if uiChecksPassed {
            passed += 1
            print("[PASS] 主界面状态机、双语切换、自定义规则与零明文审计日志测试")
        } else {
            fputs("[FAIL] 主界面状态机、双语切换、自定义规则与零明文审计日志测试\n", stderr)
        }

        // Test prompt clipboard ownership guard (do not overwrite newer clipboard items like screenshots)
        let promptGuardPassed =
            ClipboardMonitor.shouldMutateClipboardForPromptAction(expectedChangeCount: 101, currentChangeCount: 101)
            && !ClipboardMonitor.shouldMutateClipboardForPromptAction(expectedChangeCount: 101, currentChangeCount: 102)
            && !ClipboardMonitor.shouldMutateClipboardForPromptAction(expectedChangeCount: nil, currentChangeCount: 101)
        if promptGuardPassed {
            passed += 1
            print("[PASS] 弹窗期间外部变更剪贴板（如截图）不覆盖保护测试")
        } else {
            fputs("[FAIL] 弹窗期间外部变更剪贴板（如截图）不覆盖保护测试\n", stderr)
        }

        // Test pasteboard skip logic (pure image/file skipped, rich text with embedded image NOT skipped)
        let pasteboardSkipPassed =
            ClipboardMonitor.shouldSkipPasteboard(types: [.png, .tiff], text: nil)
            && ClipboardMonitor.shouldSkipPasteboard(types: [.string, .fileURL], text: "/tmp/a.txt")
            && ClipboardMonitor.shouldSkipPasteboard(types: [.string, .png], text: "image.png")
            && !ClipboardMonitor.shouldSkipPasteboard(types: [.string, .html, .tiff], text: "API Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456")
            && !ClipboardMonitor.shouldSkipPasteboard(types: [.string], text: "13812345678")
        if pasteboardSkipPassed {
            passed += 1
            print("[PASS] 粘贴板类型智能过滤（跳过纯图片/文件，保留富文本含图拷贝）")
        } else {
            fputs("[FAIL] 粘贴板类型智能过滤\n", stderr)
        }

        let total = cases.count + 6
        print("Self-test summary: \(passed)/\(total) passed.")
        return passed == total ? 0 : 1
    }

    private static func runLicensePlatePartialMaskTest() -> Bool {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("privacy-guard-plate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let extPath = tempDir.appendingPathComponent("pii-rules.json").path
        let extEngine = RuleEngine(externalRulePath: extPath)
        guard let plateTemplate = RuleDemoTemplate.presets.first(where: { $0.rule.id == "cn_license_plate" }) else {
            return false
        }
        do {
            try extEngine.saveExternalRules([plateTemplate.rule])
            let res = ScannerService(ruleEngine: extEngine).scan("车辆 沪AD12345 进场", checkHotReload: false)
            return res.hasSensitiveData && res.redactedText.contains("沪A****45") && !res.redactedText.contains("沪AD12345")
        } catch {
            return false
        }
    }

    private static func runLegacyConfigCompatibilityTest() -> Bool {
        let legacyJSON = """
        {
          "mode": "silent_redact",
          "enabled": true,
          "autoDiscoverAIApps": false,
          "monitoredApps": { "com.openai.chat": "ChatGPT" },
          "disabledApps": ["com.openai.codex"]
        }
        """
        guard let data = legacyJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return false
        }
        return decoded.mode == .silentRedact
            && decoded.maxScanSizeKB == 2048
            && decoded.showMainWindowOnLoginLaunch == true
            && decoded.showMenuBarIcon == true
            && decoded.monitoredApps["com.openai.chat"] == "ChatGPT"
            && decoded.disabledApps == ["com.openai.codex"]
    }

    private static func runViewModelAndBilingualQATests(scanner: ScannerService) -> Bool {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("privacy-guard-selftest-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let configStore = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        let appDiscovery = AppDiscovery(configStore: configStore)
        let auditLogger = AuditLogger(logDirectory: tempDir.appendingPathComponent("logs", isDirectory: true))
        let monitor = ClipboardMonitor(
            scanner: scanner,
            configStore: configStore,
            appDiscovery: appDiscovery,
            auditLogger: auditLogger
        )
        let vm = MainViewModel(
            configStore: configStore,
            scanner: scanner,
            appDiscovery: appDiscovery,
            monitor: monitor,
            auditLogger: auditLogger
        )

        // 1. All 5 tabs selectable and update activeTab cleanly
        for tab in MainTab.allCases {
            vm.selectedTab = tab
            vm.refreshForActiveTab()
            guard vm.activeTab == tab else { return false }
        }

        // 2. Bilingual switching & persistence
        vm.setLanguage(.en)
        guard vm.language == .en, L10n.isEnglish, MainTab.general.title == "General" else { return false }
        guard L10n.category("密钥凭证") == "Credentials" else { return false }
        configStore.flushPendingSaves()
        let reloadedStore = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        guard reloadedStore.config.language == .en else { return false }

        vm.setLanguage(.zhHans)
        guard vm.language == .zhHans, !L10n.isEnglish, MainTab.general.title == "通用设置" else { return false }

        // 3. Guard pause / resume / toggle
        vm.setGuardEnabled(true)
        guard vm.isGuardActive else { return false }
        vm.togglePause5Minutes()
        guard vm.remainingPauseSeconds > 0, !vm.isGuardActive else { return false }
        vm.togglePause5Minutes()
        guard vm.remainingPauseSeconds == 0, vm.isGuardActive else { return false }

        // 4. Mode, max scan size & login launch window behavior switching + disk persistence
        vm.setMode(.silentRedact)
        guard vm.mode == .silentRedact else { return false }
        vm.setMaxScanSizeKB(5120)
        guard vm.maxScanSizeKB == 5120 else { return false }
        guard vm.showMainWindowOnLoginLaunch == true else { return false }
        vm.setShowMainWindowOnLoginLaunch(false)
        guard vm.showMainWindowOnLoginLaunch == false else { return false }
        configStore.flushPendingSaves()
        let reloadedLoginPrefOff = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        guard reloadedLoginPrefOff.config.showMainWindowOnLoginLaunch == false else { return false }
        vm.setShowMainWindowOnLoginLaunch(true)
        configStore.flushPendingSaves()
        let reloadedLoginPrefOn = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        guard reloadedLoginPrefOn.config.showMainWindowOnLoginLaunch == true else { return false }
        guard AppDelegate.shouldStartInBackground(launchInBackgroundArg: false, launchedAsLoginItem: true, showMainWindowOnLoginLaunch: false) else { return false }
        guard !AppDelegate.shouldStartInBackground(launchInBackgroundArg: false, launchedAsLoginItem: true, showMainWindowOnLoginLaunch: true) else { return false }
        guard !AppDelegate.shouldStartInBackground(launchInBackgroundArg: false, launchedAsLoginItem: false, showMainWindowOnLoginLaunch: false) else { return false }
        guard AppDelegate.shouldStartInBackground(launchInBackgroundArg: true, launchedAsLoginItem: false, showMainWindowOnLoginLaunch: true) else { return false }

        guard vm.showMenuBarIcon == true else { return false }
        vm.setShowMenuBarIcon(false)
        guard vm.showMenuBarIcon == false else { return false }
        configStore.flushPendingSaves()
        let reloadedMenuBarOff = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        guard reloadedMenuBarOff.config.showMenuBarIcon == false else { return false }
        vm.setShowMenuBarIcon(true)
        configStore.flushPendingSaves()
        let reloadedMenuBarOn = ConfigStore(directory: tempDir.appendingPathComponent("config", isDirectory: true))
        guard reloadedMenuBarOn.config.showMenuBarIcon == true else { return false }

        // 5. Rule category filter
        vm.selectedRuleCategory = "密钥凭证"
        guard !vm.filteredRules.isEmpty, vm.filteredRules.allSatisfy({ $0.category == "密钥凭证" }) else { return false }
        vm.selectedRuleCategory = "全部"
        guard vm.filteredRules.count == vm.ruleItems.count else { return false }

        // 6. Sandbox live redaction
        vm.sandboxInput = "测试 13912345678"
        vm.runSandboxScan()
        guard !vm.sandboxSummaries.isEmpty else { return false }
        vm.sandboxInput = "纯普通文本"
        vm.runSandboxScan()
        guard vm.sandboxSummaries.isEmpty else { return false }

        // 7. External custom rules CRUD round-trip
        let extPath = tempDir.appendingPathComponent("pii-rules.json").path
        let extEngine = RuleEngine(externalRulePath: extPath)
        let customRule = PIIRule(
            id: "test_emp_id",
            name: "测试工号",
            category: "个人隐私",
            pattern: #"\bEMP-\d{6}\b"#,
            placeholder: "EMP_ID",
            style: .placeholder,
            priority: 65,
            enabled: true
        )
        do {
            try extEngine.saveExternalRules([customRule])
            let loaded = extEngine.loadExternalRules()
            guard loaded.count == 1, loaded.first?.id == "test_emp_id" else { return false }
            let extScanner = ScannerService(ruleEngine: extEngine)
            let res = extScanner.scan("工号 EMP-123456", checkHotReload: false)
            guard res.hasSensitiveData, res.redactedText.contains("[EMP_ID_1]") else { return false }
            try extEngine.saveExternalRules([])
            guard extEngine.loadExternalRules().isEmpty else { return false }
        } catch {
            return false
        }

        // 8. Audit logger metadata-only guarantee (never persists raw secrets)
        let secretPayload = "API Key: sk-proj-supersecretvalue1234567890"
        let scanRes = scanner.scan(secretPayload, checkHotReload: false)
        auditLogger.record(action: "redacted", appBundleID: "com.openai.chat", appName: "ChatGPT", result: scanRes)
        // Wait briefly for async audit write
        Thread.sleep(forTimeInterval: 0.15)
        if let logContent = try? String(contentsOf: auditLogger.logFileURL, encoding: .utf8) {
            if logContent.contains("sk-proj-supersecretvalue1234567890") {
                return false
            }
            if !logContent.contains("openai_api_key") || !logContent.contains("com.openai.chat") {
                return false
            }
        } else {
            return false
        }

        return true
    }
}
