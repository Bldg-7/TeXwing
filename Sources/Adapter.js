// The build joins the two upstream ES modules and this adapter for JSContext.
// All three run in the same isolated JavaScript context, with no native callbacks.
function texwingHints(italic) {
    const seen = new Set();
    const list = [];
    for (let {insert, label} of everyCommand([], italic)) {
        const name = insert.split(/[{\[]/)[0];
        if (!name.startsWith("\\") || name.length < 2 || seen.has(name)) continue;
        seen.add(name);
        let detail = "";
        if (name === "\\sqrt") insert = "\\sqrt{}";
        if (["\\overset","\\underset","\\stackrel"].includes(name)) insert = name + "{}{}";
        let glyph = label.slice(name.length + 2).trim();
        if (glyph.includes(" → ")) glyph = glyph.split(" → ").pop().trim();
        if (glyph.length > 9 || !glyph || /spaces?|lines?/.test(glyph)) {
            detail = /space/.test(glyph) ? "간격" : "서식";
            glyph = "⋯";
        }
        if (name === "\\frac") glyph = "½";
        if (name === "\\mathbb") glyph = "ℝ";
        if (name === "\\sqrt") glyph = "√";
        if (name === "\\LaTeX" || name === "\\TeX") detail = "로고";
        list.push({name, insert, glyph, detail});
    }
    return list;
}

function texwingConvert(source, italic) {
    // One full expression by default. Explicit delimiters allow prose around math.
    const mixed = /(^|[^\\])\$|\\\(|\\\[/.test(source);
    let depth = 0, invalid = false;
    for (let i=0; i<source.length; i++) {
        if (source[i] === "\\") { i++; continue; }
        if (source[i] === "{") depth++;
        if (source[i] === "}" && --depth < 0) invalid = true;
        if (depth > 48) return {text:source, warning:"중괄호가 너무 깊게 중첩되어 있습니다"};
    }
    try {
        // Keep one canonical suggestion. Consume complete control words and escaped
        // characters so that \\Latex and \LatexExtra never become logo commands.
        let emptyArgument = false, spans;
        const input = source.replace(/\\([A-Za-z0-9]+)(\{\})?|\\[\s\S]|\{\}/g, (token, name, group, offset) => {
            if (name === "LaTeX" || name === "Latex" || name === "latex" || name === "TeX") {
                const command = name === "TeX" ? "\\TeX" : "\\LaTeX";
                // {} terminates a logo, even before a letter. MatTalX consumes it
                // in math but prints it literally in the surrounding prose.
                if (mixed && group) {
                    if (!spans) spans = mathSpans(source, false);
                    if (!spans.some(s => s.start <= offset && offset < s.end)) return defaultDict[command];
                }
                return command + (group || "");
            }
            if (group || token === "{}") emptyArgument = true;
            return token;
        });
        // A trailing delimiter flushes a command or script even before Space is pressed.
        const result = convert(input + " ", {mathMode:!mixed, mathFont:italic, adjustSpaces:true});
        const text = result.text.trim().normalize("NFC");
        const unresolved = source.match(/\\[a-zA-Z]+$/);
        let warning = "";
        if (depth || invalid) warning = "중괄호를 확인하세요";
        else if (source.endsWith("\\") || (unresolved && typeof defaultDict[unresolved[0]] === "function"))
            warning = "명령어 입력 중";
        else if (emptyArgument) warning = "인수를 입력하세요";
        else if (result.errors.trim()) warning = "변환되지 않은 부분이 있습니다";
        return {text, warning};
    } catch (_) {
        return {text:source, warning:"수식 구문을 확인하세요"};
    }
}
