<div align="center">

<img src="Resources/Icons/AppIcon-1024.png" width="112" height="112" alt="PrivacyGuard App Icon" />

# PrivacyGuard

**Local-first macOS clipboard firewall that stops API keys, credentials, and PII from leaking into AI clients.**

<p>
  <strong>English</strong> · <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <code>macOS 13.0+ (Apple Silicon)</code> ·
  <code>Native Swift (AppKit &amp; SwiftUI)</code> ·
  <code>100% Local · Zero Network</code> ·
  <a href="./LICENSE"><code>MIT License</code></a>
</p>

<p>
  <a href="#product-tour">Product Tour</a> •
  <a href="#key-features">Features</a> •
  <a href="#how-it-works">How It Works</a> •
  <a href="#installation">Installation</a> •
  <a href="#cli-mode">CLI</a> •
  <a href="#faq">FAQ</a>
</p>

<br />

<img src="docs/images/diff-alert.png" width="820" alt="PrivacyGuard Fail-Safe Interception Diff Dialog" />

<sub><em>Instant fail-safe interception: sensitive text is neutralized before you hit ⌘V, with a side-by-side red/green diff confirmation.</em></sub>

</div>

---

## Why PrivacyGuard?

When you copy logs, configs, or production snippets and switch to **ChatGPT, Claude, Codex, Cursor, DeepSeek, or Kimi**, muscle-memory `⌘V` can leak API keys, database credentials, private keys, or personal IDs in a split second.

**PrivacyGuard** runs 100% locally on macOS with zero third-party dependencies and zero network code. The moment you switch into a monitored AI client, it scans your clipboard in the background, neutralizes sensitive data immediately, and lets you decide whether to keep the redacted version or allow the original once.

---

## Product Tour

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/main-sandbox.png" alt="Live Redaction Sandbox" />
      <br />
      <strong>Live Redaction Sandbox</strong>
      <br />
      <sub>Test redaction rules in real time with side-by-side highlighted previews and matched rule badges.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/main-general.png" alt="Native macOS Preferences" />
      <br />
      <strong>Native 5-Tab Control Center</strong>
      <br />
      <sub>Pure SwiftUI &amp; AppKit interface for General Settings, Monitored Apps, Rules, Audit Logs, and Sandbox.</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/images/custom-rules.png" width="820" alt="Custom Rules Studio" />
  <br />
  <strong>Visual Custom Rules Studio</strong>
  <br />
  <sub>One-click preset templates (internal domains, employee IDs, Feishu/WeCom webhooks, Aliyun AccessKeys, license plates) + live regex validation &amp; testing, persisted to <code>~/.datasec/pii-rules.json</code>.</sub>
</div>

<br />

<table>
  <tr>
    <td width="36%" align="center">
      <img src="docs/images/menubar-popover.png" width="280" alt="Menu Bar Quick Control Popover" />
    </td>
    <td width="64%" valign="middle">
      <h3>Silent Menu Bar Companion</h3>
      <p>Close the main window (<code>⌘W</code>) and PrivacyGuard disappears from your Dock—staying quietly on guard in the macOS menu bar.</p>
      <ul>
        <li><strong>One-click mode switch</strong> between <em>Popup Confirm</em> and <em>Silent Redact</em></li>
        <li><strong>5-minute quick pause</strong> with live countdown and auto-resume</li>
        <li><strong>Instant status strip</strong> showing monitored app count, active rules, and last interception</li>
        <li><strong>Direct shortcuts</strong> to test the interception dialog, reload rules, or inspect local audit logs</li>
      </ul>
    </td>
  </tr>
</table>

---

## Key Features

| Capability | Description |
| :--- | :--- |
| **Fail-Safe Neutralization** | Replaces clipboard content with redacted text *before* you can accidentally press `⌘V`. Confirm in the floating diff dialog to **Keep Redacted**, **Allow Once** (10-min SHA-256 dedupe), or **Pause 5 min**—or switch to **Silent Redact**. |
| **AI Client Auto-Discovery** | Automatically detects installed and running AI apps (**Codex, ChatGPT, Claude, Cursor, Windsurf, DeepSeek/dsh, Kimi, Doubao, Yuanbao**). Apps you manually uncheck stay in `disabledApps` and won't be re-enabled. |
| **13+ Built-in & Custom Rules** | Detects private keys, DB connection URIs, OpenAI/Anthropic/GitHub/AWS tokens, JWTs, secret KV pairs, phone/ID/bank card numbers, emails, and IPv4s—extensible via the visual Custom Rules Studio. |
| **Zero-Idle Event-Driven** | Zero polling and zero clipboard reads when outside monitored apps, paused, or screen-locked. Automatically skips images and password manager `ConcealedType` / `TransientType` entries. |
| **100% Local Metadata Audit** | Links only native Apple frameworks (`AppKit`, `SwiftUI`, `Foundation`, `CryptoKit`, `ServiceManagement`). Logs only timestamps, app names, and matched rule IDs to `~/Library/Logs/PrivacyGuard/audit.jsonl` (auto-rotates at 2 MB)—never raw secrets. |
| **Bilingual UI (EN / 中文)** | Instant live language switching between English and Simplified Chinese right inside **General Settings**—no restart required. |

