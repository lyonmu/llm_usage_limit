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
                                   keychain: KeychainStore(service: "io.github.lyonmu.llm-usage-limit"))
    private var settings: NSWindowController?
    private var openSettingsAfterPopoverCloses = false
    private var promotedForSettings = false
    private var observation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        statusItem.button?.imagePosition = .imageLeading
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: UsagePanel(
            store: store,
            openSettings: { [weak self] kind in self?.openSettings(kind) }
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

    @objc private func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showUsagePanel()
        }
    }

    private func showUsagePanel() {
        guard !popover.isShown, let button = statusItem.button else { return }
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
        let issue = response.failure ?? store.credentialFailure(for: .quotas)
        let symbol = issue == nil && store.canQuery(.quotas) ? "chart.bar.xaxis" : "exclamationmark.circle"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "chart.bar", accessibilityDescription: nil)
        image?.isTemplate = true
        button.image = image

        let label: String
        if let snapshot = store.quotaSnapshot {
            let period = snapshot.highest
            let percent = snapshot[period].percent
            button.title = "\(percent)%"
            label = String(localized: "OpenCode 用量，\(period.title)已用 \(percent)%")
        } else {
            button.title = store.canQuery(.quotas) ? "—" : ""
            label = store.canQuery(.quotas)
                ? String(localized: "OpenCode 用量，尚无额度数据")
                : String(localized: "OpenCode 用量，配置 API Key")
        }
        let description = issue.map { label + "。 " + $0.message(for: .quotas) } ?? label
        button.setAccessibilityLabel(description)
        button.toolTip = description
    }

    private func openSettings(_ focus: CredentialKind?) {
        if settings == nil {
            let content = NSHostingController(rootView: SettingsView(store: store, focus: focus))
            let window = NSWindow(contentViewController: content)
            window.title = String(localized: "OpenCode 用量设置")
            window.styleMask = [.titled, .closable]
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
        guard let settings else { return }
        if NSApp.activationPolicy() == .accessory {
            promotedForSettings = NSApp.setActivationPolicy(.regular)
        }
        settings.showWindow(nil)
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        settings.window?.makeKeyAndOrderFront(nil)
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
            if promotedForSettings {
                NSApp.setActivationPolicy(.accessory)
                promotedForSettings = false
            }
        }
    }
}
