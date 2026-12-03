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
    private var observation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        if let window = settings?.window {
            window.makeKeyAndOrderFront(nil)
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
        popover.performClose(nil)
        if settings == nil {
            let content = NSHostingController(rootView: SettingsView(store: store, focus: focus))
            let window = NSWindow(contentViewController: content)
            window.title = String(localized: "OpenCode 用量设置")
            window.styleMask = [.titled, .closable]
            window.delegate = self
            window.center()
            settings = NSWindowController(window: window)
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        settings?.showWindow(nil)
        settings?.window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settings?.window {
            settings = nil
        }
    }
}
