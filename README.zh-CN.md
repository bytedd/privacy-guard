<div align="center">

<img src="Resources/Icons/AppIcon-1024.png" width="112" height="112" alt="PrivacyGuard 应用图标" />

# PrivacyGuard

**纯本地运行的 macOS 剪贴板隐私防火墙，在粘贴给 AI 客户端前自动拦截密钥、凭证与个人隐私泄露。**

<p>
  <a href="./README.md">English</a> · <strong>简体中文</strong>
</p>

<p>
  <code>macOS 13.0+ (Apple Silicon)</code> ·
  <code>原生 Swift (AppKit &amp; SwiftUI)</code> ·
  <code>纯本地 · 零联网</code> ·
  <a href="./LICENSE"><code>MIT License</code></a>
</p>

<p>
  <a href="#产品形态一览">产品截图</a> •
  <a href="#核心特性">核心特性</a> •
  <a href="#工作流程与脱敏效果">工作原理</a> •
  <a href="#安装方式">安装方式</a> •
  <a href="#命令行cli模式">CLI 模式</a> •
  <a href="#常见问题faq">常见问题</a>
</p>

<br />

<img src="docs/images/diff-alert.png" width="820" alt="PrivacyGuard 敏感信息拦截对比弹窗" />

<sub><em>Fail-Safe 实时拦截：在你条件反射按下 ⌘V 前即刻中和剪贴板，并置顶弹出「原文 vs 脱敏后」红绿高亮对比窗口。</em></sub>

</div>

---

## 为什么需要 PrivacyGuard？

日常开发中，我们经常把代码、日志、配置或业务数据复制并切换到 **ChatGPT、Claude、Codex、Cursor、DeepSeek、Kimi** 等 AI 客户端。一次下意识的 `⌘V`，就可能把生产环境 API Key、数据库连接串、私钥、手机号或身份证号发送出去。

**PrivacyGuard** 采用原生 Swift + AppKit / SwiftUI 开发，**纯本地运行、零外部依赖、零网络代码**。仅在你切入受监控的 AI 客户端时触发后台扫描，在粘贴前自动脱敏或弹窗确认，从源头阻断隐私与密钥泄露。

---

## 产品形态一览

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/main-sandbox.png" alt="实时脱敏沙盒演示" />
      <br />
      <strong>实时脱敏沙盒演示</strong>
      <br />
      <sub>左右分栏即时预览脱敏结果，绿色高亮展示替换位置，底部实时汇总命中规则。</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/main-general.png" alt="原生 5 分页主界面" />
      <br />
      <strong>原生 5 分页防护中心</strong>
      <br />
      <sub>纯原生 macOS 视觉规范，涵盖通用设置、监控应用、敏感规则、审计日志与沙盒演示。</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/images/custom-rules.png" width="820" alt="可视化自定义规则面板" />
  <br />
  <strong>可视化自定义规则面板</strong>
  <br />
  <sub>左侧内置公司内网域名、员工工号、飞书/企微 Webhook、阿里云 AccessKey、车牌号等示例模板一键导入；右侧支持增删改与实时正则校验测试，自动持久化至 <code>~/.datasec/pii-rules.json</code>。</sub>
</div>

<br />

<table>
  <tr>
    <td width="36%" align="center">
      <img src="docs/images/menubar-popover.png" width="280" alt="顶部状态栏快速控制面板" />
    </td>
    <td width="64%" valign="middle">
      <h3>轻量化状态栏常驻守护</h3>
      <p>关闭主窗口（<code>⌘W</code>）后自动隐藏 Dock 图标圆点，仅在顶部菜单栏保持静默守护，不打扰日常工作流。</p>
      <ul>
        <li><strong>一键切换模式</strong>：随时在「弹窗确认」与「静默脱敏」之间切换</li>
        <li><strong>临时暂停 5 分钟</strong>：带实时倒计时，到期自动恢复防护</li>
        <li><strong>紧凑状态摘要</strong>：一目了然查看监控应用数、生效规则数与最近拦截记录</li>
        <li><strong>高频快捷入口</strong>：一键测试拦截弹窗、热重载规则、打开配置或审计日志目录</li>
      </ul>
    </td>
  </tr>
</table>

---

## 核心特性

