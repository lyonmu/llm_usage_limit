import AppKit
import Combine
import SwiftUI
import UsageCore

@main
@MainActor
enum OpenCodeUsageApp {
    static func main() {
        let app = NSApplication.shared
        let controller = MenuBarController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store = UsageStore(client: OpenCodeUsageClient(),
                                   credentials: LocalCredentialStore())
    private var settings: NSWindowController?
    private var openSettingsAfterPopoverCloses = false
    private var promotedForSettings = false
    private var focusSettingsOnActivation = false
    private var observation: AnyCancellable?
    private var appliedStatus: StatusInputs?
    private lazy var chartImage = Self.templateImage("chart.bar.xaxis") ?? Self.templateImage("chart.bar")
    private lazy var warningImage = Self.templateImage("exclamationmark.circle") ?? Self.templateImage("chart.bar")

    /// 菜单栏标题、图标和提示所依赖的全部输入。
    private struct StatusInputs: Equatable {
        var hasKey: Bool
        var issue: UsageFailure?
        var waitingForRetry: Bool
        var period: QuotaPeriod
        var percent: Int?
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        statusItem.button?.imagePosition = .imageLeading
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: UsagePanel(
            store: store,
            openSettings: { [weak self] in self?.openSettings() }
        ))
        observation = store.objectWillChange.sink { [weak self] in
            Task { @MainActor in self?.updateStatusItem() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(clockChanged), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(clockChanged), name: .NSSystemClockDidChange, object: nil)
        updateStatusItem()
        store.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settings != nil {
            presentSettings()
        } else {
            showUsagePanel()
        }
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard focusSettingsOnActivation else { return }
        focusSettingsOnActivation = false
        settings?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showUsagePanel()
        }
    }

    private func showUsagePanel() {
        guard !popover.isShown, let button = statusItem.button else { return }
        popover.appearance = NSApp.effectiveAppearance
        store.showPanel(true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        store.showPanel(false)
        if openSettingsAfterPopoverCloses {
            openSettingsAfterPopoverCloses = false
            presentSettings()
        }
    }

    @objc private func clockChanged() {
        store.tick()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let response = store.feed(.quotas)
        let hasKey = store.apiKey != nil
        let issue = response.failure ?? store.credentialFailure
        let period = store.menuBarPeriod
        var percent: Int?
        if case let .quotas(snapshot) = response.snapshot { percent = snapshot[period].percent }
        var waitingForRetry = false
        if case let .rateLimited(retryAt) = issue, let retryAt { waitingForRetry = retryAt > Date() }

        // 每次 store 发布都会走到这里，输入未变时跳过文案拼接和 AppKit 赋值。
        let inputs = StatusInputs(hasKey: hasKey, issue: issue, waitingForRetry: waitingForRetry,
                                  period: period, percent: percent)
        guard inputs != appliedStatus else { return }
        appliedStatus = inputs

        button.image = issue == nil && hasKey ? chartImage : warningImage

        let label: String
        if let percent {
            button.title = "\(period.shortLabel) \(percent)%"
            label = String(localized: "OpenCode 用量，\(period.title)已用 \(percent)%")
        } else {
            button.title = hasKey ? "—" : ""
            label = hasKey
                ? String(localized: "OpenCode 用量，尚无额度数据")
                : String(localized: "OpenCode 用量，配置 API Key")
        }
        let description = issue.map { label + "。 " + $0.message(for: .quotas) } ?? label
        button.setAccessibilityLabel(description)
        button.toolTip = description
    }

    private static func templateImage(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    private func openSettings() {
        if settings == nil {
            let content = NSHostingController(rootView: SettingsView(store: store))
            let window = NSPanel(
                contentRect: NSRect(origin: .zero, size: content.view.fittingSize),
                styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            window.contentViewController = content
            window.title = String(localized: "OpenCode 用量设置")
            window.hidesOnDeactivate = false
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            if #available(macOS 13, *) {
                window.collectionBehavior.insert(.canJoinAllApplications)
            }
            window.delegate = self
            window.center()
            settings = NSWindowController(window: window)
        }
        if popover.isShown {
            openSettingsAfterPopoverCloses = true
            popover.performClose(nil)
        } else {
            presentSettings()
        }
    }

    private func presentSettings() {
        guard let settings, let window = settings.window else { return }
        if NSApp.activationPolicy() == .accessory {
            promotedForSettings = NSApp.setActivationPolicy(.regular)
        }
        settings.showWindow(nil)
        focusSettingsOnActivation = !NSApp.isActive
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(nil)
        // Activation can finish later. Raise the settings window even if the app is still inactive.
        window.orderFrontRegardless()
    }

    private func installEditMenu() {
        let mainMenu = NSMenu()
        let edit = NSMenu(title: String(localized: "编辑"))
        edit.addItem(withTitle: String(localized: "剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "退出"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        let editItem = NSMenuItem()
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settings?.window {
            settings = nil
            focusSettingsOnActivation = false
            if promotedForSettings {
                NSApp.setActivationPolicy(.accessory)
                promotedForSettings = false
            }
        }
    }
}
