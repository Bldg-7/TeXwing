import AppKit
import Darwin

#if JS_BASELINE
// The archived 1.0.1 engine always uses automatic spacing.
extension MathEngine {
    static var usesOperatorSpacing = true
}
// Adapt the archived single-warning API without modifying the baseline.
struct LegacyDiagnostic {
    enum Severity { case warning, error }
    let message: String
    let severity = Severity.warning
}
extension Conversion {
    var canCommit: Bool { warning == nil && !text.isEmpty }
    var diagnosticSummary: String? { warning }
    var incompleteMessage: String? { nil }
    var diagnostics: [LegacyDiagnostic] {
        warning.map { [LegacyDiagnostic(message: $0)] } ?? []
    }
}
#endif

private func footprint() -> UInt64 {
    var vm = task_vm_info_data_t()
    let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(capacity)
    let status = withUnsafeMutablePointer(to: &vm) { p in
        p.withMemoryRebound(to: integer_t.self, capacity: capacity) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    precondition(status == KERN_SUCCESS)
    return vm.phys_footprint
}

@main struct MeasurePalette {
    @MainActor static func main() {
        // No app delegate, event loop, window presentation, clipboard, shortcuts or updates.
        _ = NSApplication.shared
        precondition(MathEngine.usesMathLetters)
        let spotlight = !CommandLine.arguments.contains("--direct")
        let rows = [
            ("f(x) \\in \\mathbb{R}", "𝑓(𝑥) ∈ ℝ"), ("A_1 \\cup A_2", "𝐴₁∪𝐴₂"),
            ("\\alpha","𝛼"), ("₩alpha","𝛼"), ("x^2","𝑥²"), ("$f$","𝑓"),
            ("\\frac{a}{b}","𝑎/𝑏"), ("\\sqrt{x}","√𝑥"),
            ("\\mathcal{P}(A)","𝒫(𝐴)"), ("\\Latex{}","𝐿ᴬ𝑇ᴇ𝑋")
        ]
        let all = rows.map { input,_ in (1...input.count).map { String(input.prefix($0)) } }
        precondition(all.map(\.count).reduce(0, +) == 90)
        var samples = [UInt64]()
        samples.reserveCapacity(6)
        func sample(_ usec:useconds_t = 100000) {
            usleep(usec)
            samples.append(footprint())
        }
        _ = footprint()
        sample()
        var hits = 0
        if spotlight {
            for (idx, group) in all.enumerated() {
                for q in group {
                    autoreleasepool {
                        let choices = SpotlightMath.search(q)
                        hits += choices.count
                        if q == rows[idx].0, choices.first?.result != rows[idx].1 {
                            fatalError("Search \(q), expected \(rows[idx].1), got \(choices.first?.result ?? "nil")")
                        }
                    }
                }
            }
            precondition(MathEngine.shared.commands.count == 899)
            precondition(!NSApplication.shared.windows.contains { $0 is PalettePanel })
            sample()
            sample(1000000)
        } else {
            samples.append(contentsOf: [0,0])
        }
        let palette = autoreleasepool { Palette() }
        precondition(MathEngine.shared.commands.count == 899)
        let host = palette.panel.contentView!
        let glass = host.subviews.compactMap { $0 as? NSGlassEffectView }.first!
        let header = glass.contentView!.subviews
        let wordmark = header.compactMap { $0 as? NSImageView }.first!
        precondition(wordmark.image?.isValid == true)
        let preview = header.compactMap { $0 as? PaletteContent }.first!
        let output = preview.subviews.compactMap { $0 as? NSTextField }.first!
        for cycle in 1...5 {
            for (idx, group) in all.enumerated() {
                for q in group {
                    autoreleasepool {
                        palette.input.stringValue = q
                        palette.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:palette.input))
                        host.layoutSubtreeIfNeeded()
                        precondition(!palette.panel.isVisible)
                        if q == rows[idx].0, output.stringValue != rows[idx].1 {
                            fatalError("Palette \(q), expected \(rows[idx].1), got \(output.stringValue)")
                        }
                    }
                }
            }
            if cycle == 1 { sample() }
        }
        sample()
        sample(1000000)
        withExtendedLifetime(palette) {
            precondition(!palette.panel.isVisible)
            print((samples.map(String.init) + [String(hits)]).joined(separator:","))
        }
    }
}
