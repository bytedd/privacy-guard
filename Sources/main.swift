import AppKit
import Darwin
import Foundation

final class SingleInstanceLock {
    private var fd: Int32 = -1
    private let lockPath: String

    init() {
        let uid = getuid()
        let tmpDir = NSTemporaryDirectory()
        self.lockPath = URL(fileURLWithPath: tmpDir, isDirectory: true)
            .appendingPathComponent("privacy-guard-\(uid).lock").path
    }

    func acquire() -> Bool {
        fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return false }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            fd = -1
            return false
        }
        return true
    }

    deinit {
        if fd >= 0 {
            flock(fd, LOCK_UN)
            close(fd)
        }
    }
}

private let reopenNotificationName = Notification.Name("org.privacyguard.app.reopen")

private func isCLIFlagToken(_ arg: String) -> Bool {
    if arg == "--" { return true }
    if arg.hasPrefix("--") {
        guard let next = arg.dropFirst(2).first else { return false }
        return next.isLetter
    }
    if arg.hasPrefix("-") && arg.count == 2 {
        return arg.last?.isLetter == true
    }
    return false
}

func runCLICheck(arguments: [String]) -> Int32 {
    var redactedOnly = false
    var positional: [String] = []
    var afterDoubleDash = false

    for arg in arguments {
        if afterDoubleDash {
            positional.append(arg)
            continue
        }
        if arg == "--" {
            afterDoubleDash = true
            continue
        }
        switch arg {
        case "--check":
            continue
        case "--redacted-only":
            redactedOnly = true
        case "--help", "-h":
            print("Usage: PrivacyGuard --check [--redacted-only] [--] [text]\nReads from stdin when no text arguments are provided.\nExit codes: 0 = clean, 2 = sensitive data detected, 1 = invalid arguments.")
            return 0
        default:
            if isCLIFlagToken(arg) {
                fputs("Error: Unknown option '\(arg)'. Use --help for usage.\n", stderr)
                return 1
            }
            positional.append(arg)
        }
    }

    let inputText: String
    if !positional.isEmpty {
        inputText = positional.joined(separator: " ")
    } else {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        inputText = String(data: data, encoding: .utf8) ?? ""
    }

    let scanner = ScannerService()
    let result = scanner.scan(inputText, checkHotReload: false)

    if redactedOnly {
        print(result.redactedText)
    } else {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let json = try? encoder.encode(result),
           let str = String(data: json, encoding: .utf8) {
            print(str)
        }
    }
    return result.hasSensitiveData ? 2 : 0
}

