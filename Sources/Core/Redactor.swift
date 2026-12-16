import Foundation

final class Redactor {
    struct RawHit {
        let rule: PIIRule
        let range: NSRange
        let matchedText: String
    }

    func redact(text: String, compiledRules: [CompiledRule]) -> ScanResult {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else {
            return ScanResult(
                hasSensitiveData: false,
                originalLength: 0,
                redactedText: text,
                matches: [],
                summaries: []
            )
        }

        let activeRules = compiledRules.filter { Self.canRulePotentiallyMatch(ruleID: $0.rule.id, in: nsText) }
        guard !activeRules.isEmpty else {
            return ScanResult(
                hasSensitiveData: false,
                originalLength: text.count,
                redactedText: text,
                matches: [],
                summaries: []
            )
        }

        var rawHits: [RawHit] = []
        if nsText.length >= 131_072 && activeRules.count > 1 {
            // Parallel per-rule regex execution on large payloads (>= 128 KB).
            // Each slot is written exclusively by its own index; deterministic merging follows below.
            var perRuleHits = [[RawHit]](repeating: [], count: activeRules.count)
            perRuleHits.withUnsafeMutableBufferPointer { buffer in
                DispatchQueue.concurrentPerform(iterations: activeRules.count) { idx in
                    let compiled = activeRules[idx]
                    let matches = compiled.regex.matches(in: text, options: [], range: fullRange)
                    var localHits: [RawHit] = []
                    localHits.reserveCapacity(matches.count)
                    for match in matches {
                        guard match.range.length > 0 else { continue }
                        let snippet = nsText.substring(with: match.range)
                        if shouldIgnoreFalsePositive(ruleID: compiled.rule.id, matchedText: snippet) {
                            continue
                        }
                        localHits.append(RawHit(rule: compiled.rule, range: match.range, matchedText: snippet))
                    }
                    buffer[idx] = localHits
                }
            }
            for hits in perRuleHits {
                rawHits.append(contentsOf: hits)
            }
        } else {
            for compiled in activeRules {
                let matches = compiled.regex.matches(in: text, options: [], range: fullRange)
                for match in matches {
                    guard match.range.length > 0 else { continue }
                    let snippet = nsText.substring(with: match.range)
                    if shouldIgnoreFalsePositive(ruleID: compiled.rule.id, matchedText: snippet) {
                        continue
                    }
                    rawHits.append(RawHit(rule: compiled.rule, range: match.range, matchedText: snippet))
                }
            }
        }

        guard !rawHits.isEmpty else {
            return ScanResult(
                hasSensitiveData: false,
                originalLength: text.count,
                redactedText: text,
                matches: [],
                summaries: []
            )
        }

        // Resolve overlaps: higher priority first, then longer match, then earlier location
        let sortedByPrecedence = rawHits.sorted { a, b in
            if a.rule.priority != b.rule.priority {
                return a.rule.priority > b.rule.priority
            }
            if a.range.length != b.range.length {
                return a.range.length > b.range.length
            }
            return a.range.location < b.range.location
        }

        // Maintain accepted spans sorted by start location for O(N log N) overlap arbitration.
        var accepted: [RawHit] = []
        accepted.reserveCapacity(min(sortedByPrecedence.count, 64))
        for candidate in sortedByPrecedence {
            let candStart = candidate.range.location
            let candEnd = NSMaxRange(candidate.range)

            // Binary search for first accepted span with location >= candStart
            var lo = 0
            var hi = accepted.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if accepted[mid].range.location < candStart {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }

            var overlaps = false
            if lo > 0 && NSMaxRange(accepted[lo - 1].range) > candStart {
                overlaps = true
            }
            if !overlaps && lo < accepted.count && accepted[lo].range.location < candEnd {
                overlaps = true
            }
            if !overlaps {
                accepted.insert(candidate, at: lo)
            }
        }

        // Already sorted in document order so placeholder numbering and offset shifts are deterministic
        let ordered = accepted

        var placeholderCounter: [String: Int] = [:]
        var valueMapping: [String: String] = [:]
        var finalSpans: [MatchSpan] = []
        var utf16Delta = 0

        for hit in ordered {
            let mapKey = "\(hit.rule.id)::\(hit.matchedText)"
            let replacement: String
            if let existing = valueMapping[mapKey] {
                replacement = existing
            } else {
                replacement = makeReplacement(
                    for: hit,
                    placeholderCounter: &placeholderCounter
                )
                valueMapping[mapKey] = replacement
            }

            let repUTF16Len = (replacement as NSString).length
            let redactedStart = hit.range.location + utf16Delta
            utf16Delta += (repUTF16Len - hit.range.length)

            finalSpans.append(
                MatchSpan(
                    ruleID: hit.rule.id,
                    ruleName: hit.rule.name,
                    category: hit.rule.category,
                    placeholder: hit.rule.placeholder,
                    style: hit.rule.style,
                    priority: hit.rule.priority,
                    startUTF16: hit.range.location,
                    lengthUTF16: hit.range.length,
                    redactedStartUTF16: redactedStart,
                    redactedLengthUTF16: repUTF16Len,
                    matchedText: hit.matchedText,
                    replacementText: replacement
                )
            )
        }

        // Apply replacements from back to front
        let mutable = NSMutableString(string: text)
        for span in finalSpans.reversed() {
            let r = NSRange(location: span.startUTF16, length: span.lengthUTF16)
            mutable.replaceCharacters(in: r, with: span.replacementText)
        }

        // Build summaries grouped by ruleID preserving first-seen order
        var countsByRule: [String: (ruleName: String, category: String, count: Int)] = [:]
        var orderOfRules: [String] = []
        for span in finalSpans {
            if countsByRule[span.ruleID] == nil {
                orderOfRules.append(span.ruleID)
                countsByRule[span.ruleID] = (span.ruleName, span.category, 1)
            } else {
                countsByRule[span.ruleID]!.count += 1
            }
        }
        let summaries = orderOfRules.compactMap { id -> ScanFindingSummary? in
            guard let item = countsByRule[id] else { return nil }
            return ScanFindingSummary(
                ruleID: id,
                ruleName: item.ruleName,
                category: item.category,
                count: item.count
            )
        }

        return ScanResult(
            hasSensitiveData: !finalSpans.isEmpty,
            originalLength: text.count,
            redactedText: mutable as String,
            matches: finalSpans,
            summaries: summaries
        )
    }

