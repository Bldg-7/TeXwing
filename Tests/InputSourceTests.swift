import AppKit

private let listKey = "AppleEnabledThirdPartyInputSources"
private let parentEntry = ["InputSourceKind": "Keyboard Input Method", "Bundle ID": KeyboardID.method]
private let modeEntry = ["InputSourceKind": "Input Mode", "Bundle ID": KeyboardID.method,
                         "Input Mode": "com.apple.inputmethod.Roman"]

// No test installs a helper or modifies the user's input sources.
@MainActor private final class TestKeyboards: KeyboardSources {
    var status = InputSourceStatus.notAdded
    var methodEnabled = false
    var installs = 0
    var error: InputSourceError?
    var requests = [String]()
    var missingSource: String?
    var enableImmediately = false

    func install() throws {
        installs += 1
        if let error { throw error }
    }

    func enable(_ id: String) throws {
        precondition(installs > 0)
        precondition(id == KeyboardID.method || (id == KeyboardID.roman && methodEnabled))
        requests.append(id)
        if id == missingSource { throw InputSourceError.registration }
        if enableImmediately { status = .added }
    }
}

@main struct InputSourceTests {
    typealias ID = KeyboardID

    @MainActor static func main() async throws {
        try await checkAutomaticAddition()
        try await checkDelayedAddition()
        try await checkDeclinedAddition()
        checkFallbackStatus()
        checkThirdPartyList()
        checkLiveListChanges()
        try checkPublishedListChanges()
        precondition(MacKeyboardSources.isPermissionError(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))
        precondition(MacKeyboardSources.isPermissionError(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))))
        precondition(!MacKeyboardSources.isPermissionError(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError)))
        try checkEmbeddedHelper(URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Automatic input source addition, delayed approval, duplicate prevention, failure handling, list snapshots and helper copy passed.")
    }

    @MainActor private static func checkAutomaticAddition() async throws {
        let os = TestKeyboards()
        let manager = InputSourceManager(system: os, waitForChange: { _ in false })
        precondition(manager.status == .notAdded && os.installs == 0)
        for status in [InputSourceStatus.added, .unknown] {
            os.status = status
            try await manager.add()
            precondition(manager.status == status && os.installs == 0 && os.requests.isEmpty)
        }
        os.status = .notAdded
        for error in [InputSourceError.folderAccess, .installation, .registration] {
            os.error = error
            do {
                try await manager.add()
                preconditionFailure("Unexpected success")
            } catch let failure as InputSourceError {
                precondition(failure == error && manager.status == .notAdded)
            }
            precondition(os.requests.isEmpty)
        }

        // A single request can enable both the parent and its Roman mode.
        os.error = nil
        os.enableImmediately = true
        let prior = os.installs
        try await manager.add()
        try await manager.add()
        precondition(manager.status == .added && os.installs == prior + 1)
        precondition(os.requests == [ID.method])

        // External removal followed by a parent-only registration.
        os.status = .notAdded
        os.methodEnabled = true
        precondition(manager.status == .notAdded)
        try await manager.add()
        precondition(manager.status == .added && os.installs == prior + 2)
        precondition(os.requests == [ID.method, ID.roman])
    }

    @MainActor private static func checkDelayedAddition() async throws {
        for together in [true, false] {
            let os = TestKeyboards()
            weak var pending: InputSourceManager?
            var checkedDuplicate = false
            let manager = InputSourceManager(system: os, waitForChange: { attempt in
                guard attempt < 5 else { return false }
                if !checkedDuplicate {
                    checkedDuplicate = true
                    do { try await pending?.add() }
                    catch { preconditionFailure("Reentrant add should be ignored") }
                    precondition(os.installs == 1 && os.requests == [ID.method])
                }
                if attempt >= 1 {
                    if together || os.requests.last == ID.roman { os.status = .added }
                    else { os.methodEnabled = true }
                }
                return true
            })
            pending = manager
            try await manager.add()
            precondition(checkedDuplicate && manager.status == .added && os.installs == 1)
            precondition(os.requests == (together ? [ID.method] : [ID.method, ID.roman]))
        }
    }

    @MainActor private static func checkDeclinedAddition() async throws {
        for partial in [false, true] {
            let missing = TestKeyboards()
            missing.methodEnabled = partial
            missing.missingSource = partial ? ID.roman : ID.method
            let unavailable = InputSourceManager(system: missing, waitForChange: { _ in
                preconditionFailure("Cannot wait for consent if the source isn't registered")
            })
            do {
                try await unavailable.add()
                preconditionFailure("A missing input source must fail registration")
            } catch let failure as InputSourceError {
                precondition(failure == .registration && unavailable.status == .notAdded)
            }
            let os = TestKeyboards()
            os.methodEnabled = partial
            let manager = InputSourceManager(system: os, waitForChange: { $0 < 2 })
            do {
                try await manager.add()
                preconditionFailure("A return code cannot confirm list membership")
            } catch let failure as InputSourceError {
                precondition(failure == .change && manager.status == .notAdded)
            }
            // A late external approval must neither trigger another request
            // nor be hidden by the previous timeout.
            os.status = .added
            try await manager.add()
            precondition(manager.status == .added && os.installs == 1)
            precondition(os.requests == [partial ? ID.roman : ID.method])
        }
    }

    @MainActor private static func checkFallbackStatus() {
        precondition(MacKeyboardSources.fallbackStatus(enabledIDs: []) == .notAdded)
        precondition(MacKeyboardSources.fallbackStatus(enabledIDs: nil) == .unknown)
        precondition(MacKeyboardSources.fallbackStatus(enabledIDs: [ID.roman]) == .unknown)
        precondition(MacKeyboardSources.fallbackStatus(enabledIDs: [ID.method, ID.roman]) == .added)
    }

    @MainActor private static func checkThirdPartyList() {
        let key = listKey
        let parent = parentEntry
        let roman = "com.apple.inputmethod.Roman"
        func mode(_ name: String, bundle: String = ID.method) -> [String: String] {
            ["InputSourceKind": "Input Mode", "Input Mode": name, "Bundle ID": bundle]
        }
        let foreign = "com.apple.inputmethod.Kotoeri.KanaTyping"
        let otherParent = ["InputSourceKind": "Keyboard Input Method", "Bundle ID": foreign]
        let wrongKind = ["InputSourceKind": "Keyboard Layout", "Bundle ID": ID.method, "Input Mode": roman]
        let missing: [[String: Any]?] = [
            nil, [:], [key: "not an array"], ["AppleInputSourceHistory": [mode(roman), parent]]
        ]
        for domain in missing { precondition(TeXwingMembership(domain: domain) == nil) }
        let absent = [[], [mode(roman)], [otherParent, mode(roman)], [otherParent, mode(roman, bundle: foreign)]]
        for entries in absent { precondition(TeXwingMembership(domain: [key: entries]) == .absent) }
        let partial = [[parent], [parent, wrongKind], [parent, mode("Other")], [parent, mode(roman, bundle: foreign)]]
        for entries in partial { precondition(TeXwingMembership(domain: [key: entries]) == .methodOnly) }
        precondition(TeXwingMembership(domain: [key: [parent, ["Input Mode": 1]] as [Any]]) == .methodOnly)
        precondition(TeXwingMembership(domain: [key: [mode(roman), parent]]) == .enabled)
        precondition(TeXwingMembership(domain: [key: [otherParent, parent, mode(ID.roman)]]) == .enabled)
    }

    private static func checkLiveListChanges() {
        // A failed commit can leave the requesting process alone reporting ON.
        var unconfirmed = InputSourceSnapshot()
        precondition(unconfirmed.read(live: .absent, file: .absent) == .absent)
        unconfirmed.rejectUncommitted(.enabled)
        for _ in 0..<3 {
            precondition(unconfirmed.read(live: .enabled, file: .absent) == .absent)
        }
        precondition(unconfirmed.read(live: .enabled, file: nil) == .absent)
        precondition(unconfirmed.read(live: .enabled, file: .enabled) == .enabled)
        precondition(unconfirmed.read(live: .absent, file: .enabled) == .absent)

        // The exact-domain preference can change before its file is flushed.
        var list = InputSourceSnapshot()
        precondition(list.read(live: .absent, file: .absent) == .absent)
        for _ in 0..<3 {
            precondition(list.read(live: .enabled, file: .absent) == .enabled)
        }
        precondition(list.read(live: .absent, file: .absent) == .absent)
        precondition(list.read(live: .enabled, file: .enabled) == .enabled)
        precondition(list.read(live: .absent, file: .enabled) == .absent)
        precondition(list.read(live: .absent, file: .absent) == .absent)
        // A process with a stale preferences cache must pick up a new file.
        precondition(list.read(live: .absent, file: .enabled) == .enabled)
        precondition(list.read(live: .absent, file: .enabled) == .enabled)
        precondition(list.read(live: nil, file: .enabled) == .enabled)
        precondition(list.read(live: nil, file: nil) == nil)
    }

    @MainActor private static func checkPublishedListChanges() throws {
        // Keep the same reader and URL across delayed approval and manual removal.
        // Only the test fixture is replaced, never the user's system domain.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".plist")
        defer { try? FileManager.default.removeItem(at: url) }
        func publish(_ entries: [[String: String]]) throws {
            let bytes = try PropertyListSerialization.data(
                fromPropertyList: [listKey: entries], format: .binary, options: 0)
            try bytes.write(to: url, options: .atomic)
        }
        precondition(MacKeyboardSources.membership(at: url) == nil)
        try publish([])
        precondition(MacKeyboardSources.membership(at: url) == .absent)
        try publish([modeEntry, parentEntry])
        precondition(MacKeyboardSources.membership(at: url) == .enabled)
        try publish([])
        precondition(MacKeyboardSources.membership(at: url) == .absent)
        try Data([0xff]).write(to: url, options: .atomic)
        precondition(MacKeyboardSources.membership(at: url) == nil)
    }

    @MainActor private static func checkEmbeddedHelper(_ app: URL) throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: folder) }
        let (copy, installed) = try MacKeyboardSources.copyHelper(from: app, into: folder)
        precondition(installed)
        let info = Bundle(url: copy)!.infoDictionary!
        precondition(info["TISInputSourceID"] as? String == ID.method)
        precondition(info["LSUIElement"] as? Bool == true && info["LSBackgroundOnly"] as? Bool != true)
        let nameKeys = ["CFBundleName", "CFBundleDisplayName"]
        for key in nameKeys {
            precondition(info[key] as? String == "TeXwing IME", key)
        }
        // Check each installed table directly so a fallback cannot mask a missing name.
        for lang in ["ko", "en", "ja", "zh-Hans", "zh-Hant"] {
            let url = copy.appendingPathComponent("Contents/Resources/\(lang).lproj/InfoPlist.strings")
            let data = try Data(contentsOf: url)
            let names = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
            // A missing localized display name falls back to a duplicate subtitle.
            precondition(names["CFBundleDisplayName"] == "", "\(lang) input source subtitle")
            for key in ["CFBundleName", "com.apple.inputmethod.Roman", ID.method, ID.roman] {
                precondition(names[key] == "TeXwing IME", "\(lang) \(key)")
            }
        }
        let modes = info["ComponentInputModeDict"] as! [String: Any]
        let all = modes["tsInputModeListKey"] as! [String: [String: Any]]
        let roman = all["com.apple.inputmethod.Roman"]!
        // Input sources are tinted with an alpha mask. An opaque app icon
        // loses all of its lettering in the system input menu.
        let icon = info["tsInputMethodIconFileKey"] as! String
        precondition(icon != info["CFBundleIconFile"] as? String)
        precondition(info["TISIconIsTemplate"] as? Bool == true)
        precondition(roman["tsInputModeMenuIconFileKey"] as? String == icon)
        precondition(roman["tsInputModePaletteIconFileKey"] as? String == icon)
        for entry in [info, roman] {
            precondition((entry["TISIconLabels"] as? [String: String])?["Primary"] == "𝑓")
        }
        let image = NSImage(contentsOf: copy.appendingPathComponent("Contents/Resources/" + icon))!
        let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        precondition(Set(reps.map(\.pixelsHigh)) == [16, 32])
        for rep in reps {
            let alpha = { (x: Int, y: Int) in rep.colorAt(x: x, y: y)!.alphaComponent }
            let mid = rep.pixelsHigh / 2
            precondition(alpha(0, 0) < 0.1 && alpha(mid / 2, mid) > 0.9)
            // The f's stem cuts through the center of the keycap at both scales.
            let center = rep.pixelsWide / 2
            precondition((center-1...center+1).contains { alpha($0, mid) < 0.2 })
        }
        precondition(roman["TISInputSourceID"] as? String == ID.roman)
        precondition(roman["TISIntendedLanguage"] as? String == "en" && roman["tsInputModeScriptKey"] as? String == "smRoman")
        precondition(fm.contentsEqual(atPath: copy.path, andPath: app.path))
        let same = try MacKeyboardSources.copyHelper(from: app, into: folder)
        precondition(!same.changed)
        let obsolete = copy.appendingPathComponent("old-file")
        try Data().write(to: obsolete)
        let updated = try MacKeyboardSources.copyHelper(from: app, into: folder)
        precondition(updated.changed)
        precondition(!fm.fileExists(atPath: obsolete.path))
        let unrelated = folder.appendingPathComponent("Unrelated/TeXwingInput.app")
        try fm.createDirectory(at: unrelated, withIntermediateDirectories: true)
        do {
            _ = try MacKeyboardSources.copyHelper(from: app, into: unrelated.deletingLastPathComponent())
            preconditionFailure("Unexpected overwrite")
        } catch InputSourceError.installation {}
        precondition(!fm.fileExists(atPath: unrelated.appendingPathComponent("Contents").path))
    }
}
