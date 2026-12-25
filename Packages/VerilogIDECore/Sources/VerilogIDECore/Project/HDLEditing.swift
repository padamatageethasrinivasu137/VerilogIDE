import Foundation

/// Bounded lexical editor commands, not an HDL compiler or formatter.
public enum HDLEditing {
    public static let limit = 262_144
    public struct Edit: Equatable, Sendable {
        public let range: NSRange
        public let replacement: String
        public let selection: NSRange
    }
    public enum LineAction: Sendable { case indent, outdent, comment, duplicate, up, down }
    struct Token {
        let text: String
        let range: NSRange
    }
    private static let lexicalRegex = try! NSRegularExpression(pattern: #"(?s)//[^\r\n]*|/\*.*?(?:\*/|$)|"(?:\\.|[^"\\])*"?|\\[^\s]*|(?m:^[ \t]*\x60[^\r\n]*)|\d+'[sS]?[bBoOdDhH][0-9a-fA-FxXzZ_?]+|\d[\d_]*|[A-Za-z_$][A-Za-z0-9_$]*|[^\s]"#)

    static func tokens(_ source: String) -> [Token] {
        guard source.utf16.count <= limit else { return [] }
        let ns = source as NSString
        let regex = lexicalRegex
        return regex.matches(in: source, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let word = ns.substring(with: match.range)
            if word.hasPrefix("//") || word.hasPrefix("/*") || word.hasPrefix("\"") ||
                word.hasPrefix("\\") || word.trimmingCharacters(in: .whitespaces).hasPrefix("\u{60}") { return nil }
            return Token(text: word, range: match.range)
        }
    }
    static func identifier(_ word: String) -> Bool {
        func start(_ c: UInt8) -> Bool { (65...90).contains(c) || (97...122).contains(c) || c == 95 || c == 36 }
        guard let first = word.utf8.first, start(first) else { return false }
        return word.utf8.dropFirst().allSatisfy { start($0) || (48...57).contains($0) }
    }
    public static func identifiers(in source: String) -> [String] {
        Array(Set(tokens(source).map(\.text).filter(identifier))).sorted()
    }
    public static func identifier(at selection: NSRange, in source: String) -> String? {
        guard selection.location >= 0, selection.location <= source.utf16.count else { return nil }
        let offset = selection.location
        let all = tokens(source)
        return all.first { identifier($0.text) && NSLocationInRange(offset, $0.range) }?.text
            ?? all.first { identifier($0.text) && NSMaxRange($0.range) == offset }?.text
    }

    /// Do not generate code inside unfinished strings, block comments or
    /// escaped identifiers. A newline at the end of a line comment is safe.
    private static func permitsSmartNewline(_ source: String, caret: Int) -> Bool {
        let ns = source as NSString
        for match in lexicalRegex.matches(in: source, range: NSRange(location: 0, length: ns.length)) {
            let r = match.range
            guard caret > r.location, caret <= NSMaxRange(r) else { continue }
            let word = ns.substring(with: r)
            if word.hasPrefix("//") { return caret == NSMaxRange(r) }
            if word.hasPrefix("/*") { return caret == NSMaxRange(r) && word.hasSuffix("*/") && word.utf16.count >= 4 }
            if word.hasPrefix("\"") || word.hasPrefix("\\") { return false }
            if word.trimmingCharacters(in: .whitespaces).hasPrefix("\u{60}") { return false }
        }
        return true
    }

    private static func valid(_ range: NSRange, _ length: Int) -> Bool {
        range.location >= 0 && range.location <= length && range.length >= 0 && range.length <= length - range.location
    }
    private static func leading(_ line: String) -> String {
        String(line.prefix { $0 == " " || $0 == "\t" })
    }
    private static func dropIndent(_ line: String) -> String {
        if line.hasPrefix("\t") { return String(line.dropFirst()) }
        return String(line.dropFirst(min(4, line.prefix { $0 == " " }.count)))
    }
    private struct Line {
        var body: String
        var ending: String
        var text: String { body + ending }
    }
    private static func parts(_ text: String) -> Line {
        if text.hasSuffix("\r\n") { return Line(body: String(text.dropLast()), ending: "\r\n") }
        if text.hasSuffix("\n") { return Line(body: String(text.dropLast()), ending: "\n") }
        if text.hasSuffix("\r") { return Line(body: String(text.dropLast()), ending: "\r") }
        return Line(body: text, ending: "")
    }
    private static func preferredEnding(_ text: String) -> String {
        let units = Array(text.utf16)
        guard let i = units.firstIndex(where: { $0 == 10 || $0 == 13 }) else { return "\n" }
        if units[i] == 13 { return i + 1 < units.count && units[i + 1] == 10 ? "\r\n" : "\r" }
        return "\n"
    }

    /// Keeps line terminators in their original slots when moving lines,
    /// including a final unterminated line. All offsets are UTF-16.
    public static func lineEdit(_ action: LineAction, source: String, selection: NSRange) -> Edit? {
        let ns = source as NSString
        guard valid(selection, ns.length) else { return nil }
        let map = EditorLineMap(source)
        let first = map.position(at: selection.location).line
        let last = map.position(at: selection.length == 0 ? selection.location : NSMaxRange(selection) - 1).line
        let firstRange = map.range(forLine: first), lastRange = map.range(forLine: last)
        let block = NSRange(location: firstRange.location, length: NSMaxRange(lastRange) - firstRange.location)
        var lines = (first...last).map { parts(ns.substring(with: map.range(forLine: $0))) }
        let old = ns.substring(with: block)
        if action == .indent && selection.length == 0 {
            return Edit(range: selection, replacement: "    ", selection: NSRange(location: selection.location + 4, length: 0))
        }
        if action == .duplicate {
            guard !old.isEmpty else { return nil }
            let separator = lines.last?.ending.isEmpty == true ? preferredEnding(source) : ""
            return Edit(range: NSRange(location: NSMaxRange(block), length: 0), replacement: separator + old,
                        selection: NSRange(location: NSMaxRange(block) + separator.utf16.count, length: block.length))
        }
        if action == .up || action == .down {
            let other = action == .up ? first - 1 : last + 1
            guard other >= 1, other <= map.starts.count else { return nil }
            let adjacentRange = map.range(forLine: other)
            // A final empty sentinel is not a movable physical line.
            guard adjacentRange.length > 0, block.length > 0 else { return nil }
            let adjacent = parts(ns.substring(with: adjacentRange))
            let original = action == .up ? [adjacent] + lines : lines + [adjacent]
            let rotated = action == .up ? lines + [adjacent] : [adjacent] + lines
            let rearranged = zip(rotated, original).map { Line(body: $0.0.body, ending: $0.1.ending) }
            let start = min(block.location, adjacentRange.location)
            let replacement = rearranged.map(\.text).joined()
            let offset = action == .up ? 0 : rearranged[0].text.utf16.count
            let length = action == .up ? rearranged.dropLast().map(\.text).joined().utf16.count
                                       : rearranged.dropFirst().map(\.text).joined().utf16.count
            return Edit(range: NSRange(location: start, length: block.length + adjacentRange.length),
                        replacement: replacement, selection: NSRange(location: start + offset, length: length))
        }
        let nonempty = lines.filter { !$0.body.trimmingCharacters(in: .whitespaces).isEmpty }
        let uncomment = !nonempty.isEmpty && nonempty.allSatisfy {
            $0.body.dropFirst(leading($0.body).count).hasPrefix("//")
        }
        let initialBody = lines[0].body
        for i in lines.indices {
            switch action {
            case .indent: lines[i].body = "    " + lines[i].body
            case .outdent: lines[i].body = dropIndent(lines[i].body)
            case .comment:
                let indent = leading(lines[i].body)
                let body = lines[i].body.dropFirst(indent.count)
                guard !body.isEmpty else { continue }
                if uncomment {
                    var rest = body.dropFirst(2)
                    if rest.hasPrefix(" ") { rest = rest.dropFirst() }
                    lines[i].body = indent + rest
                } else {
                    lines[i].body = indent + "// " + body
                }
            default: break
            }
        }
        let replacement = lines.map(\.text).joined()
        guard replacement != old else { return nil }
        let next: NSRange
        if selection.length == 0 {
            let relative = selection.location - block.location
            let delta = lines[0].body.utf16.count - initialBody.utf16.count
            next = NSRange(location: block.location + max(0, min(lines[0].body.utf16.count, relative + delta)), length: 0)
        } else {
            next = NSRange(location: block.location, length: replacement.utf16.count)
        }
        return Edit(range: block, replacement: replacement, selection: next)
    }

    private static let closers: [String: String] = [
        "begin":"end", "case":"endcase", "casex":"endcase", "casez":"endcase",
        "module":"endmodule", "macromodule":"endmodule", "function":"endfunction", "task":"endtask",
        "generate":"endgenerate", "fork":"join", "interface":"endinterface",
        "package":"endpackage", "class":"endclass", "program":"endprogram",
        "primitive":"endprimitive", "table":"endtable", "specify":"endspecify",
        "property":"endproperty", "sequence":"endsequence", "covergroup":"endgroup",
        "clocking":"endclocking", "checker":"endchecker", "config":"endconfig",
        "randsequence":"endsequence",
        "(" : ")", "[" : "]", "{" : "}"
    ]
    private struct Frame {
        let close: String
        let line: Int
        let indent: String
        let delimiter: Bool
        func accepts(_ token: String) -> Bool {
            close == token || (close == "join" && ["join_any", "join_none"].contains(token))
        }
    }

    /// Return preserves the line ending, corrects leading closing-keyword
    /// indentation, and completes a newly opened block at EOF or directly
    /// before a distinct enclosing closer when no existing closer intervenes.
    public static func newline(source: String, selection: NSRange, isHDL: Bool) -> Edit? {
        let ns = source as NSString
        guard valid(selection, ns.length) else { return nil }
        let map = EditorLineMap(source)
        let line = map.position(at: selection.location).line
        let lineRange = map.range(forLine: line)
        let current = parts(ns.substring(with: lineRange))
        let ending = current.ending.isEmpty ? preferredEnding(source) : current.ending
        let prefix = ns.substring(with: NSRange(location: lineRange.location, length: selection.location - lineRange.location))
        let indent = leading(prefix)
        func simple() -> Edit {
            let value = ending + indent
            return Edit(range: selection, replacement: value, selection: NSRange(location: selection.location + value.utf16.count, length: 0))
        }
        guard isHDL, selection.length == 0, ns.length <= limit,
              permitsSmartNewline(source, caret: selection.location) else { return simple() }
        let all = tokens(source)
        let before = all.filter { NSMaxRange($0.range) <= selection.location }
        var stack: [Frame] = []
        var corrected: String? = nil
        var prior = ""
        var sawCurrent = false
        var currentTokens: [String] = []
        var lastAnchorLine = 0
        var anchor = ""
        var lineWords: [String] = []
        var previousWords: [String] = []
        var previousIndent = ""
        let controls: Set<String> = ["if","else","for","foreach","while","repeat","forever","always","always_ff","always_comb","always_latch","initial","final","do"]
        func controlHeader(_ words: [String]) -> Bool {
            guard let first = words.first, controls.contains(first), !words.contains("begin") else { return false }
            var depth = 0
            for word in words {
                if word == "(" { depth += 1 }
                if word == ")" { depth -= 1 }
                if word == ";" && depth == 0 { return false }
            }
            guard depth == 0 else { return false }
            return words.last == ")" || words.count == 1 ||
                (["always", "always_comb", "always_ff", "always_latch"].contains(first) && words.last == "*")
        }
        func opensBlock(_ word: String, earlier: [String], prior: String) -> Bool {
            if word == "fork" && ["disable","wait"].contains(prior) { return false }
            // Assertion uses, forward declarations and method prototypes do
            // not open lexical declaration blocks.
            if ["property", "sequence"].contains(word) && !earlier.isEmpty &&
                !earlier.allSatisfy({ ["local", "protected", "static", "automatic"].contains($0) }) { return false }
            if word == "class" && earlier.contains("typedef") { return false }
            if word == "interface" && earlier.contains("virtual") { return false }
            if ["function", "task"].contains(word) &&
                earlier.contains(where: { ["extern","pure","import","export","typedef","with"].contains($0) }) { return false }
            if word == "clocking" && earlier.contains("default") { return false }
            return true
        }
        let closingTokens = Set(closers.values).union(["join_any", "join_none"])
        for (index, token) in before.enumerated() {
            let tokenLine = map.position(at: token.range.location).line
            if tokenLine != lastAnchorLine {
                previousWords = lineWords
                previousIndent = anchor
                lineWords = []
                anchor = leading(ns.substring(with: map.range(forLine: tokenLine)))
                lastAnchorLine = tokenLine
            }
            let firstOnCurrent = tokenLine == line && !sawCurrent
            if tokenLine == line { sawCurrent = true; currentTokens.append(token.text) }
            if closingTokens.contains(token.text) {
                if let top = stack.last, top.accepts(token.text) {
                    if firstOnCurrent { corrected = top.indent }
                    stack.removeLast()
                }
            } else if let close = closers[token.text],
                      opensBlock(token.text, earlier: lineWords, prior: prior),
                      (["(","[","{"].contains(token.text) || stack.last?.delimiter != true),
                      !(token.text == "interface" && before.indices.contains(index + 1) && before[index + 1].text == "class") {
                // A standalone begin after a control header aligns with that
                // header, not the continuation indentation offered on Return.
                let separateBegin = token.text == "begin" && lineWords.isEmpty && controlHeader(previousWords)
                let frameIndent = separateBegin ? previousIndent : (tokenLine == line ? corrected ?? anchor : anchor)
                if firstOnCurrent && separateBegin { corrected = frameIndent }
                stack.append(Frame(close: close, line: tokenLine, indent: frameIndent,
                                   delimiter: ["(","[","{"].contains(token.text)))
            }
            lineWords.append(token.text)
            prior = token.text
        }
        let base = corrected ?? indent
        var nextIndent = stack.last.map { $0.indent + "    " } ?? base
        // Unbraced control statements and case labels get one continuation
        // level. On the following ordinary statement the enclosing block
        // anchor naturally restores the previous indentation.
        if controlHeader(currentTokens), stack.last?.delimiter != true {
            nextIndent = base + "    "
        } else if currentTokens.last == ")", stack.last?.delimiter != true,
                  let first = previousWords.first, controls.contains(first),
                  !currentTokens.contains(";"), !currentTokens.contains("begin"),
                  previousWords.contains("(") && !previousWords.contains(")") {
            nextIndent = previousIndent + "    "
        } else if stack.last?.close == "endcase", currentTokens.last == ":",
                  !currentTokens.contains("?") {
            nextIndent = base + "    "
        }
        let suffix = ns.substring(with: NSRange(location: selection.location, length: max(0, NSMaxRange(lineRange) - selection.location)))
        let trimmedSuffix = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstAfter = all.first { $0.range.location >= selection.location }
        var insertion = ending + nextIndent
        if let top = stack.last, top.line == line {
            if top.delimiter, let firstAfter, top.accepts(firstAfter.text),
               firstAfter.range.location == selection.location {
                insertion += ending + top.indent
            } else if !top.delimiter, trimmedSuffix.isEmpty,
                      (selection.location == ns.length ||
                       (firstAfter.map { following in
                           !top.accepts(following.text) &&
                           stack.dropLast().last?.accepts(following.text) == true &&
                           ns.substring(with: NSRange(location: selection.location,
                               length: following.range.location - selection.location))
                               .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       } ?? false)),
                      (["end","endcase","join","endgenerate"].contains(top.close) ||
                       (["endmodule","endfunction","endtask","endinterface","endpackage","endclass","endprogram"].contains(top.close) && prior == ";")) {
                insertion += ending + top.indent + top.close
            }
        }
        // Rewrite only the current line prefix when a leading closer needs
        // dedenting; never alter earlier lines or a nonempty selection.
        let range: NSRange
        let rewritten: String
        if let corrected, corrected != indent {
            range = NSRange(location: lineRange.location, length: prefix.utf16.count)
            rewritten = corrected + String(prefix.dropFirst(indent.count))
        } else {
            range = selection
            rewritten = ""
        }
        return Edit(range: range, replacement: rewritten + insertion,
                    selection: NSRange(location: range.location + rewritten.utf16.count + ending.utf16.count + nextIndent.utf16.count, length: 0))
    }
    /// Align a leading closing keyword as soon as its final character is typed.
    /// The prospective text is examined using the same lexical indentation
    /// engine as Return/Space. The caller applies one native replacement.
    /// This is intentionally limited to direct single-character keyboard input.
    public static func typedCloser(_ character: String, source: String, selection: NSRange) -> Edit? {
        guard character.utf16.count == 1, identifier(character),
              selection.length == 0 else { return nil }
        let ns = source as NSString
        guard valid(selection, ns.length), ns.length < limit else { return nil }
        let start = ns.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let prefix = ns.substring(with: NSRange(location: start, length: selection.location - start))
        let indent = leading(prefix)
        let word = String(prefix.dropFirst(indent.count)) + character
        guard identifier(word), Set(closers.values).union(["join_any", "join_none"]).contains(word) else { return nil }
        // Do not split an identifier already present after the insertion point.
        if selection.location < ns.length {
            let next = ns.character(at: selection.location)
            if (65...90).contains(next) || (97...122).contains(next) ||
               (48...57).contains(next) || next == 95 || next == 36 || next >= 128 { return nil }
        }
        let prospective = ns.replacingCharacters(in: selection, with: character)
        let after = NSRange(location: selection.location + 1, length: 0)
        guard let aligned = closingSpace(source: prospective, selection: after),
              aligned.range.location == start, aligned.range.length == prefix.utf16.count + 1,
              aligned.replacement.hasSuffix(" ") else { return nil }
        let replacement = String(aligned.replacement.dropLast())
        return Edit(range: NSRange(location: start, length: prefix.utf16.count),
                    replacement: replacement,
                    selection: NSRange(location: start + replacement.utf16.count, length: 0))
    }

    /// Also align a completed closing keyword on Space, including pasted text.
    public static func closingSpace(source: String, selection: NSRange) -> Edit? {
        let ns = source as NSString
        guard valid(selection, ns.length), selection.length == 0, ns.length <= limit else { return nil }
        let start = ns.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let prefix = ns.substring(with: NSRange(location: start, length: selection.location - start))
        let word = prefix.trimmingCharacters(in: .whitespaces)
        guard Set(closers.values).union(["join_any","join_none"]).contains(word), identifier(word),
              let plan = newline(source: source, selection: selection, isHDL: true),
              plan.range.location == start, plan.range.length == prefix.utf16.count, plan.range.length > 0,
              let boundary = plan.replacement.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) else { return nil }
        let replacement = String(plan.replacement[..<boundary]) + " "
        return Edit(range: plan.range, replacement: replacement, selection: NSRange(location: start + replacement.utf16.count, length: 0))
    }
}

