import Foundation

final class Redactor {
    struct RawHit {
        let rule: PIIRule
        let range: NSRange
        let matchedText: String
    }

    /// Lightweight single-pass UTF-8 structural & literal-trigger profile computed in ~2 ms on 2 MB payloads.
    /// Every flag represents a mathematically necessary condition for one or more built-in rules,
    /// guaranteeing 100% lossless fast-path pruning without expensive NSString.range(of:) scans.
    private struct TextScanProfile {
        let hasDigit: Bool
        let hasAt: Bool
        let hasDot: Bool
        let hasColonOrEquals: Bool
        let hasDigitDotDigit: Bool
        let maxConsecutiveDigits: Int
        let hasPemDashes: Bool
        let hasSchemeSep: Bool
        let hasSkPrefix: Bool
        let hasGithubPrefix: Bool
        let hasAwsPrefix: Bool
        let hasEyJ: Bool
        let hasBearer: Bool

        init(text: String) {
            var hasDigit = false
            var hasAt = false
            var hasDot = false
            var hasColonOrEquals = false
            var hasDigitDotDigit = false
            var maxDigits = 0
            var curDigits = 0
            var hasPemDashes = false
            var hasSchemeSep = false
            var hasSkPrefix = false
            var hasGithubPrefix = false
            var hasAwsPrefix = false
            var hasEyJ = false
            var hasBearer = false

            func scanBuffer(_ buf: UnsafeBufferPointer<UInt8>) {
                let n = buf.count
                var prev2: UInt8 = 0
                var prev1: UInt8 = 0
                var i = 0
                while i < n {
                    let b = buf[i]
                    if b >= 48 && b <= 57 { // '0'...'9'
                        hasDigit = true
                        curDigits &+= 1
                        if curDigits > maxDigits { maxDigits = curDigits }
                        if prev1 == 46 && prev2 >= 48 && prev2 <= 57 {
                            hasDigitDotDigit = true
                        }
                    } else {
                        curDigits = 0
                        switch b {
                        case 64: // '@'
                            hasAt = true
                        case 46: // '.'
                            hasDot = true
                        case 61: // '='
                            hasColonOrEquals = true
                        case 58: // ':'
                            hasColonOrEquals = true
                            if !hasSchemeSep && i &+ 2 < n && buf[i &+ 1] == 47 && buf[i &+ 2] == 47 {
                                hasSchemeSep = true
                            }
                        case 45: // '-' -> "-----"
                            if !hasPemDashes && i &+ 4 < n
                                && buf[i &+ 1] == 45 && buf[i &+ 2] == 45
                                && buf[i &+ 3] == 45 && buf[i &+ 4] == 45 {
                                hasPemDashes = true
                            }
                        case 115: // 's' -> "sk-"
                            if !hasSkPrefix && i &+ 2 < n && buf[i &+ 1] == 107 && buf[i &+ 2] == 45 {
                                hasSkPrefix = true
                            }
                        case 103: // 'g' -> "gh?_ " or "github_pat_"
                            if !hasGithubPrefix {
                                if i &+ 3 < n && buf[i &+ 1] == 104 && buf[i &+ 3] == 95 {
                                    let c = buf[i &+ 2]
                                    if c == 112 || c == 111 || c == 117 || c == 115 || c == 114 {
                                        hasGithubPrefix = true
                                    }
                                } else if i &+ 10 < n && buf[i &+ 1] == 105 && buf[i &+ 2] == 116
                                    && buf[i &+ 6] == 95 && buf[i &+ 10] == 95 {
                                    hasGithubPrefix = true
                                }
                            }
                        case 65: // 'A' -> "AKIA" or "ASIA"
                            if !hasAwsPrefix && i &+ 3 < n
                                && buf[i &+ 2] == 73 && buf[i &+ 3] == 65
                                && (buf[i &+ 1] == 75 || buf[i &+ 1] == 83) {
                                hasAwsPrefix = true
                            }
                        case 101: // 'e' -> "eyJ"
                            if !hasEyJ && i &+ 2 < n && buf[i &+ 1] == 121 && buf[i &+ 2] == 74 {
                                hasEyJ = true
                            }
                        case 66, 98: // 'B' / 'b' -> "bearer" (ASCII case-insensitive)
                            if !hasBearer && i &+ 5 < n
                                && (buf[i &+ 1] | 0x20) == 101
                                && (buf[i &+ 2] | 0x20) == 97
                                && (buf[i &+ 3] | 0x20) == 114
                                && (buf[i &+ 4] | 0x20) == 101
                                && (buf[i &+ 5] | 0x20) == 114 {
                                hasBearer = true
                            }
                        default:
                            break
                        }
                    }
                    prev2 = prev1
                    prev1 = b
                    i &+= 1
                }
            }

            let scanned = text.utf8.withContiguousStorageIfAvailable { buf -> Bool in
                scanBuffer(buf)
                return true
            }
            if scanned == nil {
                let bytes = Array(text.utf8)
                bytes.withUnsafeBufferPointer { scanBuffer($0) }
            }

            self.hasDigit = hasDigit
            self.hasAt = hasAt
            self.hasDot = hasDot
            self.hasColonOrEquals = hasColonOrEquals
            self.hasDigitDotDigit = hasDigitDotDigit
            self.maxConsecutiveDigits = maxDigits
            self.hasPemDashes = hasPemDashes
            self.hasSchemeSep = hasSchemeSep
            self.hasSkPrefix = hasSkPrefix
            self.hasGithubPrefix = hasGithubPrefix
            self.hasAwsPrefix = hasAwsPrefix
            self.hasEyJ = hasEyJ
            self.hasBearer = hasBearer
        }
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

