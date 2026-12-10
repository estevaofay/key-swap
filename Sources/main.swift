import AppKit
import IOKit.hid
import ServiceManagement

private let swapSectionAndGrave: [[String: UInt64]] = [
    ["HIDKeyboardModifierMappingSrc": 0x7_0000_0064, "HIDKeyboardModifierMappingDst": 0x7_0000_0035],
    ["HIDKeyboardModifierMappingSrc": 0x7_0000_0035, "HIDKeyboardModifierMappingDst": 0x7_0000_0064],
]

private enum Remapper {
    static let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    static var builtInKeyboards: [IOHIDServiceClient] {
        guard let services = IOHIDEventSystemClientCopyServices(client) else { return [] }
        return (services as NSArray).map { $0 as! IOHIDServiceClient }.filter { service in
            IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
                && (IOHIDServiceClientCopyProperty(service, "Built-In" as CFString) as? Bool) == true
        }
    }

    /// Returns how many built-in keyboards read back the requested mapping.
    static func apply(_ mapping: [[String: UInt64]]) -> Int {
        builtInKeyboards.filter { service in
            IOHIDServiceClientSetProperty(service, "UserKeyMapping" as CFString, mapping as CFArray)
            let current = IOHIDServiceClientCopyProperty(service, "UserKeyMapping" as CFString) as? [[String: UInt64]] ?? []
            return current == mapping
        }.count
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var accessTimer: Timer?
    private var keyboardsSwapped = 0

    private var swapEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "swapEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "swapEnabled") }
    }

    private var hasInputMonitoring: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(sync), name: NSWorkspace.didWakeNotification, object: nil)

        if !UserDefaults.standard.bool(forKey: "loginItemOffered") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemOffered")
        }

        if !hasInputMonitoring {
            IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            accessTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self, self.hasInputMonitoring else { return }
                    timer.invalidate()
                    self.sync()
                }
            }
        }
        sync()
    }

    func applicationWillTerminate(_ notification: Notification) {
        _ = Remapper.apply([])
    }

    @objc private func sync() {
        keyboardsSwapped = Remapper.apply(swapEnabled ? swapSectionAndGrave : [])
        statusItem.button?.image = NSImage(
            systemSymbolName: swapEnabled ? "keyboard.fill" : "keyboard",
            accessibilityDescription: "Key Swap")
    }

    private var statusLine: String {
        if !hasInputMonitoring { return "Needs Input Monitoring permission" }
        if !swapEnabled { return "Off: keys are back to factory layout" }
        if keyboardsSwapped == 0 { return "No built-in keyboard found" }
        return "On: the key next to 1 types ` and ~"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        sync()
        menu.removeAllItems()
        menu.addItem(withTitle: statusLine, action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        let toggle = menu.addItem(withTitle: "Swap § and ` Keys", action: #selector(toggleSwap), keyEquivalent: "")
        toggle.target = self
        toggle.state = swapEnabled ? .on : .off

        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        if !hasInputMonitoring {
            let grant = menu.addItem(
                withTitle: "Allow Input Monitoring…", action: #selector(openInputMonitoring), keyEquivalent: "")
            grant.target = self
        }

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Key Swap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggleSwap() {
        swapEnabled.toggle()
        sync()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openInputMonitoring() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
