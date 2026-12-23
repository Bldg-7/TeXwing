import AppKit
import Carbon.HIToolbox

/// Carbon and NSEvent use the same virtual key codes. Store the physical key so a
/// switch between Korean and English does not change the binding or its label.
struct ShortcutKey: Equatable {
    let code: UInt16
    let flags: NSEvent.ModifierFlags
    static let mask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    // Preserve the order of the original shortcut presets for migration.
    static let previous: [Self] = [
        .init(space: .option), .init(space: [.control, .option]),
        .init(space: [.option, .shift]), .init(space: [.control, .shift]),
        .init(space: [.control, .option, .command])
    ]
    static let standard = previous[0]

    private static let functionKeys: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
        105, 107, 113, 106, 64, 79, 80, 90
    ]
    private static let names: [UInt16:String] = {
        var names: [UInt16:String] = [
            36:"↩", 48:"⇥", 49:"Space", 50:"`",
            51:"⌫", 65:"⌨.", 67:"⌨×", 69:"⌨+", 71:"⌧", 75:"⌨/", 76:"⌤",
            78:"⌨−", 81:"⌨=", 93:"¥", 94:"_", 95:"⌨,", 114:"Help", 115:"↖",
            116:"⇞", 117:"⌦", 119:"↘", 121:"⇟", 123:"←", 124:"→", 125:"↓", 126:"↑"
        ]
        // ANSI hardware order, with ISO § at virtual key 10.
        for (code, character) in "ASDFHGZXCV§BQWERYT123465=97-80]OU[IP".enumerated() {
            names[UInt16(code)] = String(character)
        }
        for (offset, character) in "LJ'K;\\,/NM.".enumerated() {
            names[UInt16(37 + offset)] = String(character)
        }
        for (n, code) in functionKeys.enumerated() { names[code] = "F\(n + 1)" }
        let numberPad: [UInt16] = [82,83,84,85,86,87,88,89,91,92]
        for (n, code) in numberPad.enumerated() { names[code] = "⌨\(n)" }
        return names
    }()

    private init(space: NSEvent.ModifierFlags) {
        code = UInt16(kVK_Space)
        flags = space
    }

    init?(code: UInt16, flags: NSEvent.ModifierFlags) {
        let clean = flags.intersection(Self.mask)
        guard Self.names[code] != nil,
              !clean.intersection([.control, .option, .command]).isEmpty || Self.functionKeys.contains(code)
        else { return nil }
        self.code = code
        self.flags = clean
    }

    static func symbols(_ flags: NSEvent.ModifierFlags) -> String {
        let glyphs: [(NSEvent.ModifierFlags,String)] = [
            (.control,"⌃"), (.option,"⌥"), (.shift,"⇧"), (.command,"⌘")
        ]
        return glyphs.compactMap { flags.contains($0.0) ? $0.1 : nil }.joined()
    }

    var label: String { Self.symbols(flags) + (Self.names[code] ?? "") }

    var carbonFlags: UInt32 {
        var value = 0
        if flags.contains(.control) { value |= controlKey }
        if flags.contains(.option)  { value |= optionKey }
        if flags.contains(.shift)   { value |= shiftKey }
        if flags.contains(.command) { value |= cmdKey }
        return UInt32(value)
    }

    var conflictsWithEditor: Bool {
        if flags == [.shift, .command] && code == kVK_ANSI_Z { return true }
        return flags == .command && [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X,
            kVK_ANSI_Z, kVK_ANSI_W, kVK_ANSI_Q, kVK_ANSI_Comma, kVK_Return,
            kVK_ANSI_KeypadEnter].contains(Int(code))
    }

    static func saved(in defaults: UserDefaults) -> Self? {
        if let data = defaults.dictionary(forKey: "globalShortcut") as? [String:Int],
           let raw = data["code"], let code = UInt16(exactly: raw),
           let mods = data["flags"], let bits = UInt(exactly: mods),
           let binding = Self(code: code, flags: .init(rawValue: bits)), !binding.conflictsWithEditor {
            return binding
        }
        if let old = defaults.object(forKey: "shortcut") as? Int, previous.indices.contains(old) {
            return previous[old]
        }
        return nil
    }

    func save(in defaults: UserDefaults) {
        defaults.set(["code":Int(code), "flags":Int(flags.rawValue)], forKey:"globalShortcut")
        defaults.removeObject(forKey:"shortcut")
    }

    @MainActor var isSystemShortcut: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let shortcuts = list?.takeRetainedValue() as? [[String:Any]] else { return false }
        return shortcuts.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true &&
            $0[kHISymbolicHotKeyCode as String] as? Int == Int(code) &&
            $0[kHISymbolicHotKeyModifiers as String] as? Int == Int(carbonFlags)
        }
    }
}

