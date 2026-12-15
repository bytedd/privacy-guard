# PrivacyGuard

**PrivacyGuard** 是一款纯本地运行的 macOS（macOS 13.0+，Apple Silicon，零外部依赖）剪贴板隐私安全防护应用，采用原生 Swift + AppKit / SwiftUI 开发。当你把代码、日志或业务数据复制并切换到 ChatGPT、Claude、Codex、DeepSeek、Cursor 等 AI 客户端准备粘贴时，它会在后台实时检测手机号、身份证号、API Key、私钥、数据库连接串、内网 IP 等敏感信息，并在粘贴前自动脱敏或弹窗确认，从源头防止隐私与密钥泄露。

---

## 工作流程与脱敏效果

```mermaid
flowchart LR
    A[复制文本] --> B{切换到受监控应用?}
    B -- 否 --> C[零读取 · 0 空转唤醒]
    B -- 是 --> D[后台串行正则扫描]
    D -- 无敏感信息 --> E[直接放行]
    D -- 命中敏感规则 --> F[立即临时中和剪贴板]
    F --> G{拦截模式}
    G -- 弹窗确认 --> H[保留脱敏 / 放行原文 / 暂停5分钟]
    G -- 静默脱敏 --> I[自动替换为脱敏文本]
    H --> J[仅记录元数据到 audit.jsonl]
    I --> J
```

**脱敏前后对比示例：**

| 原文（复制内容） | 脱敏后（实际粘贴给 AI 的内容） |
| :--- | :--- |
| `联系张三 13812345678，备用 13812345678` | `联系张三 138****5678，备用 138****5678` |
| `OPENAI_KEY=sk-proj-abcdefghijklmnopqrstuvwxyz123456` | `OPENAI_KEY=[API_KEY_1]` |
| `mysql://admin:SuperSecret99@10.20.30.40:3306/prod` | `[DB_URI_1]` |
| `证件号 11010519491231002X` | `证件号 110105********002X` |

---

## 核心特性

- **Fail-Safe 默认弹窗确认**：检测到剪贴板包含敏感信息时，立即用脱敏文本临时中和剪贴板（防止手快直接 `⌘V` 泄露原文），并置顶弹出「原文 vs 脱敏后」高亮对比窗口，支持**保持脱敏文本**、**本次放行原文**（SHA-256 哈希 10 分钟防重复弹窗）、**暂停防护 5 分钟**；也可切换为静默自动脱敏。
- **原生 5 分页主界面 + 状态栏控制面板**：主界面提供「通用设置」「监控应用」「敏感规则」「审计日志」「沙盒演示」5 个页面；关闭主窗口（`X` / `⌘W`）后自动隐藏 Dock 图标圆点，仅在顶部状态栏保持守护。
- **可视化自定义规则面板**：在「敏感规则」点击右上角「自定义规则」即可打开双栏管理面板，左侧提供公司内网域名、员工工号、飞书/企微 Webhook、阿里云 AccessKey、车牌号等示例模板一键导入，右侧支持增删改、实时正则校验与测试，自动持久化到 `~/.datasec/pii-rules.json`。
- **AI 客户端自动发现**：自动扫描 `/Applications` 与 `~/Applications` 并监听运行中的应用，自动识别 Codex、ChatGPT、DeepSeek (dsh)、Kimi、Claude、Cursor、Windsurf、豆包、元宝等客户端；手动取消勾选的应用会记入 `disabledApps`，不会被自动重新勾选。
- **低能耗事件驱动**：非监控应用、暂停或息屏锁屏时自动停止轮询（0 空转唤醒）；自动跳过图片剪贴板与密码管理器标记的 `ConcealedType` / `TransientType` 内容。
- **纯本地零上传审计**：仅在 `~/Library/Logs/PrivacyGuard/audit.jsonl` 记录时间、应用名、命中规则 ID 与数量元数据（超 2 MB 自动滚动截断），绝不落盘明文敏感信息。

---

## 安装方式

### 方式一：从 GitHub Releases 下载安装包（推荐）

