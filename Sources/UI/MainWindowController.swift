import AppKit
import Foundation
import SwiftUI

final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let monitor: ClipboardMonitor
    private let viewModel: MainViewModel
    private var uiRefreshTimer: Timer?

    var onTriggerTestPopup: (() -> Void)? {
        didSet { viewModel.onTriggerTestPopup = onTriggerTestPopup }
    }

    var onStateChanged: (() -> Void)?

    convenience init(services: AppServices) {
        self.init(
            configStore: services.configStore,
            scanner: services.scanner,
            appDiscovery: services.appDiscovery,
            monitor: services.monitor,
            auditLogger: services.auditLogger
        )
    }

    init(
        configStore: ConfigStore,
        scanner: ScannerService,
        appDiscovery: AppDiscovery,
        monitor: ClipboardMonitor,
        auditLogger: AuditLogger
    ) {
        self.monitor = monitor
        self.viewModel = MainViewModel(
            configStore: configStore,
            scanner: scanner,
            appDiscovery: appDiscovery,
            monitor: monitor,
            auditLogger: auditLogger
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "PrivacyGuard"
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 800, height: 540)
        window.isReleasedWhenClosed = false
        window.center()

        let hostingController = NSHostingController(rootView: ModernMainView(vm: viewModel))
        window.contentViewController = hostingController

        super.init(window: window)
        window.delegate = self
        viewModel.hostWindow = window
        viewModel.onStateChanged = { [weak self] in
            self?.syncCountdownTimer()
            self?.onStateChanged?()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAndActivate() {
        let wasAccessory = (NSApp.activationPolicy() != .regular)
        if wasAccessory {
            NSApp.setActivationPolicy(.regular)
        }
        if let icon = IconLoader.appIcon() {
            NSApp.applicationIconImage = icon
        }
        refreshAll()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if wasAccessory {
            // Promoting from .accessory to .regular is asynchronous in WindowServer;
            // re-assert key/front on the next runloop turn so the window reliably takes focus.
            DispatchQueue.main.async { [weak self] in
                self?.window?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        stopCountdownTimer()
        // Hide Dock running indicator dot when main window is closed, unless an interception
        // confirmation dialog is currently active (avoid disrupting its key focus).
        if !monitor.isPromptCurrentlyActive {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func refreshAll() {
        viewModel.refreshAll()
        syncCountdownTimer()
    }

    func selectTab(_ tab: MainTab) {
        viewModel.selectedTab = tab
        showAndActivate()
    }

    func togglePause5Minutes() {
        viewModel.togglePause5Minutes()
    }

    func refreshActiveTab() {
        switch viewModel.activeTab {
        case .general:
            viewModel.refreshAll()
        case .apps:
            viewModel.scanAndRefreshApps()
        case .rules:
            viewModel.reloadRules()
        case .logs:
            viewModel.refreshLogs()
        case .sandbox:
            viewModel.resetSandboxSample()
        }
    }

    private func syncCountdownTimer() {
        let needCountdown = (window?.isVisible == true) && monitor.remainingPauseSeconds > 0
        if needCountdown {
            guard uiRefreshTimer == nil else { return }
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.viewModel.refreshStatus()
                if self?.monitor.remainingPauseSeconds == 0 {
                    self?.stopCountdownTimer()
                }
            }
            t.tolerance = 0.25
            RunLoop.main.add(t, forMode: .common)
            uiRefreshTimer = t
        } else {
            stopCountdownTimer()
        }
    }

    private func stopCountdownTimer() {
        uiRefreshTimer?.invalidate()
        uiRefreshTimer = nil
    }
}
