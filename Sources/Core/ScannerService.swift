import Foundation

final class ScannerService {
    let ruleEngine: RuleEngine
    let redactor: Redactor

    init(ruleEngine: RuleEngine = RuleEngine(), redactor: Redactor = Redactor()) {
        self.ruleEngine = ruleEngine
        self.redactor = redactor
    }

    func scan(_ text: String, checkHotReload: Bool = true) -> ScanResult {
        if checkHotReload {
            ruleEngine.reloadIfModified()
        }
        return redactor.redact(text: text, compiledRules: ruleEngine.compiledRules)
    }

    func reloadRules() {
        ruleEngine.reloadRules()
    }
}
