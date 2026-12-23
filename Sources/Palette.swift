import AppKit

@MainActor final class Palette: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private typealias Metrics = PaletteMetrics
    let panel = PalettePanel(contentRect:.init(x:0,y:0,width:PaletteMetrics.width,height:370),
                             styleMask:[.borderless],backing:.buffered,defer:false)
    let input = NSTextField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let glass = NSGlassEffectView()
    private let root = PaletteContent()
    private let line = Hairline()
    private let resultBox = PaletteContent()
    private let output = label("",mathFont(27))
    private let state = label("",.systemFont(ofSize:13),color:Ink.muted)
    private let section = label("",.systemFont(ofSize:13,weight:.semibold),color:Ink.muted)
    private let count = label("",.systemFont(ofSize:13),color:Ink.muted)
    private let arrow = NSImageView()
    private let wordmark = NSImageView()
    private lazy var copy = PaletteButton(icon:"doc.on.doc",size:16,help:L10n.text("유니코드 복사 (Return)"),target:self,action:#selector(copyPressed))
    private lazy var settings = PaletteButton(icon:"ellipsis.circle",size:19,help:L10n.text("메뉴"),target:self,action:#selector(showMenu))
    private var matches = [SymbolHint]()
    private var span: CommandSpan?
    private var conversion = Conversion("")
    private let copyText: (String) -> Int?
    private var compact = false
    private var menuVisible = false
    private var choosing = false
    private var previous: NSRunningApplication?
    private var selectionObserver: NSObjectProtocol?
    private var currentKey = ""
    private var availableRows = 6
    private var engine: MathEngine { MathEngine.shared }
    private let width = PaletteMetrics.width
    var menuProvider: (() -> NSMenu)?
    var matchesShortcut: ((NSEvent) -> Bool)?
    var onSettings: (() -> Void)?
    private var italic: Bool { MathEngine.usesMathLetters }

    init(logoURL: URL? = Bundle.main.url(forResource:"LaTeX", withExtension:"svg"),
         copyText: @escaping (String) -> Int? = { value in
             let pb = NSPasteboard.general
             pb.clearContents()
             return pb.setString(value, forType:.string) ? pb.changeCount : nil
         }) {
        self.copyText = copyText
        super.init()
        panel.title = "TeXwing"
        panel.titleVisibility = .hidden
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.delegate = self
        panel.onKey = { [weak self] in self?.handle($0) ?? false }
        // A transparent host keeps the window itself from drawing a rectangular
        // background. Glass owns the shape, material and edge highlight.
        let host = NSView(frame: panel.contentView!.bounds)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.cornerCurve = .continuous
        host.layer?.cornerRadius = Metrics.radius
        host.layer?.masksToBounds = true
        panel.contentView = host
        glass.frame = host.bounds
        glass.autoresizingMask = [.width,.height]
        glass.style = .regular
        glass.cornerRadius = Metrics.radius
        host.addSubview(glass)
        root.frame = glass.bounds
        root.autoresizingMask = [.width,.height]
        glass.contentView = root
        root.makeMenu = { [weak self] in self?.menuProvider?() }
        let logo = logoURL.flatMap { NSImage(contentsOf:$0) }
        logo?.isTemplate = true
        wordmark.image = logo
        wordmark.imageScaling = .scaleProportionallyUpOrDown
        // Preserve the dynamic label color when the glass changes appearance.
        wordmark.contentTintColor = .labelColor
        wordmark.setAccessibilityLabel("LaTeX")
        input.isBezeled = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.font = .systemFont(ofSize:Metrics.inputFont,weight:.regular)
        input.placeholderString = wordmark.image == nil ? L10n.text("LaTeX 수식 입력") : L10n.text("수식 입력")
        input.cell?.usesSingleLineMode = true
        input.cell?.isScrollable = true
        input.setAccessibilityLabel(L10n.text("LaTeX 수식"))
        input.delegate = self
        arrow.image = NSImage(systemSymbolName:"arrow.turn.down.right",accessibilityDescription:L10n.text("변환 결과"))
        arrow.contentTintColor = Ink.muted
        arrow.symbolConfiguration = .init(pointSize:16, weight:.medium)
        output.lineBreakMode = .byTruncatingMiddle
        output.setAccessibilityLabel(L10n.text("유니코드 미리보기"))
        count.alignment = .right
        for v:NSView in [wordmark,input,settings,resultBox,line,section,count,scroll,state] { root.addSubview(v) }
        for v:NSView in [arrow,output,copy] { resultBox.addSubview(v) }

        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = Metrics.rowHeight
        table.intercellSpacing = .zero
        table.focusRingType = .none
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        let col = NSTableColumn(identifier:.init("hints"))
        col.width = width-2*Metrics.inset
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(chooseClicked)
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = table
        panel.initialFirstResponder = input
        selectionObserver = NotificationCenter.default.addObserver(forName:NSTextView.didChangeSelectionNotification, object:nil,queue:.main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let editor = note.object as? NSTextView,
                      editor === self.input.currentEditor(), !self.choosing else { return }
                self.refresh()
            }
        }
        refresh(force:true)
    }

    isolated deinit {
        if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
    }

    private func layout(hasText:Bool) {
        let margin = Metrics.margin, inset = Metrics.inset, header = Metrics.header
        let showList = !matches.isEmpty
        let rows = CGFloat(min(availableRows,matches.count)) * Metrics.rowHeight
        let preview: CGFloat = hasText ? 54 : 0
        let noticeY = header + preview
        let hasNotice = !state.stringValue.isEmpty
        let listY = noticeY + (hasNotice ? 28 : 0)
        let listHeader: CGFloat = 40
        let full = listY + (showList ? listHeader + rows + inset : 6)
        var frame = panel.frame
        frame.origin.y = frame.maxY - full
        frame.size = NSSize(width:width,height:full)
        if let screen = panel.screen, panel.isVisible && frame.minY < screen.visibleFrame.minY + 8 {
            frame.origin.y = screen.visibleFrame.minY + 8
        }
        if frame != panel.frame {
            panel.setFrame(frame, display:false)
            panel.invalidateShadow()
        }

        let logo = Metrics.logoSize
        wordmark.frame = NSRect(x:margin-2,y:(header-logo.height)/2,width:logo.width,height:logo.height)
        let inputHeight = ceil(input.intrinsicContentSize.height)
        let start = wordmark.image == nil ? margin-2 : Metrics.inputStart-2
        input.frame = NSRect(x:start,y:round((header-inputHeight)/2),width:width-start-56,height:inputHeight)
        settings.frame = NSRect(x:width-44,y:(header-30)/2,width:30,height:30)
        line.frame = NSRect(x:margin,y:header,width:width-2*margin,height:1/panel.backingScaleFactor)

        resultBox.isHidden = !hasText
        resultBox.frame = NSRect(x:0,y:header,width:width,height:preview)
        if hasText {
            arrow.frame = NSRect(x:wordmark.frame.midX-13,y:(preview-24)/2,width:26,height:24)
            let h = ceil(output.intrinsicContentSize.height)
            output.frame = NSRect(x:start,y:round((preview-h)/2),width:width-start-60,height:h)
            copy.frame = NSRect(x:width-44,y:(preview-30)/2,width:30,height:30)
        }

        for v in [section,count,scroll] as [NSView] { v.isHidden = !showList }
        section.frame = NSRect(x:margin-2,y:listY+11,width:250,height:19)
        count.frame = NSRect(x:width-margin-228,y:listY+11,width:230,height:19)
        scroll.frame = NSRect(x:inset,y:listY+listHeader,width:width-2*inset,height:rows)
        table.frame.size.width = scroll.contentSize.width
        table.tableColumns.first?.width = scroll.contentSize.width
        state.isHidden = !hasNotice
        state.frame = NSRect(x:margin-2,y:noticeY+3,width:width-2*margin+4,height:20)
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    func show() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previous = front }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        availableRows = min(6,max(2,Int((visible.height-212)/Metrics.rowHeight)))
        compact = false
        refresh(force:true)
        let y = visible.maxY - min(visible.height * 0.205, max(12,visible.height - (200 + CGFloat(availableRows)*Metrics.rowHeight)))
        panel.setFrameTopLeftPoint(NSPoint(x:floor(visible.midX-width/2),y:floor(y)))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(input)
        input.selectText(nil)
        if let editor = input.currentEditor() as? NSTextView {
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
            editor.isAutomaticTextCompletionEnabled = false
        }
    }

    func hide(restore:Bool = true) {
        panel.orderOut(nil)
        if restore, let previous, !previous.isTerminated { previous.activate() }
    }
    func windowDidResignKey(_ notification: Notification) {
        if !menuVisible && panel.isVisible { panel.orderOut(nil) }
    }
    func controlTextDidChange(_ obj: Notification) {
        if !choosing { compact = false; refresh() }
    }
    private func refresh(force:Bool = false) {
        let field = input.currentEditor() as? NSTextView
        let text = field?.string ?? input.stringValue
        let selection = field?.selectedRange() ?? NSRange(location:text.utf16.count,length:0)
        let spacing = MathEngine.usesOperatorSpacing
        let key = "\(selection.location),\(selection.length),\(italic),\(spacing),\(compact),\(text)"
        if !force && key == currentKey { return }
        currentKey = key
        let hasText = !text.isEmpty
        conversion = engine.convert(text, italic:italic)
        span = CommandSpan.find(in:text,selection:selection)
        let prefix = span?.prefix ?? ""
        matches = (!compact && (!hasText || span != nil)) ? engine.matching(prefix) : []
        let preview = conversion.text
        output.stringValue = preview.isEmpty ? "…" : preview.replacingOccurrences(of:"\n",with:"  ↵  ")
        output.toolTip = preview
        output.isSelectable = conversion.canCommit
        copy.isEnabled = conversion.canCommit
        section.stringValue = hasText ? L10n.text("명령어 제안") : L10n.text("수학 기호")
        count.stringValue = hasText ? L10n.resultCount(matches.count) : L10n.text("\\ 입력으로 검색")
        state.stringValue = conversion.diagnosticSummary ?? ""
        state.textColor = conversion.diagnostics.first?.severity == .error ? .systemRed : .systemOrange
        state.toolTip = conversion.diagnostics.isEmpty ? nil : conversion.diagnostics.map(\.message).joined(separator:"\n")
        layout(hasText:hasText)
        table.reloadData()
        if !matches.isEmpty {
            table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            table.scrollRowToVisible(0)
        }
    }
    private func report(_ message:String, color:NSColor = .systemRed) {
        state.textColor = color
        state.stringValue = message
        state.toolTip = message
        layout(hasText:!resultBox.isHidden)
    }
    func numberOfRows(in tableView:NSTableView) -> Int { matches.count }
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int) -> NSTableRowView? { CommandRow() }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard matches.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("hint")
        let cell = tableView.makeView(withIdentifier:id,owner:self) as? CommandCell ?? CommandCell(frame:.zero)
        cell.identifier = id
        cell.configure(matches[row])
        cell.highlighted = table.selectedRow == row
        return cell
    }
    @objc private func chooseClicked() { accept(table.clickedRow) }
    private func accept(_ index:Int) {
        guard matches.indices.contains(index) else { return }
        let hint = matches[index]
        let oldSpan = span
        choosing = true
        panel.makeFirstResponder(input)
        guard let editor = input.currentEditor() as? NSTextView else { choosing = false; return }
        let range = oldSpan?.range ?? editor.selectedRange()
        if NSMaxRange(range) <= editor.string.utf16.count {
            let r = CommandSpan.replacement(hint,in:editor.string,range:range)
            editor.insertText(r.string, replacementRange:range)
            editor.setSelectedRange(NSRange(location:r.cursor,length:0))
        }
        choosing = false
        compact = true
        refresh(force:true)
    }
    private func nextArgument() {
        guard let e = input.currentEditor() as? NSTextView else { return }
        let ns = e.string as NSString, pos = NSMaxRange(e.selectedRange())
        let rest = NSRange(location:pos,length:ns.length-pos)
        let i = ns.range(of:"}{",options:[],range:rest)
        let end = ns.range(of:"}",options:[],range:rest)
        let target = i.location == end.location && i.location != NSNotFound ? i.location+2 : (end.location != NSNotFound ? end.location+1 : ns.length)
        e.setSelectedRange(NSRange(location:target,length:0))
    }
    private func handle(_ event:NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        if matchesShortcut?(event) == true { hide(); return true }
        if flags == .command && event.keyCode == 43 { onSettings?(); return true }
        // Korean and other input sources can supply a non-Latin character even
        // with Command held. Fall back to the corresponding ANSI key position.
        let keyNames: [UInt16:String] = [0:"a",8:"c",9:"v",7:"x",6:"z",13:"w",12:"q"]
        let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let ch = typed.count == 1 && typed.first?.isASCII == true ? typed : (keyNames[event.keyCode] ?? "")
        if flags == .command {
            let selectors = ["a":"selectAll:","c":"copy:","v":"paste:","x":"cut:","z":"undo:"]
            if let s = selectors[ch] { return NSApp.sendAction(NSSelectorFromString(s),to:panel.firstResponder,from:nil) }
            if ch == "w" { hide(); return true }
            if ch == "q" { NSApp.terminate(nil); return true }
        }
        if flags == [.command,.shift] && ch == "z" {
            return NSApp.sendAction(NSSelectorFromString("redo:"),to:nil,from:nil)
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            if input.stringValue.isEmpty && !matches.isEmpty { accept(table.selectedRow) }
            else { submit(paste:flags.contains(.command)) }
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 53: hide(); return true
        case 48:
            if !matches.isEmpty { accept(table.selectedRow) } else { nextArgument() }
            return true
        case 125,126:
            guard !matches.isEmpty else { return false }
            let i = (table.selectedRow + (event.keyCode == 125 ? 1 : -1) + matches.count) % matches.count
            table.selectRowIndexes(IndexSet(integer:i), byExtendingSelection:false)
            table.scrollRowToVisible(i)
            return true
        default: return false
        }
    }
    @objc private func showMenu() {
        menuVisible = true
        menuProvider?().popUp(positioning:nil,at:NSPoint(x:0,y:settings.isFlipped ? settings.bounds.height+4 : -4),in:settings)
        menuVisible = false
    }
    @objc private func copyPressed() { submit(paste:false) }
    private func submit(paste: Bool) {
        // Keyboard submission bypasses the disabled copy button. Validate the
        // live editor before touching the clipboard, including on ⌘Return.
        refresh()
        guard conversion.canCommit else {
            if conversion.diagnostics.first?.severity != .error {
                report(conversion.incompleteMessage ?? L10n.text("복사할 수식이 없습니다"))
            }
            return
        }
        guard let change = copyText(conversion.text) else { report(L10n.text("복사할 수 없습니다")); return }
        guard paste else { hide(); return }
        guard let target = previous, !target.isTerminated else {
            report(L10n.text("복사됨 · 원하는 곳에서 ⌘V"), color:.systemOrange)
            return
        }
        guard AXIsProcessTrusted() else {
            report(L10n.text("복사됨 · 자동 붙여넣기는 손쉬운 사용 허용 필요"), color:.systemOrange)
            return
        }
        hide()
        let pid = target.processIdentifier
        // Never paste if focus or the clipboard changed while switching apps.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  NSPasteboard.general.changeCount == change else { return }
            let source = CGEventSource(stateID:.combinedSessionState)
            for down in [true,false] {
                let event = CGEvent(keyboardEventSource:source,virtualKey:9,keyDown:down)
                event?.flags = .maskCommand
                event?.postToPid(pid)
            }
        }
    }
}