func buildStandardMainMenu(target: AppDelegate) -> NSMenu {
    let mainMenu = NSMenu()

    // App Menu
    let appMenuItem = NSMenuItem()
    let appMenu = NSMenu(title: "PrivacyGuard")
    let settingsItem = appMenu.addItem(withTitle: L10n.t("设置…", "Settings…"), action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
    settingsItem.target = target
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: L10n.t("隐藏 PrivacyGuard", "Hide PrivacyGuard"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = appMenu.addItem(withTitle: L10n.t("隐藏其他", "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(withTitle: L10n.t("显示全部", "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: L10n.t("退出 PrivacyGuard", "Quit PrivacyGuard"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appMenuItem.submenu = appMenu
    mainMenu.addItem(appMenuItem)

    // Edit Menu (enables Cmd+C/V/X/A/Z in NSTextView across main window & alert panel)
    let editMenuItem = NSMenuItem()
    let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
    editMenu.addItem(withTitle: L10n.t("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
    let redoItem = editMenu.addItem(withTitle: L10n.t("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
    redoItem.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editMenuItem.submenu = editMenu
    mainMenu.addItem(editMenuItem)

    // Guard Actions Menu
    let guardMenuItem = NSMenuItem()
    let guardMenu = NSMenu(title: L10n.t("防护", "Protection"))
    let pauseItem = guardMenu.addItem(withTitle: L10n.t("暂停 / 恢复防护 5 分钟", "Pause / Resume for 5 min"), action: #selector(AppDelegate.togglePauseFromMenu(_:)), keyEquivalent: "p")
    pauseItem.target = target
    let refreshItem = guardMenu.addItem(withTitle: L10n.t("刷新当前页面", "Refresh Active Tab"), action: #selector(AppDelegate.refreshActiveTabFromMenu(_:)), keyEquivalent: "r")
    refreshItem.target = target
    let testPopupItem = guardMenu.addItem(withTitle: L10n.t("测试拦截弹窗", "Test Interception Popup"), action: #selector(AppDelegate.triggerTestPopupFromMenu(_:)), keyEquivalent: "t")
    testPopupItem.target = target
    guardMenuItem.submenu = guardMenu
    mainMenu.addItem(guardMenuItem)

    // View / Navigation Menu (Cmd+1..5 + Sidebar toggle)
    let viewMenuItem = NSMenuItem()
    let viewMenu = NSMenu(title: L10n.t("显示", "View"))
    let tabItems: [(String, Selector, String)] = [
        (L10n.t("通用设置", "General"), #selector(AppDelegate.selectGeneralTab(_:)), "1"),
        (L10n.t("监控应用", "Monitored Apps"), #selector(AppDelegate.selectAppsTab(_:)), "2"),
        (L10n.t("敏感规则", "Detection Rules"), #selector(AppDelegate.selectRulesTab(_:)), "3"),
        (L10n.t("审计日志", "Audit Logs"), #selector(AppDelegate.selectLogsTab(_:)), "4"),
        (L10n.t("沙盒演示", "Live Sandbox"), #selector(AppDelegate.selectSandboxTab(_:)), "5")
    ]
    for (title, selector, key) in tabItems {
        let item = viewMenu.addItem(withTitle: title, action: selector, keyEquivalent: key)
        item.target = target
    }
    viewMenu.addItem(.separator())
    let toggleSidebar = viewMenu.addItem(withTitle: L10n.t("显示/隐藏侧边栏", "Toggle Sidebar"), action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s")
    toggleSidebar.keyEquivalentModifierMask = [.command, .control]
    viewMenuItem.submenu = viewMenu
    mainMenu.addItem(viewMenuItem)

    // Window Menu (enables Cmd+O / Cmd+W / Cmd+M)
    let windowMenuItem = NSMenuItem()
    let windowMenu = NSMenu(title: L10n.t("窗口", "Window"))
    let openMainItem = windowMenu.addItem(withTitle: L10n.t("打开主界面", "Open Main Window"), action: #selector(AppDelegate.openMainWindowFromMenu(_:)), keyEquivalent: "o")
    openMainItem.target = target
    windowMenu.addItem(.separator())
    windowMenu.addItem(withTitle: L10n.t("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowMenu.addItem(withTitle: L10n.t("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowMenuItem.submenu = windowMenu
    mainMenu.addItem(windowMenuItem)

    return mainMenu
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configStore = ConfigStore()
    private let scanner = ScannerService()
    private let auditLogger = AuditLogger()
    private lazy var appDiscovery = AppDiscovery(configStore: configStore)
    private lazy var monitor = ClipboardMonitor(
        scanner: scanner,
        configStore: configStore,
        appDiscovery: appDiscovery,
        auditLogger: auditLogger
    )
    private var menuBarController: MenuBarController?
    private var mainWindowController: MainWindowController?
    private var reopenObserver: NSObjectProtocol?
    private var languageObserver: NSObjectProtocol?
    private let launchInBackground: Bool

    init(launchInBackground: Bool) {
        self.launchInBackground = launchInBackground
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildStandardMainMenu(target: self)
        languageObserver = NotificationCenter.default.addObserver(
            forName: .appLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            NSApp.mainMenu = buildStandardMainMenu(target: self)
            self.menuBarController?.refreshIconFromState()
        }

        if let icon = IconLoader.appIcon() {
            NSApp.applicationIconImage = icon
        }

        let menuCtrl = MenuBarController(
            configStore: configStore,
            scanner: scanner,
            appDiscovery: appDiscovery,
            monitor: monitor,
            auditLogger: auditLogger
        )
        let mainCtrl = MainWindowController(
            configStore: configStore,
            scanner: scanner,
            appDiscovery: appDiscovery,
            monitor: monitor,
            auditLogger: auditLogger
        )

        menuCtrl.onOpenMainWindow = { [weak mainCtrl] in
            mainCtrl?.showAndActivate()
        }
        menuCtrl.onDataUpdated = { [weak mainCtrl] in
            mainCtrl?.refreshAll()
        }
        mainCtrl.onTriggerTestPopup = { [weak menuCtrl] in
            menuCtrl?.triggerTestPopup()
        }
        mainCtrl.onStateChanged = { [weak menuCtrl] in
            menuCtrl?.refreshIconFromState()
        }

        self.menuBarController = menuCtrl
        self.mainWindowController = mainCtrl

        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: reopenNotificationName,
            object: nil,
            queue: .main
        ) { [weak mainCtrl] _ in
            mainCtrl?.showAndActivate()
        }

        monitor.start()
        let shouldStartSilently = Self.shouldStartInBackground(
            launchInBackgroundArg: launchInBackground,
            launchedAsLoginItem: Self.isLaunchedAsLoginItem(),
            showMainWindowOnLoginLaunch: configStore.config.showMainWindowOnLoginLaunch
        )
        if shouldStartSilently {
            NSApp.setActivationPolicy(.accessory)
        } else {
            mainCtrl.showAndActivate()
        }
    }

    static func shouldStartInBackground(
        launchInBackgroundArg: Bool,
        launchedAsLoginItem: Bool,
        showMainWindowOnLoginLaunch: Bool
    ) -> Bool {
        if launchInBackgroundArg { return true }
        if launchedAsLoginItem && !showMainWindowOnLoginLaunch { return true }
        return false
    }

    private static func isLaunchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication,
              let propData = event.paramDescriptor(forKeyword: keyAEPropData) else {
            return false
        }
        return propData.enumCodeValue == keyAELaunchedAsLogInItem
    }

    // MARK: - Menu Shortcut Actions

    @objc func openSettings(_ sender: Any?) {
        mainWindowController?.selectTab(.general)
    }

    @objc func openMainWindowFromMenu(_ sender: Any?) {
        mainWindowController?.showAndActivate()
    }

    @objc func togglePauseFromMenu(_ sender: Any?) {
        mainWindowController?.togglePause5Minutes()
    }

    @objc func refreshActiveTabFromMenu(_ sender: Any?) {
        mainWindowController?.refreshActiveTab()
    }

    @objc func triggerTestPopupFromMenu(_ sender: Any?) {
        menuBarController?.triggerTestPopup()
    }

    @objc func selectGeneralTab(_ sender: Any?) {
        mainWindowController?.selectTab(.general)
    }

    @objc func selectAppsTab(_ sender: Any?) {
        mainWindowController?.selectTab(.apps)
    }

    @objc func selectRulesTab(_ sender: Any?) {
        mainWindowController?.selectTab(.rules)
    }

    @objc func selectLogsTab(_ sender: Any?) {
        mainWindowController?.selectTab(.logs)
    }

    @objc func selectSandboxTab(_ sender: Any?) {
        mainWindowController?.selectTab(.sandbox)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindowController?.showAndActivate()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let observer = reopenObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        if let observer = languageObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        monitor.stop()
        configStore.flushPendingSaves()
    }
}

// MARK: - Entry Point

let args = Array(CommandLine.arguments.dropFirst())

if args.contains("--self-test") {
    exit(SelfTestRunner.run())
}

if args.contains("--check") {
    exit(runCLICheck(arguments: args))
}

let instanceLock = SingleInstanceLock()
guard instanceLock.acquire() else {
    DistributedNotificationCenter.default().postNotificationName(
        reopenNotificationName,
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
    exit(0)
}

let launchInBackground = args.contains("--background")
let app = NSApplication.shared
// Start as accessory so silent login launches never flash a Dock icon;
// MainWindowController.showAndActivate() promotes back to .regular when showing the window.
app.setActivationPolicy(.accessory)
let delegate = AppDelegate(launchInBackground: launchInBackground)
app.delegate = delegate
app.run()
