import Foundation
import JavaScriptCore

struct SymbolHint {
    let name: String
    let insert: String
    let glyph: String
    let detail: String
    let rank: Int

    var needsArgument: Bool { insert.contains("{}") }
    var isSymbol: Bool { !needsArgument && !glyph.isEmpty && glyph.count <= 6 && !glyph.contains(" ") }

    func accepts(_ command: String) -> Bool {
        name == command || (name == "\\LaTeX" && (command == "\\Latex" || command == "\\latex"))
    }
}

struct CommandSpan {
    let range: NSRange
    let prefix: String

    // AppKit expresses cursor positions in UTF-16, including after non-BMP math glyphs.
    static func find(in text: String, selection: NSRange) -> CommandSpan? {
        let ns = text as NSString
        guard selection.length == 0, selection.location > 0, selection.location <= ns.length else { return nil }
        func letter(_ c: unichar) -> Bool { (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) }
        var start = selection.location
        while start > 0 && letter(ns.character(at: start - 1)) { start -= 1 }
        guard start > 0 && [92,8361,65340].contains(ns.character(at: start - 1)) else { return nil }
        start -= 1
        var escapes = start
        while escapes > 0 && ns.character(at: escapes-1) == 92 { escapes -= 1 }
        guard (start-escapes).isMultiple(of: 2) else { return nil }
        var end = selection.location
        while end < ns.length && letter(ns.character(at: end)) { end += 1 }
        return CommandSpan(range: NSRange(location: start, length: end-start),
                           prefix: "\\" + ns.substring(with: NSRange(location: start+1, length: selection.location-start-1)))
    }

    static func replacement(_ hint: SymbolHint, in text: String, range: NSRange) -> (string: String, cursor: Int) {
        let ns = text as NSString
        let beforeArgs = NSMaxRange(range) < ns.length && ns.character(at: NSMaxRange(range)) == 123
        let value = beforeArgs ? hint.name : hint.insert
        let arg = (value as NSString).range(of: "{}")
        let offset = arg.location == NSNotFound ? value.utf16.count : arg.location + 1
        return (value, range.location + offset)
    }
}

struct Conversion {
    let text: String
    let warning: String?
    init(_ text: String, _ warning: String? = nil) { self.text = text; self.warning = warning }
}

@MainActor final class MathEngine {
    // Keep the existing preference. With no stored value, math letters are on.
    static var usesMathLetters: Bool {
        get { !UserDefaults.standard.bool(forKey:"romanLetters") }
        set {
            guard newValue != usesMathLetters else { return }
            UserDefaults.standard.set(!newValue, forKey:"romanLetters")
            shared = MathEngine(italic:newValue)
        }
    }
    static var shared = MathEngine(italic:usesMathLetters)
    private let context = JSContext()!
    private var run: JSValue!
    private(set) var commands = [SymbolHint]()
    private(set) var engineIssue: String?
    private let preferred = ["in","subseteq","forall","exists","to","mathbb","cup","cap","emptyset","neq","notin","iff","neg","land","lor","alpha","beta","gamma","delta","theta","pi","lambda","sum","int","infty","frac","sqrt","mathcal","leq","geq","times","rightarrow","Rightarrow","implies","nabla","partial","sin","cos","tan","log","lim","prod","equiv","approx","subset","supseteq","setminus"]
    private let info = [
        "in":"원소 관계", "notin":"원소가 아님", "forall":"모든", "exists":"존재", "nexists":"존재하지 않음",
        "to":"오른쪽 화살표", "mapsto":"대응", "rightarrow":"오른쪽 화살표", "leftarrow":"왼쪽 화살표",
        "Rightarrow":"함의", "Leftrightarrow":"동치", "leftrightarrow":"양방향 화살표", "implies":"함의",
        "iff":"필요충분조건", "neg":"부정", "land":"논리곱", "lor":"논리합", "wedge":"논리곱", "vee":"논리합",
        "subset":"부분집합", "subseteq":"부분집합 또는 같음", "subsetneq":"진부분집합", "supset":"상위집합",
        "supseteq":"상위집합 또는 같음", "setminus":"차집합", "cup":"합집합", "cap":"교집합",
        "emptyset":"공집합", "varnothing":"공집합", "bigcup":"합집합", "bigcap":"교집합",
        "infty":"무한대", "int":"적분", "iint":"이중 적분", "iiint":"삼중 적분", "oint":"폐곡선 적분",
        "sum":"합", "prod":"곱", "partial":"편미분", "nabla":"나블라", "pm":"플러스마이너스",
        "times":"곱셈", "div":"나눗셈", "cdot":"가운뎃점", "equiv":"항등 또는 동치", "approx":"근사",
        "neq":"같지 않음", "ne":"같지 않음", "leq":"작거나 같음", "geq":"크거나 같음",
        "perp":"수직", "parallel":"평행", "angle":"각", "therefore":"그러므로", "because":"왜냐하면",
        "mathbb":"칠판체", "mathcal":"필기체", "mathfrak":"프락투어", "mathbf":"굵은 글자", "mathrm":"로만체",
        "sqrt":"제곱근", "frac":"분수", "text":"일반 텍스트", "vec":"벡터", "bar":"윗줄", "hat":"모자 기호",
        "alpha":"알파", "beta":"베타", "gamma":"감마", "delta":"델타", "epsilon":"엡실론", "theta":"세타",
        "lambda":"람다", "mu":"뮤", "nu":"뉴", "pi":"파이", "sigma":"시그마", "tau":"타우", "rho":"로",
        "phi":"파이", "chi":"카이", "psi":"프사이", "omega":"오메가", "zeta":"제타", "eta":"에타",
        "kappa":"카파","xi":"크시","iota":"요타","langle":"왼쪽 꺾쇠괄호","rangle":"오른쪽 꺾쇠괄호",
        "sin":"사인","cos":"코사인","tan":"탄젠트","lim":"극한","log":"로그",
        "inf":"하한", "injlim":"귀납적 극한", "intclockwise":"시계 방향 적분","intercal":"전치 기호"
    ]