| 核心能力 | 说明 |
| :--- | :--- |
| **Fail-Safe 默认弹窗确认** | 命中敏感规则瞬间即用脱敏文本临时中和剪贴板（防止手快 `⌘V` 泄露原文），支持**保持脱敏文本**、**本次放行原文**（SHA-256 哈希 10 分钟防重复弹窗）与**暂停防护 5 分钟**；也可切换为**静默自动脱敏**。 |
| **AI 客户端自动发现** | 自动扫描 `/Applications` 与 `~/Applications` 并监听运行中应用，自动识别 **Codex、ChatGPT、Claude、Cursor、Windsurf、DeepSeek (dsh)、Kimi、豆包、元宝**；手动取消勾选的应用会记入 `disabledApps`，不会被自动重新勾选。 |
| **13+ 内置与可视化自定义规则** | 内置私钥块、数据库连接串、OpenAI/Anthropic/GitHub/AWS 密钥、JWT、敏感配置键值对、身份证/手机号/银行卡、邮箱及 IPv4 检测，并支持双栏可视化自定义扩展。 |
| **低能耗事件驱动** | 非监控应用、暂停或息屏锁屏时自动停止轮询（0 空转唤醒）；自动跳过图片剪贴板及密码管理器标记的 `ConcealedType` / `TransientType` 内容。 |
| **纯本地零上传审计** | 仅链接系统原生框架（`AppKit`、`SwiftUI`、`Foundation`、`CryptoKit`、`ServiceManagement`），无任何网络请求；`~/Library/Logs/PrivacyGuard/audit.jsonl` 仅记录时间、应用名与命中规则 ID 元数据（超 2 MB 自动滚动截断），绝不落盘明文。 |
| **应用内中英双语切换** | 支持在**「通用设置」**界面一键切换**简体中文 / English**，主界面、菜单栏面板、弹窗与顶部菜单实时生效，无需重启。 |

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

## 安装方式

### 方式一：从 GitHub Releases 下载 DMG 安装包（推荐）

1. 前往本仓库的 **Releases** 页面下载最新的 `PrivacyGuard-macOS-arm64.dmg`。
2. 双击打开 `.dmg` 镜像，将左侧的 `PrivacyGuard.app` 拖入右侧的 **Applications** 文件夹即可完成安装。

> [!TIP]
> **首次打开提示「无法验证开发者」或「“PrivacyGuard”已损坏，无法打开」怎么办？**
>
> 本项目为免费开源软件，暂未购买 Apple 开发者公证（Notarization），macOS 会给浏览器下载的应用自动附加 `com.apple.quarantine` 隔离属性。在「终端」执行一行命令即可解除限制：
> ```bash
> xattr -dr com.apple.quarantine /Applications/PrivacyGuard.app
> ```
> *（若安装到个人目录 `~/Applications`，请相应修改路径；或前往 **系统设置 → 隐私与安全性** 底部点击 **「仍要打开」**。）*

### 方式二：从源码本地编译并安装（不会触发系统安全警告）

本机需要已安装 Xcode Command Line Tools（`xcode-select --install`）：

```bash
git clone https://github.com/bytedd/privacy-guard.git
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

`PrivacyGuard` 同样支持命令行管道检测，便于集成到终端脚本或 Git Hook：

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

## 开发者构建与目录结构

<details>
<summary><strong>本地构建、Release 打包与源码目录树</strong></summary>

仅编译打包到 `build/PrivacyGuard.app`（不安装自启）：

```bash
./Scripts/build.sh
open "build/PrivacyGuard.app"
```

打包拖拽安装式 macOS `.dmg` 安装包（用于上传 GitHub Releases）：

```bash
./Scripts/package_dmg.sh
# 输出产物：build/PrivacyGuard-macOS-arm64.dmg
```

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
│   ├── generate_dmg_bg.swift              # 生成 2x Retina 拖拽安装 DMG 背景图
│   ├── build.sh                           # 编译打包 .app、ad-hoc 签名并执行 --self-test
│   ├── package_dmg.sh                     # 打包拖拽安装版 PrivacyGuard-macOS-arm64.dmg
│   ├── install.sh                         # 安装到 ~/Applications 并注册 launchd 开机自启
│   └── upgrade.sh                         # 平滑升级，失败时自动回滚旧版本
├── docs/
│   └── images/                            # README 展示用产品界面截图
└── Sources/
    ├── main.swift                         # 入口（GUI / --background / --check / --self-test）与单实例锁
    ├── Core/
    │   ├── Models.swift                   # 领域模型
    │   ├── RuleEngine.swift               # 内置规则与外部 JSON 热加载/持久化
    │   ├── Redactor.swift                 # 脱敏处理器与重叠区间仲裁
    │   ├── ScannerService.swift           # 统一扫描服务
    │   └── SelfTest.swift                 # 内置自检套件
    ├── Config/
    │   ├── Localization.swift             # 应用内中英双语实时切换管理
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

</details>

---

<div align="center">
  <sub>基于原生 Swift 为 macOS 打造 · 采用 <a href="./LICENSE">MIT</a> 开源协议</sub>
</div>