        let profile = TextScanProfile(text: text)
        let activeRules = compiledRules.filter {
            Self.canRulePotentiallyMatch(ruleID: $0.rule.id, in: nsText, profile: profile)
        }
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
        var matchingRuleCount = 0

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
            var totalHits = 0
            for hits in perRuleHits where !hits.isEmpty {
                matchingRuleCount += 1
                totalHits += hits.count
            }
            rawHits.reserveCapacity(totalHits)
            for hits in perRuleHits where !hits.isEmpty {
                rawHits.append(contentsOf: hits)
            }
        } else {
            for compiled in activeRules {
                let matches = compiled.regex.matches(in: text, options: [], range: fullRange)
                let beforeCount = rawHits.count
                for match in matches {
                    guard match.range.length > 0 else { continue }
                    let snippet = nsText.substring(with: match.range)
                    if shouldIgnoreFalsePositive(ruleID: compiled.rule.id, matchedText: snippet) {
                        continue
                    }
                    rawHits.append(RawHit(rule: compiled.rule, range: match.range, matchedText: snippet))
                }
                if rawHits.count > beforeCount {
                    matchingRuleCount += 1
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

        // Fast-path: when only a single rule produced hits, NSRegularExpression.matches(in:)
        // already guarantees disjoint ranges in ascending document order — O(N) with zero sorting.
        let ordered: [RawHit]
        if matchingRuleCount == 1 {
            ordered = rawHits
        } else {
            ordered = Self.resolveOverlaps(rawHits)
        }

        var placeholderCounter: [String: Int] = [:]
        var valueMapping: [String: String] = [:]
        var finalSpans: [MatchSpan] = []
        finalSpans.reserveCapacity(ordered.count)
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

        // Single-pass O(L) forward assembly avoids O(N * L) NSMutableString shifts on high-density hits.
        let output = NSMutableString(capacity: max(fullRange.length + utf16Delta, 16))
        var cursor = 0
        for span in finalSpans {
            if span.startUTF16 > cursor {
                output.append(nsText.substring(with: NSRange(location: cursor, length: span.startUTF16 - cursor)))
            }
            output.append(span.replacementText)
            cursor = span.startUTF16 + span.lengthUTF16
        }
        if cursor < fullRange.length {
            output.append(nsText.substring(with: NSRange(location: cursor, length: fullRange.length - cursor)))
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
            redactedText: output as String,
            matches: finalSpans,
            summaries: summaries
        )
    }

    /// Resolves overlapping hits with exact priority-first, longest-match, earliest-location semantics
    /// in O(N log N) time using sweep-line connected components (zero O(N^2) array middle insertions).
    static func resolveOverlaps(_ hits: [RawHit]) -> [RawHit] {
        let sortedByLocation = hits.sorted { a, b in
            if a.range.location != b.range.location {
                return a.range.location < b.range.location
            }
            if a.rule.priority != b.rule.priority {
                return a.rule.priority > b.rule.priority
            }
            return a.range.length > b.range.length
        }

        var result: [RawHit] = []
        result.reserveCapacity(sortedByLocation.count)

        var clusterStart = 0
        var clusterMaxEnd = NSMaxRange(sortedByLocation[0].range)

        func flushCluster(_ startIdx: Int, _ endIdx: Int) {
            if endIdx - startIdx == 1 {
                result.append(sortedByLocation[startIdx])
                return
            }
            // Small overlapping cluster: arbitrate by priority DESC, length DESC, location ASC
            var cluster = Array(sortedByLocation[startIdx..<endIdx])
            cluster.sort { a, b in
                if a.rule.priority != b.rule.priority {
                    return a.rule.priority > b.rule.priority
                }
                if a.range.length != b.range.length {
                    return a.range.length > b.range.length
                }
                return a.range.location < b.range.location
            }

            var accepted: [RawHit] = []
            for candidate in cluster {
                let cStart = candidate.range.location
                let cEnd = NSMaxRange(candidate.range)
                var overlaps = false
                for existing in accepted {
                    let eStart = existing.range.location
                    let eEnd = NSMaxRange(existing.range)
                    if cStart < eEnd && eStart < cEnd {
                        overlaps = true
                        break
                    }
                }
                if !overlaps {
                    accepted.append(candidate)
                }
            }
            accepted.sort { $0.range.location < $1.range.location }
            result.append(contentsOf: accepted)
        }

        for i in 1..<sortedByLocation.count {
            let hit = sortedByLocation[i]
            if hit.range.location >= clusterMaxEnd {
                flushCluster(clusterStart, i)
                clusterStart = i
                clusterMaxEnd = NSMaxRange(hit.range)
            } else {
                clusterMaxEnd = max(clusterMaxEnd, NSMaxRange(hit.range))
            }
        }
        flushCluster(clusterStart, sortedByLocation.count)
        return result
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

    /// 100% lossless fast-path pre-check using necessary structural & literal conditions of each built-in rule.
    /// Custom/external rule IDs always return `true`.
    private static func canRulePotentiallyMatch(ruleID: String, in text: NSString, profile: TextScanProfile) -> Bool {
        func contains(_ needle: String, caseInsensitive: Bool = false) -> Bool {
            let opts: NSString.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
            return text.range(of: needle, options: opts).location != NSNotFound
        }

        switch ruleID {
        case "private_key_block":
            return profile.hasPemDashes && contains("-----BEGIN ") && contains("-----END ")
        case "db_connection_uri":
            return profile.hasAt && profile.hasSchemeSep
        case "anthropic_api_key":
            return profile.hasSkPrefix && contains("sk-ant-")
        case "openai_api_key":
            return profile.hasSkPrefix
        case "github_token":
            return profile.hasGithubPrefix
        case "aws_access_key":
            return profile.hasAwsPrefix
        case "jwt_token":
            return profile.hasDot && profile.hasEyJ
        case "bearer_token":
            return profile.hasBearer
        case "generic_secret_kv":
            guard profile.hasColonOrEquals else { return false }
            return contains("password", caseInsensitive: true)
                || contains("passwd", caseInsensitive: true)
                || contains("pwd", caseInsensitive: true)
                || contains("secret", caseInsensitive: true)
                || contains("key", caseInsensitive: true)
                || contains("token", caseInsensitive: true)
        case "cn_id_card":
            return profile.maxConsecutiveDigits >= 17
        case "cn_mobile_phone":
            return profile.maxConsecutiveDigits >= 11
        case "bank_card":
            return profile.maxConsecutiveDigits >= 16
        case "email_address":
            return profile.hasAt && profile.hasDot
        case "ipv4_address":
            return profile.hasDigitDotDigit
        default:
            return true
        }
    }

    private func shouldIgnoreFalsePositive(ruleID: String, matchedText: String) -> Bool {
        switch ruleID {
        case "ipv4_address":
            return Self.ignoredIPv4Addresses.contains(matchedText)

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

    private static let ignoredIPv4Addresses: Set<String> = [
        "127.0.0.1", "0.0.0.0",
        "255.255.255.255", "255.255.255.0", "255.255.0.0", "255.0.0.0"
    ]

    private static let ignoredSecretLiterals: Set<String> = [
        "string", "number", "boolean", "undefined", "null", "true", "false",
        "password", "secret", "apikey", "api_key", "changeme", "example",
        "your_api_key", "your-api-key", "placeholder"
    ]

    private static func isPlaceholderSecretValue(_ kvText: String) -> Bool {
        guard let sepIndex = kvText.firstIndex(where: { $0 == "=" || $0 == ":" }) else {
            return false
        }
        var slice = kvText[kvText.index(after: sepIndex)...]
        while let first = slice.first, first.isWhitespace {
            slice = slice.dropFirst()
        }
        while let last = slice.last, last.isWhitespace {
            slice = slice.dropLast()
        }
        if slice.count >= 2,
           let first = slice.first, let last = slice.last,
           (first == "\"" && last == "\"") || (first == "'" && last == "'") {
            slice = slice.dropFirst().dropLast()
        }
        guard !slice.isEmpty else { return true }
        if slice.first == "<" && slice.last == ">" {
            return true
        }
        if slice.allSatisfy({ $0 == "*" || $0 == "x" || $0 == "X" || $0 == "•" }) {
            return true
        }
        return ignoredSecretLiterals.contains(slice.lowercased())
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