    private func makeReplacement(
        for hit: RawHit,
        placeholderCounter: inout [String: Int]
    ) -> String {
        switch hit.rule.style {
        case .partialMask:
            return partialMask(hit.matchedText, ruleID: hit.rule.id)
        case .placeholder:
            let tag = hit.rule.placeholder
            let nextIndex = (placeholderCounter[tag] ?? 0) + 1
            placeholderCounter[tag] = nextIndex
            return "[\(tag)_\(nextIndex)]"
        }
    }

    private func partialMask(_ value: String, ruleID: String) -> String {
        let chars = Array(value)
        if ruleID == "cn_mobile_phone", chars.count >= 11 {
            let prefix = String(chars.prefix(chars.count - 8))
            let suffix = String(chars.suffix(4))
            return "\(prefix)****\(suffix)"
        }
        if ruleID == "cn_id_card", chars.count == 18 {
            let prefix = String(chars.prefix(6))
            let suffix = String(chars.suffix(4))
            return "\(prefix)********\(suffix)"
        }
        if chars.count >= 12 {
            let prefix = String(chars.prefix(4))
            let suffix = String(chars.suffix(4))
            return "\(prefix)********\(suffix)"
        }
        if chars.count >= 6 {
            let prefix = String(chars.prefix(2))
            let suffix = String(chars.suffix(2))
            let maskLen = max(3, chars.count - 4)
            return "\(prefix)\(String(repeating: "*", count: maskLen))\(suffix)"
        }
        if chars.count >= 4 {
            let prefix = String(chars.prefix(1))
            let suffix = String(chars.suffix(1))
            return "\(prefix)***\(suffix)"
        }
        return "[REDACTED]"
    }