---

## How It Works

```mermaid
flowchart LR
    A[Copy Text] --> B{Switched to Monitored App?}
    B -- No --> C[Zero Read · Zero Idle Wakeups]
    B -- Yes --> D[Background Serial Regex Scan]
    D -- Clean --> E[Pass Through]
    D -- Match Found --> F[Immediately Neutralize Clipboard]
    F --> G{Guard Mode}
    G -- Popup Confirm --> H[Keep Redacted / Allow Once / Pause 5m]
    G -- Silent Redact --> I[Auto-Replace with Redacted Text]
    H --> J[Write Metadata Only to audit.jsonl]
    I --> J
```

**Before & After Redaction Examples:**

| Original Clipboard Text | Redacted Output Pasted to AI |
| :--- | :--- |
| `Contact Zhang 13812345678, backup 13812345678` | `Contact Zhang 138****5678, backup 138****5678` |
| `OPENAI_KEY=sk-proj-abcdefghijklmnopqrstuvwxyz123456` | `OPENAI_KEY=[API_KEY_1]` |
| `mysql://admin:SuperSecret99@10.20.30.40:3306/prod` | `[DB_URI_1]` |
| `ID: 11010519491231002X` | `ID: 110105********002X` |

---

## Installation

### Option 1: Download DMG Installer from GitHub Releases (Recommended)

1. Go to the repository's **Releases** page and download the latest `PrivacyGuard-macOS-arm64.dmg`.
2. Double-click the `.dmg` file and drag `PrivacyGuard.app` into the **Applications** folder on the right.

> [!TIP]
> **First-launch Gatekeeper notice ("cannot be verified" or "is damaged")**
>
> PrivacyGuard is a free open-source project without paid Apple Developer notarization. macOS attaches a `com.apple.quarantine` attribute to apps downloaded via browsers. Clear it with one command:
> ```bash
> xattr -dr com.apple.quarantine /Applications/PrivacyGuard.app
> ```
> *(Or replace the path with `~/Applications/PrivacyGuard.app` if installed in your home Applications folder. Alternatively, go to **System Settings → Privacy & Security** and click **Open Anyway**.)*

### Option 2: Build & Install from Source (No Gatekeeper Warning)

