import AppKit
import AppIntents

@MainActor enum TeXwingBridge {
    private static var pendingOpen = false
    private static var presentPanel: (() -> Void)?

    // An explicit Open intent can arrive before the menu bar agent is ready.
    static func showPanel() {
        guard let presentPanel else { pendingOpen = true; return }
        presentPanel()
    }
    static func installPanelHandler(_ handler: @escaping () -> Void) {
        presentPanel = handler
        if pendingOpen {
            pendingOpen = false
            handler()
        }
    }
    static func convert(_ input:String) -> String {
        let conversion = MathEngine.shared.convert(input, italic: MathEngine.usesMathLetters)
        return conversion.canCommit ? conversion.text : ""
    }
    static func symbols(matching query:String) -> [(command:String,symbol:String)] {
        let engine = MathEngine.shared
        return engine.matching(query).filter { $0.isSymbol && $0.glyph != "⋯" }.prefix(40).map {
            (command:$0.name, symbol:$0.glyph)
        }
    }
}

#if !TEST_INTENTS
@main
#endif
@MainActor final class TeXwingApplication: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem?
    private lazy var palette: Palette = {
        let p = Palette()
        p.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        p.matchesShortcut = { [weak self] in self?.shortcut?.matches($0) == true }
        p.onSettings = { [weak self] in self?.showSettings() }
        return p
    }()
    private var shortcut: GlobalShortcut!

    static func main() {
        let delegate = TeXwingApplication()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        bar.button?.target = self
        bar.button?.action = #selector(statusClicked(_:))
        bar.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status = bar
        shortcut = GlobalShortcut { [weak self] in self?.togglePalette() }
        shortcut.onChange = { [weak self] in self?.updateStatus() }
        shortcut.start()
        AppUpdates.shared.onStatusChange = { [weak self] in self?.updateStatus() }
        AppUpdates.shared.start()
        updateStatus()
        TeXwingShortcuts.updateAppShortcutParameters()
        if CommandLine.arguments.contains("--show") { TeXwingBridge.showPanel() }
        TeXwingBridge.installPanelHandler { [weak self] in self?.openWindow() }
    }

    // Launching or reactivating the agent can be part of a Spotlight query.
    // Only a shortcut, a menu click or the explicit Open intent requests a panel.
    func applicationShouldOpenUntitledFile(_ sender:NSApplication) -> Bool {
        false
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        false
    }
    func applicationWillTerminate(_ notification:Notification) {
        shortcut?.unregister()
    }
    private func openWindow() { palette.show() }
    private func togglePalette() {
        if palette.panel.isKeyWindow { palette.hide() } else { openWindow() }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = makeMenu()
            sender.highlight(true)
            defer { sender.highlight(false) }
            menu.popUp(positioning: nil, at: .init(x: 0, y: sender.isFlipped ? sender.bounds.maxY : 0), in: sender)
        } else {
            togglePalette()
        }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        if let version = AppUpdates.shared.pendingVersion {
            let item = NSMenuItem(title:L10n.format("업데이트 보기 (%@)…", version), action:#selector(AppUpdates.check(_:)), keyEquivalent:"")
            item.target = AppUpdates.shared
            item.image = NSImage(systemSymbolName:"arrow.down.circle", accessibilityDescription:nil)
            menu.addItem(item)
        }
        let preferences = NSMenuItem(title:L10n.text("설정…"), action:#selector(showSettings), keyEquivalent:",")
        preferences.target = self
        preferences.image = NSImage(systemSymbolName:"gearshape", accessibilityDescription:nil)
        menu.addItem(preferences)
        menu.addItem(.separator())
        let quit = NSMenuItem(title:L10n.text("종료"), action:#selector(quit), keyEquivalent:"q")
        quit.target = self
        quit.image = NSImage(systemSymbolName:"power", accessibilityDescription:nil)
        menu.addItem(quit)
        return menu
    }

    private func updateStatus() {
        let pending = AppUpdates.shared.pendingVersion
        status?.button?.image = NSImage(systemSymbolName:pending == nil ? "function" : "arrow.down.circle.fill",
                                        accessibilityDescription:"TeXwing")
        if let pending {
            status?.button?.toolTip = L10n.format("TeXwing %@ 업데이트 사용 가능 · 우클릭으로 보기", pending)
            return
        }
        let keys = shortcut.label
        status?.button?.toolTip = keys.isEmpty ? L10n.text("수식 창 열기 · 우클릭으로 설정") : L10n.format("수식 창 열기  %@ · 우클릭으로 설정", keys)
    }

    @objc private func showSettings() {
        if palette.panel.isVisible { palette.hide(restore:false) }
        shortcut.showSettings()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