    init(url: URL? = Bundle.main.url(forResource: "Math", withExtension: "js"), italic: Bool = true) {
        guard let url, let source = try? String(contentsOf: url, encoding: .utf8) else {
            engineIssue = "변환 사전을 열 수 없습니다"; return
        }
        context.evaluateScript(source, withSourceURL: url)
        if let error = context.exception { engineIssue = error.toString(); return }
        run = context.objectForKeyedSubscript("texwingConvert")
        guard let items = context.objectForKeyedSubscript("texwingHints")?.call(withArguments: [italic])?.toArray() as? [[String:String]]
            else { engineIssue = context.exception?.toString() ?? "명령어 목록을 읽을 수 없습니다"; return }
        for item in items {
            guard let insert = item["insert"], let name = item["name"], let glyph = item["glyph"] else { continue }
            let key = String(name.dropFirst())
            let rank = preferred.firstIndex(of: key) ?? 1000
            let detail = info[key] ?? info[key.lowercased()] ?? item["detail"] ?? ""
            commands.append(SymbolHint(name:name, insert:insert, glyph:glyph, detail:detail, rank:rank))
        }
        commands.sort {
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            return $0.name < $1.name
        }
    }

    func matching(_ prefix: String) -> [SymbolHint] {
        let needle = prefix.hasPrefix("\\") ? prefix : "\\" + prefix
        if needle == "\\" { return commands }
        let low = needle.lowercased()
        var exact = [SymbolHint](), starts = [SymbolHint](), folded = [SymbolHint](), other = [SymbolHint]()
        for c in commands {
            if c.accepts(needle) { exact.append(c) }
            else if c.name.hasPrefix(needle) { starts.append(c) }
            else if c.name.lowercased().hasPrefix(low) { folded.append(c) }
            else if low.count >= 3 && c.name.lowercased().contains(low.dropFirst()) { other.append(c) }
        }
        return exact + starts + folded + other
    }

    func convert(_ text: String, italic: Bool = true) -> Conversion {
        guard engineIssue == nil else { return Conversion("",engineIssue) }
        guard !text.isEmpty else { return Conversion("") }
        guard text.utf16.count <= 8192 else { return Conversion("", "수식을 8,192자 이내로 줄여 주세요") }
        // Never interpolate user text into a script.
        let input = text.replacingOccurrences(of:"[₩＼](?=[A-Za-z]|$)", with:"\\\\",options:.regularExpression)
        guard let result = run.call(withArguments:[input, italic]), let value = result.forProperty("text")?.toString(), context.exception == nil else {
            context.exception = nil
            return Conversion(text, "수식 구문을 확인하세요")
        }
        let warning = result.forProperty("warning")?.toString() ?? ""
        return Conversion(value.precomposedStringWithCanonicalMapping, warning.isEmpty ? nil : warning)
    }
}
