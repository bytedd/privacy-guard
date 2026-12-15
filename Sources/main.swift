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

func runCLICheck(arguments: [String]) -> Int32 {
    let redactedOnly = arguments.contains("--redacted-only")
    let filtered = arguments.filter { $0 != "--check" && $0 != "--redacted-only" }

    let inputText: String
    if !filtered.isEmpty {
        inputText = filtered.joined(separator: " ")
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
    let settingsItem = appMenu.addItem(withTitle: "设置…", action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
    settingsItem.target = target
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "隐藏 PrivacyGuard", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "退出 PrivacyGuard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appMenuItem.submenu = appMenu
    mainMenu.addItem(appMenuItem)

    // Edit Menu (enables Cmd+C/V/X/A/Z in NSTextView across main window & alert panel)
    let editMenuItem = NSMenuItem()
    let editMenu = NSMenu(title: "编辑")
    editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
    let redoItem = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
    redoItem.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editMenuItem.submenu = editMenu
    mainMenu.addItem(editMenuItem)

    // Guard Actions Menu
    let guardMenuItem = NSMenuItem()
    let guardMenu = NSMenu(title: "防护")
    let pauseItem = guardMenu.addItem(withTitle: "暂停 / 恢复防护 5 分钟", action: #selector(AppDelegate.togglePauseFromMenu(_:)), keyEquivalent: "p")
    pauseItem.target = target
    let refreshItem = guardMenu.addItem(withTitle: "刷新当前页面", action: #selector(AppDelegate.refreshActiveTabFromMenu(_:)), keyEquivalent: "r")
    refreshItem.target = target
    let testPopupItem = guardMenu.addItem(withTitle: "测试拦截弹窗", action: #selector(AppDelegate.triggerTestPopupFromMenu(_:)), keyEquivalent: "t")
    testPopupItem.target = target
    guardMenuItem.submenu = guardMenu
    mainMenu.addItem(guardMenuItem)

    // View / Navigation Menu (Cmd+1..5 + Sidebar toggle)
    let viewMenuItem = NSMenuItem()
    let viewMenu = NSMenu(title: "显示")
    let tabItems: [(String, Selector, String)] = [
        ("通用设置", #selector(AppDelegate.selectGeneralTab(_:)), "1"),
        ("监控应用", #selector(AppDelegate.selectAppsTab(_:)), "2"),
        ("敏感规则", #selector(AppDelegate.selectRulesTab(_:)), "3"),
        ("审计日志", #selector(AppDelegate.selectLogsTab(_:)), "4"),
        ("沙盒演示", #selector(AppDelegate.selectSandboxTab(_:)), "5")
    ]
    for (title, selector, key) in tabItems {
        let item = viewMenu.addItem(withTitle: title, action: selector, keyEquivalent: key)
        item.target = target
    }
    viewMenu.addItem(.separator())
    let toggleSidebar = viewMenu.addItem(withTitle: "显示/隐藏侧边栏", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s")
    toggleSidebar.keyEquivalentModifierMask = [.command, .control]
    viewMenuItem.submenu = viewMenu
    mainMenu.addItem(viewMenuItem)

    // Window Menu (enables Cmd+O / Cmd+W / Cmd+M)
    let windowMenuItem = NSMenuItem()
    let windowMenu = NSMenu(title: "窗口")
    let openMainItem = windowMenu.addItem(withTitle: "打开主界面", action: #selector(AppDelegate.openMainWindowFromMenu(_:)), keyEquivalent: "o")
    openMainItem.target = target
    windowMenu.addItem(.separator())
    windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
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
    private let launchInBackground: Bool

    init(launchInBackground: Bool) {
        self.launchInBackground = launchInBackground
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildStandardMainMenu(target: self)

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
        if launchInBackground {
            NSApp.setActivationPolicy(.accessory)
        } else {
            mainCtrl.showAndActivate()
        }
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
        monitor.stop()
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
app.setActivationPolicy(launchInBackground ? .accessory : .regular)
let delegate = AppDelegate(launchInBackground: launchInBackground)
app.delegate = delegate
app.run()