1. 前往本仓库的 **Releases** 页面下载最新的 `PrivacyGuard-macOS-arm64.zip` 并解压。
2. 将解压后的 `PrivacyGuard.app` 拖入 `/Applications`（或 `~/Applications`）目录。

> **⚠️ 首次打开提示「无法验证开发者」或「“PrivacyGuard”已损坏，无法打开」怎么办？**
>
> 本项目为免费开源软件，暂未购买 Apple 开发者公证（Notarization）。macOS 会给通过浏览器下载的未公证应用自动附加 `com.apple.quarantine` 隔离属性，导致首次启动被 Gatekeeper 拦截。
>
> 请按以下任一方法解除限制：
> - **方法 A（推荐，终端一行命令）**：打开「终端」执行以下命令清除隔离属性，然后即可正常双击打开：
>   ```bash
>   xattr -dr com.apple.quarantine /Applications/PrivacyGuard.app
>   ```
>   *（如果你拖入了个人目录 `~/Applications`，请将路径改为 `~/Applications/PrivacyGuard.app`）*
> - **方法 B（系统设置放行）**：双击提示拦截后，打开 **系统设置 → 隐私与安全性**，滑到最底部点击 **「仍要打开」** 并输入密码确认。

### 方式二：从源码本地编译并安装（不会触发系统安全警告）

本机需要已安装 Xcode Command Line Tools（`xcode-select --install`）：

```bash
git clone <你的仓库地址>
cd privacy-guard
chmod +x Scripts/*.sh Scripts/generate_icons.swift
./Scripts/install.sh
```

执行后会自动完成图标打包、编译、ad-hoc 签名、内置自检、安装到 `~/Applications/PrivacyGuard.app` 并配置 `launchd` 登录静默自启。

后续拉取最新代码后可使用平滑升级脚本（失败自动回滚）：

```bash
./Scripts/upgrade.sh
```

---

## 命令行（CLI）模式

`PrivacyGuard` 也支持命令行管道检测，便于集成到终端脚本或 Git Hook：

```bash
# 输出结构化 JSON 命中结果（命中敏感信息时退出码为 2，安全为 0）
echo "联系 13812345678，Key: sk-proj-abcdefghijklmnopqrstuvwxyz123456" | \
  "./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --check

# 仅输出脱敏后的文本
"./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --check --redacted-only "手机号 13812345678"

# 运行内置自检
"./build/PrivacyGuard.app/Contents/MacOS/PrivacyGuard" --self-test
```

---

## 常见问题（FAQ）

<details>
<summary><strong>1. 下载后打开提示「无法验证开发者」或「应用已损坏」？</strong></summary>

这是 macOS 对未经过 Apple 付费公证的开源应用的默认 Gatekeeper 拦截。在终端运行以下任一命令即可解除隔离属性（取决于你把应用放在哪个目录）：
```bash
xattr -dr com.apple.quarantine /Applications/PrivacyGuard.app
# 或
xattr -dr com.apple.quarantine ~/Applications/PrivacyGuard.app
```
</details>

<details>
<summary><strong>2. 为什么我在 Chrome / Safari 里用网页版 ChatGPT 没有触发拦截？</strong></summary>

PrivacyGuard 采用应用级监控机制（零浏览器插件、零网络代理）。如果你经常在浏览器中使用网页版 AI，可以在主界面的 **「监控应用」** 页面搜索并开启对应浏览器（如 Google Chrome、Safari、Arc）。开启后，切入该浏览器时同样会触发剪贴板检测。
</details>

<details>
<summary><strong>3. 这个软件会联网或把我的剪贴板内容上传到服务器吗？</strong></summary>

**绝对不会。** 整个项目仅链接系统原生框架（`AppKit`、`SwiftUI`、`Foundation`、`CryptoKit`、`ServiceManagement`），无任何网络请求代码。审计日志 `~/Library/Logs/PrivacyGuard/audit.jsonl` 也只记录时间戳、目标应用和命中规则 ID，不保存任何原文。
</details>

<details>
<summary><strong>4. 为什么刚弹出确认框时，剪贴板里的内容就已经被替换成脱敏文本了？</strong></summary>