@MainActor
final class GlobalShortcut {
    private static let signature: OSType = 0x54585747 // TXWG
    private let action: () -> Void
    private var handler: EventHandlerRef?
    private var key: EventHotKeyRef?
    private var generation: UInt32 = 0
    private var isDown = false
    private var settings: SettingsWindow?
    fileprivate private(set) var current: ShortcutKey?
    var onChange: (() -> Void)?
    var label: String { current?.label ?? "" }

    init(action: @escaping () -> Void) { self.action = action }

    func start() {
        if let saved = ShortcutKey.saved(in: .standard) {
            // Never silently replace a user's custom shortcut after a conflict.
            if register(saved) { saved.save(in: .standard) }
        } else if let first = ShortcutKey.previous.first(where: { register($0) }) {
            first.save(in: .standard)
        }
    }

    func matches(_ event: NSEvent) -> Bool {
        guard let current else { return false }
        return event.keyCode == current.code &&
            event.modifierFlags.intersection(ShortcutKey.mask) == current.flags
    }

    func showSettings() {
        if settings == nil { settings = SettingsWindow(owner:self) }
        NSApp.activate()
        settings?.present()
    }

    private func installHandler() -> Bool {
        if handler != nil { return true }
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                guard id.signature == GlobalShortcut.signature, owner.generation == id.id
                else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                let trigger = pressed && !owner.isDown
                owner.isDown = pressed
                if trigger {
                    // The already registered combination arrives here instead of keyDown.
                    if owner.settings?.isRecording == true { owner.settings?.cancelRecording() }
                    else { owner.action() }
                }
                return noErr
            }
        }, events.count, events, context, &handler) == noErr
    }

    /// Keep the previous registration until the new one succeeds.
    private func register(_ binding: ShortcutKey) -> Bool {
        if current == binding { return true }
        guard !binding.conflictsWithEditor, !binding.isSystemShortcut, installHandler() else { return false }
        let id = EventHotKeyID(signature: Self.signature, id: generation &+ 1)
        var candidate: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(binding.code), binding.carbonFlags, id,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &candidate)
        guard status == noErr, let candidate else { return false }
        if let key, UnregisterEventHotKey(key) != noErr {
            UnregisterEventHotKey(candidate)
            return false
        }
        key = candidate
        generation = id.id
        current = binding
        isDown = false
        return true
    }

    fileprivate func change(to binding: ShortcutKey) -> Bool {
        guard register(binding) else { return false }
        binding.save(in: .standard)
        onChange?()
        return true
    }

    func unregister() {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        key = nil
        handler = nil
        current = nil
        isDown = false
    }

    isolated deinit { unregister() }
}

@MainActor protocol InputSourceSettings {
    var status: InputSourceStatus { get }
    func add() async throws
}

extension InputSourceManager: InputSourceSettings {}

enum InputSettingsDestination { case keyboard, folder }

/// Only this key window receives recording events. No event taps or input monitoring.
@MainActor final class SettingsWindow: NSWindow {
    private weak var owner: GlobalShortcut?
    private let mathLetters = NSSwitch()
    private let operatorSpacing = NSSwitch()
    private let inputSettings = NSButton(title:L10n.text("입력기 설정"), target:nil, action:nil)
    private let inputStatus = NSTextField(labelWithString:"")
    private var inputRefresh: Task<Void, Never>?
    private var addingInput = false
    private let openInputSettings: @MainActor (InputSettingsDestination) -> Bool
    private let inputSources: any InputSourceSettings
    private let showInputAlert: @MainActor (NSAlert) -> NSApplication.ModalResponse
    private let automaticUpdates = NSSwitch()
    private let updateDetail = NSTextField(labelWithString:"")
    private let checkNow = NSButton(title:L10n.text("지금 확인…"), target:nil, action:nil)
    private let recorder = NSButton(title:"", target:nil, action:nil)
    private let reset = NSButton(title:L10n.text("단축키 초기화"), target:nil, action:nil)
    private let message = NSTextField(labelWithString:"")
    private(set) var isRecording = false