    /// 100% lossless fast-path pre-check using necessary literal substrings of each built-in rule.
    /// Custom/external rule IDs always return `true`.
    private static func canRulePotentiallyMatch(ruleID: String, in text: NSString) -> Bool {
        func contains(_ needle: String, caseInsensitive: Bool = false) -> Bool {
            let opts: NSString.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
            return text.range(of: needle, options: opts).location != NSNotFound
        }

        switch ruleID {
        case "private_key_block":
            return contains("-----BEGIN ") && contains("-----END ")
        case "db_connection_uri":
            return contains("://") && contains("@")
        case "anthropic_api_key":
            return contains("sk-ant-")
        case "openai_api_key":
            return contains("sk-")
        case "github_token":
            return contains("ghp_") || contains("gho_") || contains("ghu_") || contains("ghs_") || contains("ghr_") || contains("github_pat_")
        case "aws_access_key":
            return contains("AKIA") || contains("ASIA")
        case "jwt_token":
            return contains("eyJ")
        case "bearer_token":
            return contains("bearer", caseInsensitive: true)
        case "generic_secret_kv":
            guard contains("=") || contains(":") else { return false }
            return contains("password", caseInsensitive: true)
                || contains("passwd", caseInsensitive: true)
                || contains("pwd", caseInsensitive: true)
                || contains("secret", caseInsensitive: true)
                || contains("key", caseInsensitive: true)
                || contains("token", caseInsensitive: true)
        case "email_address":
            return contains("@") && contains(".")
        case "ipv4_address":
            return contains(".")
        default:
            return true
        }
    }

    private func shouldIgnoreFalsePositive(ruleID: String, matchedText: String) -> Bool {
        switch ruleID {
        case "ipv4_address":
            let ignored: Set<String> = [
                "127.0.0.1", "0.0.0.0",
                "255.255.255.255", "255.255.255.0", "255.255.0.0", "255.0.0.0"
            ]
            return ignored.contains(matchedText)

        case "cn_id_card":
            return !Self.isValidChineseIDCard(matchedText)

        case "bank_card":
            return !Self.isValidLuhn(matchedText)

        case "generic_secret_kv":
            return Self.isPlaceholderSecretValue(matchedText)

        default:
            return false
        }
    }

    private static func isPlaceholderSecretValue(_ kvText: String) -> Bool {
        guard let sepIndex = kvText.firstIndex(where: { $0 == "=" || $0 == ":" }) else {
            return false
        }
        var rawValue = String(kvText[kvText.index(after: sepIndex)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if (rawValue.hasPrefix("\"") && rawValue.hasSuffix("\"")) ||
           (rawValue.hasPrefix("'") && rawValue.hasSuffix("'")),
           rawValue.count >= 2 {
            rawValue = String(rawValue.dropFirst().dropLast())
        }
        let lower = rawValue.lowercased()
        let ignoredLiterals: Set<String> = [
            "string", "number", "boolean", "undefined", "null", "true", "false",
            "password", "secret", "apikey", "api_key", "changeme", "example",
            "your_api_key", "your-api-key", "placeholder"
        ]
        if ignoredLiterals.contains(lower) {
            return true
        }
        if rawValue.allSatisfy({ $0 == "*" || $0 == "x" || $0 == "X" || $0 == "•" }) {
            return true
        }
        if rawValue.hasPrefix("<") && rawValue.hasSuffix(">") {
            return true
        }
        return false
    }

    /// GB 11643-1999 ISO 7064:1983.MOD 11-2 checksum + valid Gregorian birth date verification for 18-digit Chinese ID cards.
    static func isValidChineseIDCard(_ id: String) -> Bool {
        let chars = Array(id.uppercased())
        guard chars.count == 18 else { return false }

        // Validate real calendar date (rejects e.g. Feb 31 or non-leap Feb 29)
        guard let year = Int(String(chars[6..<10])),
              let month = Int(String(chars[10..<12])),
              let day = Int(String(chars[12..<14])),
              (1900...2099).contains(year),
              (1...12).contains(month) else {
            return false
        }
        let maxDay: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
        case 4, 6, 9, 11: maxDay = 30
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            maxDay = isLeap ? 29 : 28
        default:
            return false
        }
        guard (1...maxDay).contains(day) else { return false }

        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        let checkMap: [Character] = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]
        var sum = 0
        for i in 0..<17 {
            guard let digit = chars[i].wholeNumberValue else { return false }
            sum += digit * weights[i]
        }
        return chars[17] == checkMap[sum % 11]
    }

    /// Standard Luhn algorithm verification for payment card numbers.
    static func isValidLuhn(_ number: String) -> Bool {
        let digits = number.compactMap { $0.wholeNumberValue }
        guard digits.count == number.count, digits.count >= 13, digits.count <= 19 else {
            return false
        }
        var sum = 0
        let reversed = digits.reversed()
        for (idx, digit) in reversed.enumerated() {
            if idx % 2 == 1 {
                let doubled = digit * 2
                sum += (doubled > 9) ? (doubled - 9) : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }
}