这是刻意设计的 **Fail-Safe 安全保护**：防止你在切换到 AI 客户端后条件反射按下 `⌘V`，在弹窗还没看清时就把真实密钥贴出去。如果你确定要发送原文，点击弹窗里的 **「本次放行原文 (Esc)」**，软件会自动把原文恢复到剪贴板并在 10 分钟内不再重复提示。
</details>

<details>
<summary><strong>5. 关闭主窗口后怎么重新打开？如何彻底退出或卸载？</strong></summary>

- **重新打开主界面**：点击屏幕顶部菜单栏的 PrivacyGuard 盾牌图标 → **「打开主界面…」**，或重新在启动台/访达点击应用图标。
- **彻底退出**：点击顶部菜单栏图标 → **「退出」**，或在主界面按 `⌘Q`。
- **卸载**：如果通过 `install.sh` 安装了开机自启，先执行 `launchctl bootout gui/$(id -u)/org.privacyguard.app`，再删除 `~/Applications/PrivacyGuard.app` 与 `~/Library/LaunchAgents/org.privacyguard.app.plist`。
</details>

---

## 开发者构建与打包 Release

仅编译打包到 `build/PrivacyGuard.app`（不安装自启）：

```bash
./Scripts/build.sh
open "build/PrivacyGuard.app"
```

打包用于上传 GitHub Releases 的压缩包：

```bash
./Scripts/build.sh
ditto -c -k --sequesterRsrc --keepParent "build/PrivacyGuard.app" "build/PrivacyGuard-macOS-arm64.zip"
```

## 目录结构

```text
privacy-guard/
├── Config/
│   └── pii-rules.example.json             # 外部自定义规则示例（可复制到 ~/.datasec/pii-rules.json）
├── Launchd/
│   └── local.privacy-guard.plist.template # launchd 登录静默自启配置模板
├── Resources/
│   ├── Info.plist                         # .app 包元信息（Bundle ID: org.privacyguard.app）
│   └── Icons/                             # 完整 macOS 图标套件（主图标 .icns + 3 态菜单栏图标）
├── Scripts/
│   ├── generate_icons.swift               # 生成全套图标并打包 AppIcon.icns
│   ├── build.sh                           # 编译打包 .app、ad-hoc 签名并执行 --self-test
│   ├── install.sh                         # 安装到 ~/Applications 并注册 launchd 开机自启
│   └── upgrade.sh                         # 平滑升级，失败时自动回滚旧版本
└── Sources/
    ├── main.swift                         # 入口（GUI / --background / --check / --self-test）与单实例锁
    ├── Core/
    │   ├── Models.swift                   # 领域模型
    │   ├── RuleEngine.swift               # 内置规则与外部 JSON 热加载/持久化
    │   ├── Redactor.swift                 # 脱敏处理器与重叠区间仲裁
    │   ├── ScannerService.swift           # 统一扫描服务
    │   └── SelfTest.swift                 # 内置自检套件
    ├── Config/
    │   ├── ConfigStore.swift              # 配置持久化（~/Library/Application Support/PrivacyGuard/config.json）
    │   └── AuditLogger.swift              # 内存缓存 + 异步写盘 + 2MB 自动滚动截断的审计日志
    ├── Monitor/
    │   ├── AppDiscovery.swift             # AI 客户端自动扫描与运行时识别
    │   └── ClipboardMonitor.swift         # 事件驱动按需轮询与后台正则扫描
    └── UI/
        ├── Grid.swift                     # 间距与圆角设计规范 Token
        ├── IconLoader.swift               # 图标资源加载与 SF Symbols 兜底
        ├── DiffAlertPanel.swift           # 原文/脱敏对比确认弹窗
        ├── CustomRulesSheetView.swift     # 自定义规则管理面板（示例模板 + 增删改）
        ├── MainWindowController.swift     # 原生主窗口控制器与 Dock 显隐管理
        ├── ModernMainView.swift           # 原生 5 分页主界面（设置/应用/规则/日志/沙盒）
        ├── MenuBarController.swift        # 菜单栏交互与状态控制
        └── MenuBarPopoverView.swift       # 状态栏快速控制面板视图
```
