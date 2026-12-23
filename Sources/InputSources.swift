import Carbon.HIToolbox
import AppKit

enum KeyboardID {
    static let method = "app.texwing.inputmethod.TeXwing"
    static let roman = method + ".Roman"
}

enum InputSourceStatus: Equatable {
    case added, notAdded, unknown
}

enum InputSourceError: LocalizedError {
    case installation, folderAccess, registration, change

    var errorDescription: String? {
        switch self {
        case .folderAccess: return L10n.text("입력기 폴더에 쓸 수 없습니다.")
        case .installation: return L10n.text("입력기를 설치하지 못했습니다.")
        case .registration: return L10n.text("입력기를 등록하지 못했습니다.")
        case .change: return L10n.text("입력 소스에 추가 안 됨")
        }
    }
}

/// One snapshot of the third-party input sources shown in System Settings.
/// A missing list is distinct from a valid, empty list.
enum TeXwingMembership: Equatable {
    case absent, methodOnly, enabled
    static let key = "AppleEnabledThirdPartyInputSources"

    init?(domain: [String: Any]?) {
        guard let entries = domain?[Self.key] as? [[String: Any]] else { return nil }
        var method = false
        var roman = false
        for entry in entries {
            guard entry["Bundle ID"] as? String == KeyboardID.method else { continue }
            switch entry["InputSourceKind"] as? String {
            case "Keyboard Input Method": method = true
            case "Input Mode":
                // ComponentInputModeDict uses a different key from the TIS ID.
                if let mode = entry["Input Mode"] as? String,
                   mode == "com.apple.inputmethod.Roman" || mode == KeyboardID.roman { roman = true }
            default: continue
            }
        }
        if !method { self = .absent }
        else { self = roman ? .enabled : .methodOnly }
    }
}

@MainActor protocol KeyboardSources {
    var status: InputSourceStatus { get }
    var methodEnabled: Bool { get }
    func install() throws
    func enable(_ id: String) throws
}

@MainActor final class InputSourceManager {
    static let shared = InputSourceManager(system: MacKeyboardSources())
    private let system: any KeyboardSources
    private var adding = false
    private let waitForChange: @MainActor (Int) async -> Bool

    init(system: any KeyboardSources, waitForChange: (@MainActor (Int) async -> Bool)? = nil) {
        self.system = system
        var deadline = 60
        self.waitForChange = waitForChange ?? { attempt in
            if attempt == 0 { deadline = 60 }
            let inSettings = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences"
            // Leave time for publication when consent returns focus to the app.
            if inSettings { deadline = min(1800, max(deadline, attempt + 20)) }
            guard attempt < deadline else { return false }
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { return false }
            return true
        }
    }

    var status: InputSourceStatus { system.status }

    // macOS can show consent asynchronously, even after an error return.
    // Send each request once and confirm it against the input-source list.
    private func request(_ id: String, confirmed: () -> Bool) async throws {
        if confirmed() { return }
        try system.enable(id)
        var attempt = 0
        while !confirmed() {
            guard await waitForChange(attempt) else { throw InputSourceError.change }
            attempt += 1
        }
    }

    func add() async throws {
        guard !adding, status == .notAdded else { return }
        adding = true
        defer { adding = false }
        try system.install()
        try await request(KeyboardID.method) { system.methodEnabled || status == .added }
        // A single consent often activates the mode along with its parent.
        try await request(KeyboardID.roman) { status == .added }
    }
}

// The preferences service normally publishes the new list before the plist
// is flushed. If the process retained a stale value, accept a later change
// in the file. An unchanged, lagging file must never undo a live transition.
struct InputSourceSnapshot {
    private var previousLive: TeXwingMembership?
    private var previousFile: TeXwingMembership?
    private var resolved: TeXwingMembership?
    private var uncommitted: TeXwingMembership?

    mutating func rejectUncommitted(_ value: TeXwingMembership?) {
        uncommitted = value
    }

    mutating func read(live: TeXwingMembership?, file: TeXwingMembership?) -> TeXwingMembership? {
        if let uncommitted, live == uncommitted && file != uncommitted {
            return file ?? resolved
        }
        uncommitted = nil
        if let live, live != previousLive || live == file {
            resolved = live
        } else if let file, live == nil || (previousFile != nil && file != previousFile) {
            resolved = file
        } else if live == nil {
            resolved = nil
        }
        previousLive = live
        if let file { previousFile = file }
        return resolved
    }
}

@MainActor final class MacKeyboardSources: KeyboardSources {
    private var snapshot = InputSourceSnapshot()

    private func sourceIDs(includeDisabled: Bool) -> Set<String>? {
        let filter = [kTISPropertyBundleID as String: KeyboardID.method] as CFDictionary
        guard let matches = TISCreateInputSourceList(filter, includeDisabled)?.takeRetainedValue()
                as? [TISInputSource] else { return nil }
        return Set(matches.compactMap { source in
            guard let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(value).takeUnretainedValue() as? String
        })
    }