/// Module declarations and bounded project navigation; no simulation index mutation.
public struct HDLModuleDefinition: Equatable, Sendable {
    public let name: String
    public let file: URL
    public let line: Int
    public let ports: [String]
}
public enum HDLEditorSymbols {
    /// Find a balanced parenthesis group and return its closing token.
    private static func closingParen(_ tokens: [String], from start: Int) -> Int? {
        guard tokens.indices.contains(start), tokens[start] == "(" else { return nil }
        var depth = 0
        for i in start..<tokens.count {
            if tokens[i] == "(" { depth += 1 }
            if tokens[i] == ")" { depth -= 1; if depth == 0 { return i } }
        }
        return nil
    }

    /// ANSI and simple non-ANSI port lists, including parameterized headers.
    /// Nested dimensions/default expressions are not treated as port names.
    private static func portNames(_ tokens: [String], after name: Int) -> [String] {
        var open = name + 1
        if open < tokens.count, tokens[open] == "#" {
            guard let close = closingParen(tokens, from: open + 1) else { return [] }
            open = close + 1
        }
        guard let end = closingParen(tokens, from: open) else { return [] }
        var result: [String] = []
        var seen = Set<String>()
        var depth = 0, candidate: String? = nil, inDefault = false
        let qualifiers: Set<String> = ["input","output","inout","ref","wire","reg","logic","bit","var","signed","unsigned","tri","integer","int","byte","shortint","longint","real","time","string","const"]
        for token in tokens[(open + 1)...end] {
            if depth == 0 && (token == "," || token == ")") {
                if let candidate, seen.insert(candidate).inserted { result.append(candidate) }
                candidate = nil; inDefault = false
                continue
            }
            if ["(","[","{"].contains(token) { depth += 1; continue }
            if [")","]","}"].contains(token) { depth = max(0, depth - 1); continue }
            if depth == 0 && token == "=" { inDefault = true; continue }
            if depth == 0 && !inDefault && HDLEditing.identifier(token) && !qualifiers.contains(token) { candidate = token }
        }
        return result
    }

