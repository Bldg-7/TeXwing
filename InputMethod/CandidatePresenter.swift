import InputMethodKit

@MainActor
protocol CandidateDisplaying: AnyObject {
    var isVisible: Bool { get }
    var onSelect: ((Int) -> Void)? { get set }
    func prepare(hints: [SymbolHint], selected: Int) -> NSSize
    func present(at origin: NSPoint, level: CGWindowLevel)
    func hide()
}

extension CandidatePanel: CandidateDisplaying {}

/// One surface for the lifetime of the server. Never register a temporary
/// IMKCandidates object with IMKServer: it can still query it after deactivation.
@MainActor
final class CandidatePresenter {
    static let shared = CandidatePresenter(makePanel: { CandidatePanel() }, placement: CandidatePlacement.origin(for:size:))

    private let makePanel: () -> CandidateDisplaying
    private let placement: (IMKTextInput, NSSize) -> NSPoint?
    private let currentClient: @MainActor (TeXwingInputController) -> IMKTextInput?
    private var panel: CandidateDisplaying?
    private weak var owner: TeXwingInputController?
    private var revision: UInt = 0
    private var pendingHide: UInt?

    init(makePanel: @escaping () -> CandidateDisplaying,
         placement: @escaping (IMKTextInput, NSSize) -> NSPoint?,
         currentClient: @escaping @MainActor (TeXwingInputController) -> IMKTextInput? = { $0.client() }) {
        self.currentClient = currentClient
        self.makePanel = makePanel
        self.placement = placement
    }

    func visible(to controller: TeXwingInputController) -> Bool {
        owner === controller && pendingHide == nil && panel?.isVisible == true
    }

    func dismiss(_ controller: TeXwingInputController) {
        guard owner === controller else { return }
        revision &+= 1
        pendingHide = nil
        owner = nil
        panel?.onSelect = nil
        panel?.hide()
    }

    // A new session supersedes any old one, including when the old client's
    // deactivate notification arrives out of order.
    func activate(_ controller: TeXwingInputController) {
        if owner !== controller {
            revision &+= 1
            pendingHide = nil
            panel?.onSelect = nil
            panel?.hide()
            owner = controller
        }
    }

    func update(_ controller: TeXwingInputController, client: IMKTextInput,
                choices: InputComposition.Choices, markedTextChanged: Bool) {
        guard owner === controller else { return }
        revision &+= 1
        let ticket = revision
        let surface = panel ?? makePanel()
        panel = surface
        let size = surface.prepare(hints: choices.hints, selected: choices.index)
        surface.onSelect = { [weak self, weak controller] index in
            guard let self, let controller, self.revision == ticket, self.visible(to: controller),
                  let current = self.currentClient(controller), self.revision == ticket else { return }
            controller.selectCandidate(at: index, client: current)
        }
        // Moving the selection only changes row highlighting. It must not
        // discard a valid position when a host is between layout passes.
        if !markedTextChanged && surface.isVisible { return }
        let positioned = position(client, size: size, ticket: ticket)
        guard revision == ticket else { return }
        if !positioned && surface.isVisible && pendingHide == nil {
            // Keep the last frame during the two layout retries. It cannot
            // accept a choice until we confirm the current caret. Further
            // keystrokes must not keep an unresolved frame alive indefinitely.
            pendingHide = ticket
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
                guard let self, self.pendingHide == ticket else { return }
                self.pendingHide = nil
                self.panel?.hide()
            }
        }
        guard markedTextChanged else { return }
        refresh(controller, size: size, ticket: ticket, retry: !positioned)
    }

    private func refresh(_ controller: TeXwingInputController, size: NSSize, ticket: UInt,
                         retry: Bool, delay: Int = 32) {
        // A failed recheck must never erase a valid placement for this key.
        // Allow one more layout pass only if neither query found a caret.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak controller] in
            guard let self, let controller, self.revision == ticket, self.owner === controller else { return }
            if let current = self.currentClient(controller), self.revision == ticket,
               self.position(current, size: size, ticket: ticket) { return }
            if retry && self.revision == ticket {
                self.refresh(controller, size: size, ticket: ticket, retry: false, delay: 64)
            }
        }
    }

    private func position(_ client: IMKTextInput, size: NSSize, ticket: UInt) -> Bool {
        // Calls across the IMK client connection can reenter the input method.
        let origin = placement(client, size)
        guard revision == ticket, let origin else { return false }
        let level = client.windowLevel()
        guard revision == ticket else { return false }
        pendingHide = nil
        panel?.present(at: origin, level: level)
        return true
    }
}
