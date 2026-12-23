import InputMethodKit

@MainActor
@objc(TeXwingInputController)
final class TeXwingInputController: IMKInputController {
    private let composition = InputComposition { MathEngine.forInputMethod() }
    var presenter = CandidatePresenter.shared

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        presenter.activate(self)
    }

    func selectCandidate(at index: Int, client target: IMKTextInput) {
        guard presenter.visible(to: self),
              composition.choices?.hints.indices.contains(index) == true else { return }
        _ = apply(composition.acceptChoice(at: index), to: target)
    }

    private func apply(_ edit: InputComposition.Edit, to client: IMKTextInput?) -> Bool {
        if composition.choices == nil { presenter.dismiss(self) }
        if let committed = edit.commit {
            client?.insertText(committed, replacementRange: replacementRange())
        }
        if let marked = edit.mark {
            client?.setMarkedText(marked,
                                  selectionRange: NSRange(location: marked.utf16.count, length: 0),
                                  replacementRange: replacementRange())
        }
        if let client, let choices = composition.choices {
            presenter.update(self, client: client, choices: choices, markedTextChanged: edit.mark != nil)
        }
        return edit.handled
    }

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        let text = string ?? ""
        guard let target = sender as? IMKTextInput else { return false }
        if composition.original.isEmpty {
            // Query the remote client only at a trigger, never per English keystroke.
            guard InputComposition.isTrigger(text), target.bundleIdentifier() != "app.texwing.mac" else { return false }
        }
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(bitPattern: flags))
        presenter.activate(self)
        let edit = composition.input(text, key: keyCode, flags: modifiers, canChoose: presenter.visible(to: self))
        return apply(edit, to: target)
    }

    override func commitComposition(_ sender: Any!) {
        presenter.dismiss(self)
        guard !composition.original.isEmpty else { return }
        _ = apply(composition.finish(), to: sender as? IMKTextInput ?? client())
    }

    override func cancelComposition() {
        presenter.dismiss(self)
        guard !composition.original.isEmpty else { return }
        _ = apply(composition.finish(literal: true), to: client())
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        super.deactivateServer(sender)
    }

    override func inputControllerWillClose() {
        presenter.dismiss(self)
        // The remote client may already be gone. Never send text to a closed connection.
        _ = composition.finish()
        super.inputControllerWillClose()
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: composition.original)
    }

    override func composedString(_ sender: Any!) -> Any! { composition.marked }
}

#if !TEST_INPUT_METHOD
@main
struct TeXwingInputMethod {
    @MainActor static func main() {
        let app = NSApplication.shared
        guard let name = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String,
              let id = Bundle.main.bundleIdentifier,
              let server = IMKServer(name: name, bundleIdentifier: id) else { exit(1) }
        withExtendedLifetime(server) { app.run() }
    }
}
#endif
