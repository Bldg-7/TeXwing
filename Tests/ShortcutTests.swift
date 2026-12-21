import AppKit
import Carbon.HIToolbox

@main struct ShortcutTests {
    static func main() {
        let suite = "app.texwing.shortcuts.tests." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }

        let oldLabels = ["⌥Space", "⌃⌥Space", "⌥⇧Space", "⌃⇧Space", "⌃⌥⌘Space"]
        for (index, label) in oldLabels.enumerated() {
            store.removeObject(forKey:"globalShortcut")
            store.set(index, forKey:"shortcut")
            let key = ShortcutKey.saved(in:store)!
            precondition(key.label == label)
            key.save(in:store)
            precondition(store.object(forKey:"shortcut") == nil)
            precondition(ShortcutKey.saved(in:store) == key)
        }

        func key(_ code:Int, _ flags:NSEvent.ModifierFlags) -> ShortcutKey? {
            ShortcutKey(code:UInt16(code), flags:flags)
        }
        precondition(key(kVK_Space,.option) == .standard)
        precondition(key(kVK_ANSI_A,[]) == nil)
        precondition(key(kVK_ANSI_A,.shift) == nil)
        precondition(key(kVK_Escape,.command) == nil)
        precondition(key(kVK_ANSI_C,.command)?.conflictsWithEditor == true)
        precondition(key(kVK_ANSI_I,.command)?.conflictsWithEditor == false)
        precondition(key(kVK_ANSI_Z,[.shift,.command])?.conflictsWithEditor == true)
        precondition(key(kVK_ANSI_C,[.shift,.command])?.conflictsWithEditor == false)
        precondition(key(kVK_ANSI_Backslash,[.control,.option])?.label == "⌃⌥\\")
        precondition(key(kVK_ANSI_Period,.control)?.label == "⌃.")
        precondition(key(kVK_F20,.function)?.label == "F20")
        precondition(key(kVK_RightArrow,[.control,.function,.numericPad])?.label == "⌃→")
        let user = key(kVK_ANSI_K,[.command,.capsLock,.option,.shift,.control])!
        precondition(user.label == "⌃⌥⇧⌘K")
        precondition(user.carbonFlags == UInt32(controlKey|optionKey|shiftKey|cmdKey))
        user.save(in:store)
        precondition(ShortcutKey.saved(in:store) == user)
        ShortcutKey.standard.save(in:store)
        precondition(ShortcutKey.saved(in:store) == .standard)
        store.set(["code":-1, "flags":0], forKey:"globalShortcut")
        precondition(ShortcutKey.saved(in:store) == nil)
        print("Shortcut migration, key labels, modifier filtering, persistence and reset passed.")
    }
}
