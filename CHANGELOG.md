# Changelog

All notable changes to **PrivacyGuard** will be documented in this file.

## [1.0.0] - 2026-12-15

### Added
- Native macOS (Apple Silicon, macOS 13+) Swift + AppKit clipboard privacy guard with zero external dependencies.
- 5-tab main window (`通用设置`, `监控应用`, `敏感规则`, `审计日志`, `沙盒演示`) with live local redaction sandbox, dynamic Dock visibility (`X` closes to menu bar without Dock running dot), and standard macOS Edit/Window shortcuts (`Cmd+C/V/X/A/Z/W/Q`).
- Default fail-safe popup confirmation (`DiffAlertPanel`) with red/green `NSAttributedString` diff highlighting, immediate clipboard neutralization during confirmation, 10-minute SHA-256 allow-once cache, and 5-minute timed pause.
- Automatic AI desktop client discovery (Codex, ChatGPT, DeepSeek/dsh, Kimi, Claude, Cursor, Windsurf, Doubao, Yuanbao) with persistent manual opt-out (`disabledApps`).
- 13 built-in detection rules with GB 11643-1999 Chinese ID checksum verification, Luhn bank card verification, and external hot-reloadable rules (`~/.datasec/pii-rules.json`).
- Native macOS `SMAppService.mainApp` Login Item toggle in General Settings.
- Event-driven adaptive clipboard polling (0 idle wakeups outside monitored apps or when paused/asleep), background serial regex scanning, and async metadata-only audit logging with 2 MB log rotation.
- CLI modes (`--check`, `--redacted-only`, `--self-test`).