    /// Recognize a named port prefix in a simple or parameterized module
    /// instance: mux2 dut (.a(...), .se or mux2 #(...) dut (.se.
    public static func instancePorts(in source: String, prefixStart: Int, definitions: [HDLModuleDefinition]) -> [String]? {
        let tokens = HDLEditing.tokens(source).filter { NSMaxRange($0.range) <= prefixStart }.map(\.text)
        guard tokens.last == ".", tokens.count >= 4 else { return nil }
        var depth = 0
        var open: Int? = nil
        for i in stride(from: tokens.count - 2, through: 0, by: -1) {
            if tokens[i] == ")" { depth += 1 }
            if tokens[i] == "(" {
                if depth == 0 { open = i; break }
                depth -= 1
            }
        }
        guard let open, open >= 2, HDLEditing.identifier(tokens[open - 1]) else { return nil }
        var type = open - 2
        if tokens[type] == ")" {
            var level = 0
            var parameterOpen: Int? = nil
            for i in stride(from: type, through: 0, by: -1) {
                if tokens[i] == ")" { level += 1 }
                if tokens[i] == "(" { level -= 1; if level == 0 { parameterOpen = i; break } }
            }
            guard let parameterOpen, parameterOpen >= 2, tokens[parameterOpen - 1] == "#" else { return nil }
            type = parameterOpen - 2
        }
        let matches = definitions.filter { $0.name == tokens[type] }
        guard matches.count == 1 else { return nil }
        return matches[0].ports
    }
    public static func definitions(in source: String, file: URL) -> [HDLModuleDefinition] {
        let tokens = HDLEditing.tokens(source)
        let map = EditorLineMap(source)
        let words = tokens.map(\.text)
        var result: [HDLModuleDefinition] = []
        for i in tokens.indices where ["module","macromodule"].contains(tokens[i].text) {
            var next = i + 1
            if next < tokens.count && ["automatic","static"].contains(tokens[next].text) { next += 1 }
            guard next < tokens.count, HDLEditing.identifier(tokens[next].text) else { continue }
            result.append(HDLModuleDefinition(name: tokens[next].text, file: file, line: map.position(at: tokens[i].range.location).line,
                ports: portNames(words, after: next)))
        }
        return result
    }