    init(owner: GlobalShortcut, inputSources: (any InputSourceSettings)? = nil,
         openInputSettings: @escaping @MainActor (InputSettingsDestination) -> Bool = { SettingsWindow.openSettings(for: $0) },
         showInputAlert: @escaping @MainActor (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }) {
        self.owner = owner
        self.inputSources = inputSources ?? InputSourceManager.shared
        self.showInputAlert = showInputAlert
        self.openInputSettings = openInputSettings
        super.init(contentRect:.init(x:0,y:0,width:436,height:426),
                   styleMask:[.titled,.closable], backing:.buffered, defer:false)
        title = L10n.text("설정")
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let view = contentView!
        let italic = NSImageView(image:NSImage(systemSymbolName:"italic",accessibilityDescription:nil)!)
        italic.symbolConfiguration = .init(pointSize:17, weight:.regular)
        italic.contentTintColor = .secondaryLabelColor
        let style = NSTextField(labelWithString:L10n.text("영문자를 수학체로 변환"))
        style.font = .systemFont(ofSize:13,weight:.medium)
        let example = NSTextField(labelWithString:"f(x) → 𝑓(𝑥)")
        example.font = .systemFont(ofSize:13)
        example.textColor = .secondaryLabelColor
        mathLetters.target = self
        mathLetters.action = #selector(changeMathLetters)
        mathLetters.setAccessibilityLabel(style.stringValue)
        let spacingDivider = NSBox()
        spacingDivider.boxType = .separator
        let spacingIcon = NSImageView(image:NSImage(systemSymbolName:"arrow.left.and.right",accessibilityDescription:nil)!)
        spacingIcon.symbolConfiguration = italic.symbolConfiguration
        spacingIcon.contentTintColor = .secondaryLabelColor
        let spacingTitle = NSTextField(labelWithString:L10n.text("연산자 자동 띄어쓰기"))
        spacingTitle.font = style.font
        let spacingExample = NSTextField(labelWithString:"1+2 → 1 + 2")
        spacingExample.font = example.font
        spacingExample.textColor = .secondaryLabelColor
        operatorSpacing.target = self
        operatorSpacing.action = #selector(changeOperatorSpacing)
        operatorSpacing.setAccessibilityLabel(spacingTitle.stringValue)
        let inputDivider = NSBox()
        inputDivider.boxType = .separator
        let inputIcon = NSImageView(image:NSImage(systemSymbolName:"textformat",accessibilityDescription:nil)!)
        inputIcon.symbolConfiguration = italic.symbolConfiguration
        inputIcon.contentTintColor = .secondaryLabelColor
        let inputTitle = NSTextField(labelWithString:L10n.text("TeXwing IME (실험 기능)"))
        inputTitle.font = style.font
        inputSettings.target = self
        inputSettings.action = #selector(showInputSettings)
        inputSettings.bezelStyle = .glass
        inputStatus.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        inputStatus.textColor = .secondaryLabelColor
        let divider = NSBox()
        divider.boxType = .separator
        let updateIcon = NSImageView(image:NSImage(systemSymbolName:"arrow.down.circle",accessibilityDescription:nil)!)
        updateIcon.symbolConfiguration = .init(pointSize:17, weight:.regular)
        updateIcon.contentTintColor = .secondaryLabelColor
        let updateTitle = NSTextField(labelWithString:L10n.text("자동 업데이트"))
        updateTitle.font = .systemFont(ofSize:13,weight:.medium)
        updateDetail.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        updateDetail.textColor = .secondaryLabelColor
        updateDetail.lineBreakMode = .byTruncatingTail
        automaticUpdates.target = self
        automaticUpdates.action = #selector(changeAutomaticUpdates)
        automaticUpdates.setAccessibilityLabel(updateTitle.stringValue)
        checkNow.target = self
        checkNow.action = #selector(checkUpdates)
        checkNow.setAccessibilityLabel(L10n.text("지금 업데이트 확인"))
        let shortcutDivider = NSBox()
        shortcutDivider.boxType = .separator
        let keyboard = NSImageView(image:NSImage(systemSymbolName:"keyboard",accessibilityDescription:nil)!)
        keyboard.symbolConfiguration = .init(pointSize:17, weight:.regular)
        keyboard.contentTintColor = .secondaryLabelColor
        let title = NSTextField(labelWithString:L10n.text("수식 창 단축키"))
        title.font = .systemFont(ofSize:13,weight:.medium)
        recorder.target = self
        recorder.action = #selector(record)
        recorder.bezelStyle = .glass
        recorder.controlSize = .large
        recorder.setAccessibilityLabel(L10n.text("수식 창 단축키 변경"))
        recorder.toolTip = L10n.text("단축키 변경")
        message.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        message.lineBreakMode = .byWordWrapping
        message.maximumNumberOfLines = 2
        reset.target = self
        reset.action = #selector(restoreDefault)
        reset.toolTip = L10n.text("⌥Space로 복원")
        let done = NSButton(title:L10n.text("완료"), target:self, action:#selector(finish))
        done.keyEquivalent = "\r"
        for item in [italic, style, example, mathLetters, spacingDivider, spacingIcon, spacingTitle, spacingExample,
                     operatorSpacing, inputDivider, inputIcon, inputTitle, inputStatus, inputSettings,
                     divider, updateIcon, updateTitle, updateDetail,
                     automaticUpdates, checkNow, shortcutDivider, keyboard, title, recorder, message, reset, done] as [NSView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        NSLayoutConstraint.activate([
            keyboard.widthAnchor.constraint(equalToConstant:24),
            italic.widthAnchor.constraint(equalTo:keyboard.widthAnchor),
            italic.centerXAnchor.constraint(equalTo:keyboard.centerXAnchor),
            italic.centerYAnchor.constraint(equalTo:style.centerYAnchor),
            style.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            style.topAnchor.constraint(equalTo:view.topAnchor,constant:18),
            example.leadingAnchor.constraint(equalTo:style.leadingAnchor),
            example.topAnchor.constraint(equalTo:style.bottomAnchor,constant:3),
            mathLetters.trailingAnchor.constraint(equalTo:recorder.trailingAnchor),
            mathLetters.centerYAnchor.constraint(equalTo:style.centerYAnchor,constant:10),
            spacingDivider.leadingAnchor.constraint(equalTo:divider.leadingAnchor),
            spacingDivider.trailingAnchor.constraint(equalTo:divider.trailingAnchor),
            spacingDivider.topAnchor.constraint(equalTo:example.bottomAnchor,constant:16),
            spacingDivider.heightAnchor.constraint(equalToConstant:1),
            spacingIcon.widthAnchor.constraint(equalTo:keyboard.widthAnchor),
            spacingIcon.centerXAnchor.constraint(equalTo:keyboard.centerXAnchor),
            spacingIcon.centerYAnchor.constraint(equalTo:spacingTitle.centerYAnchor),
            spacingTitle.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            spacingTitle.topAnchor.constraint(equalTo:spacingDivider.bottomAnchor,constant:16),
            spacingTitle.trailingAnchor.constraint(lessThanOrEqualTo:operatorSpacing.leadingAnchor,constant:-12),
            spacingExample.leadingAnchor.constraint(equalTo:spacingTitle.leadingAnchor),
            spacingExample.topAnchor.constraint(equalTo:spacingTitle.bottomAnchor,constant:3),
            operatorSpacing.trailingAnchor.constraint(equalTo:mathLetters.trailingAnchor),
            operatorSpacing.centerYAnchor.constraint(equalTo:spacingTitle.centerYAnchor,constant:10),
            inputDivider.leadingAnchor.constraint(equalTo:divider.leadingAnchor),
            inputDivider.trailingAnchor.constraint(equalTo:divider.trailingAnchor),
            inputDivider.topAnchor.constraint(equalTo:spacingExample.bottomAnchor,constant:16),
            inputDivider.heightAnchor.constraint(equalToConstant:1),
            inputIcon.widthAnchor.constraint(equalTo:keyboard.widthAnchor),
            inputIcon.centerXAnchor.constraint(equalTo:keyboard.centerXAnchor),
            inputIcon.centerYAnchor.constraint(equalTo:inputTitle.centerYAnchor),
            inputTitle.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            inputTitle.topAnchor.constraint(equalTo:inputDivider.bottomAnchor,constant:16),
            inputTitle.trailingAnchor.constraint(lessThanOrEqualTo:inputSettings.leadingAnchor,constant:-12),
            inputStatus.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            inputStatus.topAnchor.constraint(equalTo:inputTitle.bottomAnchor,constant:4),
            inputStatus.trailingAnchor.constraint(lessThanOrEqualTo:inputSettings.leadingAnchor,constant:-12),
            inputSettings.trailingAnchor.constraint(equalTo:mathLetters.trailingAnchor),
            inputSettings.centerYAnchor.constraint(equalTo:inputTitle.centerYAnchor,constant:10),
            divider.leadingAnchor.constraint(equalTo:keyboard.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo:recorder.trailingAnchor),
            divider.topAnchor.constraint(equalTo:inputStatus.bottomAnchor,constant:16),
            divider.heightAnchor.constraint(equalToConstant:1),
            updateIcon.centerXAnchor.constraint(equalTo:keyboard.centerXAnchor),
            updateIcon.widthAnchor.constraint(equalTo:keyboard.widthAnchor),
            updateIcon.centerYAnchor.constraint(equalTo:updateTitle.centerYAnchor),
            updateTitle.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            updateTitle.trailingAnchor.constraint(lessThanOrEqualTo:checkNow.leadingAnchor,constant:-6),
            updateTitle.topAnchor.constraint(equalTo:divider.bottomAnchor,constant:16),
            updateDetail.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            updateDetail.topAnchor.constraint(equalTo:updateTitle.bottomAnchor,constant:4),
            updateDetail.trailingAnchor.constraint(lessThanOrEqualTo:checkNow.leadingAnchor,constant:-6),
            automaticUpdates.trailingAnchor.constraint(equalTo:mathLetters.trailingAnchor),
            automaticUpdates.centerYAnchor.constraint(equalTo:updateTitle.centerYAnchor,constant:10),
            checkNow.trailingAnchor.constraint(equalTo:automaticUpdates.leadingAnchor,constant:-12),
            checkNow.centerYAnchor.constraint(equalTo:automaticUpdates.centerYAnchor),
            shortcutDivider.leadingAnchor.constraint(equalTo:divider.leadingAnchor),
            shortcutDivider.trailingAnchor.constraint(equalTo:divider.trailingAnchor),
            shortcutDivider.topAnchor.constraint(equalTo:divider.bottomAnchor,constant:69),
            shortcutDivider.heightAnchor.constraint(equalToConstant:1),
            keyboard.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:22),
            keyboard.centerYAnchor.constraint(equalTo:recorder.centerYAnchor),
            title.leadingAnchor.constraint(equalTo:keyboard.trailingAnchor,constant:9),
            title.centerYAnchor.constraint(equalTo:recorder.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo:recorder.leadingAnchor,constant:-12),
            style.trailingAnchor.constraint(lessThanOrEqualTo:mathLetters.leadingAnchor,constant:-12),
            recorder.topAnchor.constraint(equalTo:shortcutDivider.bottomAnchor,constant:14),
            recorder.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-20),
            recorder.widthAnchor.constraint(equalToConstant:152),
            recorder.heightAnchor.constraint(equalToConstant:34),
            message.leadingAnchor.constraint(equalTo:title.leadingAnchor),
            message.trailingAnchor.constraint(equalTo:recorder.trailingAnchor),
            message.topAnchor.constraint(equalTo:recorder.bottomAnchor,constant:5),
            reset.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:20),
            reset.centerYAnchor.constraint(equalTo:done.centerYAnchor),
            done.trailingAnchor.constraint(equalTo:recorder.trailingAnchor),
            done.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-18),
            done.widthAnchor.constraint(greaterThanOrEqualToConstant:72)
        ])
        let notifications = DistributedNotificationCenter.default()
        // Track list edits while System Settings is in front.
        notifications.addObserver(self, selector: #selector(inputSourcesChanged(_:)),
            name: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately)
        AppUpdates.shared.onSettingsChange = { [weak self] in self?.refreshUpdates() }
        center()
    }

    @objc private func inputSourcesChanged(_ notification: Notification) {
        if isVisible { refreshAfterSystemChange() }
    }

    private func refreshAfterSystemChange() {
        refreshInputStatus()
        inputRefresh?.cancel()
        guard isVisible else { return }
        // An input-source notification can precede publication of the list.
        // Only retry for a short period, and stop when the window closes.
        inputRefresh = Task { @MainActor [weak self] in
            for delay in [100, 300, 800, 1800, 3500] {
                do { try await Task.sleep(for: .milliseconds(delay)) }
                catch { return }
                guard let self, self.isVisible else { return }
                self.refreshInputStatus()
            }
        }
    }

    private func refreshInputStatus() {
        let status = inputSources.status
        inputSettings.isEnabled = !addingInput
        let help: String
        if addingInput && status != .added {
            inputStatus.stringValue = L10n.text("입력 소스에 추가 중…")
            help = inputStatus.stringValue
        } else {
            switch status {
            case .added: inputStatus.stringValue = L10n.text("입력 소스에 추가됨")
            case .notAdded: inputStatus.stringValue = L10n.text("입력 소스에 추가 안 됨")
            case .unknown: inputStatus.stringValue = L10n.text("입력 소스 상태 확인 불가")
            }
            help = status == .notAdded ? L10n.text("TeXwing IME를 입력 소스에 추가합니다.")
                                        : L10n.text("시스템 설정 → 키보드 → 텍스트 입력 → 편집")
        }
        inputSettings.toolTip = help
        inputSettings.setAccessibilityHelp(help)
    }

    override func becomeKey() {
        super.becomeKey()
        refreshAfterSystemChange()
    }

    private static func openSettings(for destination: InputSettingsDestination) -> Bool {
        let workspace = NSWorkspace.shared
        if destination == .folder {
            let folder = MacKeyboardSources.folder
            return workspace.selectFile(folder.path, inFileViewerRootedAtPath: "")
                || workspace.open(folder.deletingLastPathComponent())
        }
        let pane = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        return workspace.open(URL(string: pane + "?InputSources")!) || workspace.open(URL(string: pane)!)
    }

    @objc private func showInputSettings() {
        guard !addingInput else { return }
        if isRecording { cancelRecording() }
        guard inputSources.status == .notAdded else {
            refreshInputStatus()
            openKeyboardSettings()
            return
        }

        addingInput = true
        refreshInputStatus()
        Task { @MainActor in
            var failure: InputSourceError?
            do { try await inputSources.add() }
            catch { failure = error as? InputSourceError ?? .installation }
            addingInput = false
            refreshAfterSystemChange()
            // A late approval is picked up by the system list observer.
            // A timeout or declined request must not open another dialog.
            guard let failure, failure != .change, inputSources.status != .added else { return }
            let folder = failure == .folderAccess
            let alert = NSAlert()
            alert.messageText = failure.localizedDescription
            alert.informativeText = folder ? "~/Library/Input Methods" : L10n.text("시스템 설정 → 키보드 → 텍스트 입력 → 편집")
            alert.addButton(withTitle:L10n.text(folder ? "Finder에서 보기" : "키보드 설정 열기"))
            alert.addButton(withTitle:L10n.text("취소")).keyEquivalent = "\u{1b}"
            guard showInputAlert(alert) == .alertFirstButtonReturn else { return }
            if folder, openInputSettings(.folder) { return }
            openKeyboardSettings()
        }
    }

    private func openKeyboardSettings() {
        if !openInputSettings(.keyboard) {
            let alert = NSAlert()
            alert.messageText = L10n.text("시스템 설정 → 키보드 → 텍스트 입력 → 편집")
            alert.addButton(withTitle:L10n.text("확인"))
            _ = showInputAlert(alert)
        }
    }

    private func refreshUpdates() {
        let updates = AppUpdates.shared
        automaticUpdates.isEnabled = updates.configured
        automaticUpdates.state = updates.automatic ? .on : .off
        checkNow.isEnabled = updates.canCheck
        checkNow.title = updates.pendingVersion == nil ? L10n.text("지금 확인…") : L10n.text("업데이트 보기…")
        if !updates.configured { updateDetail.stringValue = L10n.text("배포용 빌드에서 사용할 수 있습니다.") }
        else if let version = updates.pendingVersion { updateDetail.stringValue = L10n.format("새 버전 %@ 사용 가능", version) }
        else { updateDetail.stringValue = updates.automatic ? L10n.text("매일 확인하고 종료 시 설치합니다.") : L10n.text("직접 확인할 때만 업데이트합니다.") }
    }
    @objc private func changeAutomaticUpdates() {
        if isRecording { cancelRecording() }
        AppUpdates.shared.automatic = automaticUpdates.state == .on
    }
    @objc private func checkUpdates() {
        if isRecording { cancelRecording() }
        AppUpdates.shared.check(checkNow)
    }

    func prepareForDisplay() {
        cancelRecording()
        refreshUpdates()
        refreshInputStatus()
        mathLetters.state = MathEngine.usesMathLetters ? .on : .off
        operatorSpacing.state = MathEngine.usesOperatorSpacing ? .on : .off
    }

    func present() {
        prepareForDisplay()
        makeKeyAndOrderFront(nil)
    }

    @objc private func changeMathLetters() {
        if isRecording { cancelRecording() }
        MathEngine.usesMathLetters = mathLetters.state == .on
    }

    @objc private func changeOperatorSpacing() {
        if isRecording { cancelRecording() }
        MathEngine.usesOperatorSpacing = operatorSpacing.state == .on
    }

    func cancelRecording() {
        isRecording = false
        recorder.title = owner?.current?.label ?? L10n.text("단축키 지정")
        recorder.bezelColor = nil
        recorder.setAccessibilityValue(recorder.title)
        reset.isEnabled = owner?.current != .standard
        if owner?.current == nil {
            warn(L10n.text("단축키를 등록할 수 없습니다. 다른 조합을 지정하세요."))
        } else {
            message.textColor = .secondaryLabelColor
            message.stringValue = L10n.text("단축키를 클릭한 다음 원하는 키 조합을 누르세요.")
        }
    }

    @objc private func record() {
        if isRecording { cancelRecording(); return }
        isRecording = true
        recorder.bezelColor = .controlAccentColor
        recorder.title = L10n.text("키 조합 입력…")
        recorder.setAccessibilityValue(recorder.title)
        message.textColor = .secondaryLabelColor
        message.stringValue = L10n.text("⌘, ⌥, ⌃ 중 하나 이상과 다른 키를 누르세요. Esc로 취소합니다.")
    }

    private func warn(_ message: String) {
        self.message.textColor = .systemRed
        self.message.stringValue = message
    }

    private func apply(_ binding:ShortcutKey) {
        if owner?.change(to:binding) == true { cancelRecording() }
        else { warn(L10n.format("%@ 조합을 사용할 수 없습니다. 다른 단축키를 지정하세요.", binding.label)) }
    }
    @objc private func restoreDefault() {
        cancelRecording()
        apply(.standard)
    }
    @objc private func finish() {
        cancelRecording()
        performClose(nil)
    }
    override func resignKey() {
        super.resignKey()
        if isRecording { cancelRecording() }
    }
    private func capture(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        if event.type == .flagsChanged {
            let modifiers = ShortcutKey.symbols(event.modifierFlags)
            recorder.title = modifiers.isEmpty ? L10n.text("키 조합 입력…") : modifiers + "…"
            return true
        }
        guard event.type == .keyDown else { return false }
        if event.isARepeat { return true }
        if event.keyCode == kVK_Escape { cancelRecording(); return true }
        guard let key = ShortcutKey(code:event.keyCode,flags:event.modifierFlags) else {
            warn(L10n.text("⌘, ⌥, ⌃ 중 하나 이상을 함께 누르거나 기능 키를 사용하세요."))
            return true
        }
        apply(key)
        return true
    }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        capture(event) || super.performKeyEquivalent(with:event)
    }
    override func sendEvent(_ event:NSEvent) {
        if capture(event) { return }
        if event.type == .keyDown {
            if event.keyCode == kVK_Escape ||
                (event.keyCode == kVK_ANSI_W && event.modifierFlags.intersection(ShortcutKey.mask) == .command) {
                finish()
                return
            }
        }
        super.sendEvent(event)
    }
}