    // Before the first third-party keyboard is installed there may be no
    // domain at all. TIS can remember a Roman mode after its parent is gone.
    static func fallbackStatus(enabledIDs: Set<String>?) -> InputSourceStatus {
        guard let ids = enabledIDs else { return .unknown }
        if ids.isEmpty { return .notAdded }
        if ids.contains(KeyboardID.method), ids.contains(KeyboardID.roman) { return .added }
        return .unknown
    }

    static func membership(at url: URL) -> TeXwingMembership? {
        guard let data = try? Data(contentsOf: url, options: .uncached),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any] else { return nil }
        return TeXwingMembership(domain: plist)
    }

    private func liveValue() -> CFPropertyList? {
        CFPreferencesCopyValue(TeXwingMembership.key as CFString, "com.apple.inputsources" as CFString,
                               kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private var membership: TeXwingMembership? {
        let key = TeXwingMembership.key
        let value = liveValue()
        let live = TeXwingMembership(domain: value.map { [key: $0] })
        let file = URL.libraryDirectory.appendingPathComponent("Preferences/com.apple.inputsources.plist")
        if let result = snapshot.read(live: live, file: Self.membership(at: file)) { return result }
        guard value == nil, let ids = sourceIDs(includeDisabled: false) else { return nil }
        if ids.contains(KeyboardID.method), !ids.contains(KeyboardID.roman) { return .methodOnly }
        switch Self.fallbackStatus(enabledIDs: ids) {
        case .added: return .enabled
        case .notAdded: return .absent
        case .unknown: return nil
        }
    }

    var methodEnabled: Bool {
        guard let membership else { return false }
        return membership != .absent
    }

    var status: InputSourceStatus {
        switch membership {
        case .enabled: return .added
        case .absent, .methodOnly: return .notAdded
        case nil: return .unknown
        }
    }

    func enable(_ id: String) throws {
        guard id == KeyboardID.method || id == KeyboardID.roman else { throw InputSourceError.registration }
        let filter = [kTISPropertyBundleID as String: KeyboardID.method,
                      kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let matches = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = matches.first else { throw InputSourceError.registration }
        _ = TISEnableInputSource(source)
        // A local preference update alone is not proof of a system change.
        if !CFPreferencesSynchronize("com.apple.inputsources" as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
            snapshot.rejectUncommitted(TeXwingMembership(domain: liveValue().map { [TeXwingMembership.key: $0] }))
        }
    }

    static let folder = URL.libraryDirectory.appendingPathComponent("Input Methods", isDirectory: true)

    static func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain,
           [NSFileWriteNoPermissionError, NSFileReadNoPermissionError, NSFileWriteVolumeReadOnlyError].contains(error.code) {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM), Int(EROFS)].contains(error.code) {
            return true
        }
        if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError { return isPermissionError(cause) }
        return false
    }

    func install() throws {
        let embedded = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/TeXwingInput.app")
        let installed: (url: URL, changed: Bool)
        do { installed = try Self.copyHelper(from: embedded, into: Self.folder) }
        catch {
            if Self.isPermissionError(error as NSError) { throw InputSourceError.folderAccess }
            throw InputSourceError.installation
        }
        if !installed.changed, let ids = sourceIDs(includeDisabled: true),
           ids.contains(KeyboardID.method), ids.contains(KeyboardID.roman) { return }
        guard TISRegisterInputSource(installed.url as CFURL) == noErr else {
            throw InputSourceError.registration
        }
    }

    /// Never overwrite an unrelated application or modify a live bundle in place.
    static func copyHelper(from embedded: URL, into directory: URL) throws -> (url: URL, changed: Bool) {
        let fm = FileManager.default
        let target = directory.appendingPathComponent("TeXwingInput.app", isDirectory: true)
        func isHelper(_ url: URL) -> Bool {
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let bundle = Bundle(url: url), bundle.bundleIdentifier == KeyboardID.method,
                  bundle.executableURL?.lastPathComponent == "TeXwingInput",
                  let executable = bundle.executableURL else { return false }
            return fm.isExecutableFile(atPath: executable.path)
        }
        guard isHelper(embedded) else { throw InputSourceError.installation }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let exists = fm.fileExists(atPath: target.path)
        if exists {
            guard isHelper(target) else { throw InputSourceError.installation }
            if fm.contentsEqual(atPath: embedded.path, andPath: target.path) { return (target, false) }
        }
        let stage = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                               appropriateFor: directory, create: true)
        defer { try? fm.removeItem(at: stage) }
        let copy = stage.appendingPathComponent(target.lastPathComponent)
        try fm.copyItem(at: embedded, to: copy)
        if exists { _ = try fm.replaceItemAt(target, withItemAt: copy) }
        else { try fm.moveItem(at: copy, to: target) }
        return (target, true)
    }
}