Requires Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/bytedd/privacy-guard.git
cd privacy-guard
chmod +x Scripts/*.sh Scripts/generate_icons.swift
./Scripts/install.sh
```

This packages icons, compiles the arm64 binary, ad-hoc signs it, runs built-in self-tests, installs to `~/Applications/PrivacyGuard.app`, and configures silent `launchd` login startup.

To upgrade smoothly after pulling new commits (with automatic rollback on failure):

```bash
./Scripts/upgrade.sh
```

---

## CLI Mode

Integrate PrivacyGuard into shell pipelines, pre-commit hooks, or CI scripts:

```bash
# Structured JSON scan report (exit code 2 if sensitive data found, 0 if clean)
echo "Call 13812345678, Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456" | \
  "./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --check

# Output redacted text only
"./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --check --redacted-only "Phone 13812345678"

# Run built-in self-test suite
"./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --self-test
```

---

## FAQ

<details>
<summary><strong>1. Why does macOS say "PrivacyGuard is damaged" or "cannot be verified" on first launch?</strong></summary>

This is standard macOS Gatekeeper behavior for un-notarized open-source binaries downloaded from a browser. Run:
```bash
xattr -dr com.apple.quarantine /Applications/PrivacyGuard.app
# or
xattr -dr com.apple.quarantine ~/Applications/PrivacyGuard.app
```
</details>

<details>
<summary><strong>2. Why didn't it trigger when using web-based ChatGPT in Chrome / Safari?</strong></summary>

PrivacyGuard monitors at the application level (zero browser extensions, zero network proxies). If you use web AI tools in a browser, open **Monitored Apps** in the main window and enable your browser (e.g., Google Chrome, Safari, Arc).
</details>

<details>
<summary><strong>3. Does PrivacyGuard ever connect to the internet or upload my clipboard?</strong></summary>

**Never.** The app links exclusively to Apple's native system frameworks with zero networking code. The audit log (`~/Library/Logs/PrivacyGuard/audit.jsonl`) records only timestamps, target app names, and matched rule IDs—never plaintext secrets.
</details>

<details>
<summary><strong>4. Why is my clipboard already redacted the moment the popup appears?</strong></summary>

That is intentional **Fail-Safe protection**: it prevents muscle-memory `⌘V` from pasting real secrets before you finish reading the popup. If you genuinely want to paste the original text, click **Allow Once (Esc)**—PrivacyGuard restores the original text and suppresses repeat alerts for that exact payload for 10 minutes.
</details>

<details>
<summary><strong>5. How do I reopen the main window, quit, or uninstall?</strong></summary>

- **Reopen main window**: Click the PrivacyGuard shield icon in the menu bar → **Open Main Window…**, or launch the app again from Finder/Spotlight.
- **Quit completely**: Menu bar icon → **Quit**, or press `⌘Q` in the main window.
- **Uninstall**: If installed via `install.sh`, run `launchctl bootout gui/$(id -u)/org.privacyguard.app`, then remove `~/Applications/PrivacyGuard.app` and `~/Library/LaunchAgents/org.privacyguard.app.plist`.
</details>

---

## Development & Project Structure

<details>
<summary><strong>Build, Release Packaging &amp; Source Directory Tree</strong></summary>

Build to `build/PrivacyGuard.app` without installing login startup:

```bash
./Scripts/build.sh
open "build/PrivacyGuard.app"
```

Package a drag-to-install macOS `.dmg` installer for GitHub Releases:

```bash
./Scripts/package_dmg.sh
# Output: build/PrivacyGuard-macOS-arm64.dmg
```

```text
privacy-guard/
├── Config/
│   └── pii-rules.example.json             # Sample external rules (~/.datasec/pii-rules.json)
├── Launchd/
│   └── local.privacy-guard.plist.template # launchd silent login startup template
├── Resources/
│   ├── Info.plist                         # App bundle metadata (org.privacyguard.app)
│   └── Icons/                             # AppIcon.icns + 3-state menu bar icons
├── Scripts/
│   ├── generate_icons.swift               # Generates full icon suite & AppIcon.icns
│   ├── generate_dmg_bg.swift              # Generates 2x Retina drag-to-install DMG background
│   ├── build.sh                           # Compiles .app, ad-hoc signs & runs --self-test
│   ├── package_dmg.sh                     # Packages drag-to-install PrivacyGuard-macOS-arm64.dmg
│   ├── install.sh                         # Installs to ~/Applications + launchd autostart
│   └── upgrade.sh                         # Smooth upgrade with automatic rollback
├── docs/
│   └── images/                            # Product screenshots for README
└── Sources/
    ├── main.swift                         # Entry point (GUI / --background / --check / --self-test)
    ├── Core/
    │   ├── Models.swift                   # Domain models
    │   ├── RuleEngine.swift               # Built-in rules & hot-reloading external JSON
    │   ├── Redactor.swift                 # Redaction engine & overlap arbitration
    │   ├── ScannerService.swift           # Unified scanning service
    │   └── SelfTest.swift                 # Built-in verification suite
    ├── Config/
    │   ├── Localization.swift             # Live EN / 简体中文 bilingual localization manager
    │   ├── ConfigStore.swift              # Persistent settings (Application Support)
    │   └── AuditLogger.swift              # Async metadata-only audit log with 2MB rotation
    ├── Monitor/
    │   ├── AppDiscovery.swift             # Installed & running AI client auto-discovery
    │   └── ClipboardMonitor.swift         # Event-driven on-demand polling & background scan
    └── UI/
        ├── Grid.swift                     # Spacing & corner-radius design tokens
        ├── IconLoader.swift               # Asset loader with SF Symbols fallback
        ├── DiffAlertPanel.swift           # Side-by-side original vs. redacted diff dialog
        ├── CustomRulesSheetView.swift     # Two-column custom rules studio + regex tester
        ├── MainWindowController.swift     # Main window & Dock icon visibility manager
        ├── ModernMainView.swift           # Native 5-tab NavigationSplitView interface
        ├── MenuBarController.swift        # Menu bar status item controller
        └── MenuBarPopoverView.swift       # Control Center style menu bar popover
```

</details>

---

<div align="center">
  <sub>Built with native Swift for macOS · Licensed under <a href="./LICENSE">MIT</a></sub>
</div>