    /// Explicit completion/navigation only. Scan at most 512 entries, 128
    /// HDL documents and 2 MiB saved bytes. Open buffers override disk.
    public static func projectDefinitions(root: URL, buffers: [URL: String]) -> [HDLModuleDefinition] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
        let skip: Set<String> = ["build","simulation",".fpga",".git",".build","DerivedData","node_modules","reports"]
        let extensions: Set<String> = ["v","sv","vh","svh"]
        var results: [HDLModuleDefinition] = []
        var seen = Set<String>()
        var count = 0, bytes = 0
        for (url, text) in buffers.sorted(by: { $0.key.path < $1.key.path }) {
            guard extensions.contains(url.pathExtension.lowercased()), DocumentSafety.contains(root, url),
                  seen.insert(url.resolvingSymlinksInPath().standardizedFileURL.path).inserted else { continue }
            guard count < 128, text.utf16.count <= HDLEditing.limit,
                  text.utf8.count <= 2 * 1024 * 1024 - bytes else { continue }
            count += 1; bytes += text.utf8.count
            results += definitions(in: text, file: url)
        }
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return results }
        var entries = 0
        for case let url as URL in enumerator {
            entries += 1
            guard entries <= 512, count < 128, bytes < 2 * 1024 * 1024 else { break }
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true || (values.isDirectory == true && skip.contains(url.lastPathComponent)) {
                enumerator.skipDescendants(); continue
            }
            guard values.isRegularFile == true, extensions.contains(url.pathExtension.lowercased()),
                  let size = values.fileSize, size <= HDLEditing.limit,
                  size <= 2 * 1024 * 1024 - bytes,
                  DocumentSafety.contains(root, url),
                  seen.insert(url.resolvingSymlinksInPath().standardizedFileURL.path).inserted,
                  let doc = try? DocumentSafety.read(url), doc.data.count <= 2 * 1024 * 1024 - bytes else { continue }
            count += 1; bytes += doc.data.count
            results += definitions(in: doc.text, file: url)
        }
        return results.sorted { ($0.name, $0.file.path, $0.line) < ($1.name, $1.file.path, $1.line) }
    }
}
