import Foundation

public enum PortDirection: String, Codable, Sendable { case input, output, inOut = "inout" }

public struct VerilogPort: Hashable, Codable, Sendable {
    public var name: String
    public var direction: PortDirection
    public var range: String?        // e.g. "[7:0]" exactly as written
    public var width: Int?           // nil when the range is not a plain numeric range
    public var isClockLike: Bool { let n = name.lowercased(); return n.contains("clk") || n.contains("clock") }
    public var isResetLike: Bool { let n = name.lowercased(); return n.contains("rst") || n.contains("reset") }
    public var isActiveLowReset: Bool {
        let n = name.lowercased()
        return isResetLike && (n.hasSuffix("n") || n.hasSuffix("_b") || n.hasPrefix("n") || n.contains("_n"))
    }
    public init(name: String, direction: PortDirection, range: String?, width: Int?) {
        self.name = name; self.direction = direction; self.range = range; self.width = width
    }
}

public struct VerilogModule: Hashable, Sendable {
    public var name: String
    public var file: URL
    public var line: Int
    public var ports: [VerilogPort]
    public var body: String                 // comment-stripped text after the header
    public var hasInitial: Bool
    public var hasDumpfile: Bool
    public var hasDumpvars: Bool
    public var hasFinish: Bool
    public var dumpfileName: String?
    public var packageRefs: Set<String>
    public var instantiated: [String] = []  // project modules this module instantiates (filled by SourceIndex)
}

public struct ParsedFile: Sendable {
    public var url: URL
    public var modules: [VerilogModule]
    public var packages: [String]
    public var includes: [String]
    public var packageReferences = Set<String>()
}

public enum VerilogParser {
    /// Removes `//` and `/* */` comments while keeping newlines (so line numbers survive) and string literals.
    public static func stripComments(_ s: String) -> String {
        let b = Array(s.utf8); let n = b.count
        var out = [UInt8](); out.reserveCapacity(n)
        var i = 0
        while i < n {
            let c = b[i]
            if c == 0x22 { // string literal
                out.append(c); i += 1
                while i < n {
                    let d = b[i]; out.append(d); i += 1
                    if d == 0x5C, i < n { out.append(b[i]); i += 1 }
                    else if d == 0x22 || d == 0x0A { break }
                }
            } else if c == 0x2F, i + 1 < n, b[i + 1] == 0x2F {
                while i < n, b[i] != 0x0A, b[i] != 0x0D { i += 1 }
            } else if c == 0x2F, i + 1 < n, b[i + 1] == 0x2A {
                out.append(32)
                i += 2
                while i < n {
                    if b[i] == 0x2A, i + 1 < n, b[i + 1] == 0x2F { i += 2; break }
                    if b[i] == 0x0A || b[i] == 0x0D { out.append(b[i]) }
                    i += 1
                }
            } else { out.append(c); i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func skipBalanced(_ c: [Character], _ start: Int) -> Int {
        var depth = 0, i = start
        while i < c.count {
            if c[i] == "(" { depth += 1 } else if c[i] == ")" { depth -= 1; if depth == 0 { return i + 1 } }
            i += 1
        }
        return c.count
    }

    static func portListText(header: String) -> String? {
        let c = Array(header); var i = 0
        while i < c.count, c[i].isWhitespace { i += 1 }
        if i < c.count, c[i] == "#" {
            i += 1
            while i < c.count, c[i] != "(" { i += 1 }
            i = skipBalanced(c, i)
        }
        while i < c.count, c[i] != "(" { i += 1 }
        guard i < c.count else { return nil }
        let end = skipBalanced(c, i)
        guard end - 1 > i + 1 else { return "" }
        return String(c[(i + 1)..<(end - 1)])
    }

    static func splitTopLevel(_ s: String) -> [String] {
        var parts: [String] = [], cur = "", depth = 0
        for ch in s {
            if "([{".contains(ch) { depth += 1 } else if ")]}".contains(ch) { depth -= 1 }
            if ch == "," && depth == 0 { parts.append(cur); cur = "" } else { cur.append(ch) }
        }
        if !cur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(cur) }
        return parts
    }

    static func width(of range: String?) -> Int? {
        guard let range, let m = regexMatches(#"\[\s*(-?\d+)\s*:\s*(-?\d+)\s*\]"#, in: range, options: []).first,
              let a = Int(m[1]), let b = Int(m[2]) else { return nil }
        let (distance, overflow) = max(a, b).subtractingReportingOverflow(min(a, b))
        return overflow || distance == Int.max ? nil : distance + 1
    }

    static func parsePorts(header: String, body: String) -> [VerilogPort] {
        guard let list = portListText(header: header) else { return [] }
        let items = splitTopLevel(list).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let itemRe = #"^(?:(input|output|inout)\b\s*)?(?:(?:wire|reg|logic|var|tri|signed|unsigned)\b\s*)*(\[[^\]]*\])?\s*(?:(?:signed|unsigned)\s+)?([A-Za-z_][A-Za-z0-9_$]*)\s*(?:\[[^\]]*\])?\s*(?:=.*)?$"#
        var ports: [VerilogPort] = []
        var lastDir: PortDirection?, lastRange: String?
        var plainNames: [String] = []
        for item in items {
            guard let m = regexMatches(itemRe, in: item, options: []).first else { continue }
            if !m[1].isEmpty {
                lastDir = PortDirection(rawValue: m[1]); lastRange = m[2].isEmpty ? nil : m[2]
                ports.append(VerilogPort(name: m[3], direction: lastDir!, range: lastRange, width: width(of: lastRange)))
            } else if let d = lastDir {
                let r = m[2].isEmpty ? lastRange : m[2]
                ports.append(VerilogPort(name: m[3], direction: d, range: r, width: width(of: r)))
            } else { plainNames.append(m[3]) }
        }
        // Non-ANSI style: directions are declared in the body.
        if ports.isEmpty && !plainNames.isEmpty {
            let declRe = #"\b(input|output|inout)\b\s*(?:(?:wire|reg|logic|signed|unsigned|tri)\b\s*)*(\[[^\]]*\])?\s*((?:[A-Za-z_][A-Za-z0-9_$]*\s*,?\s*)+);"#
            var found: [String: VerilogPort] = [:]
            for m in regexMatches(declRe, in: body, options: []) {
                let dir = PortDirection(rawValue: m[1]) ?? .input
                for name in m[3].split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init) where plainNames.contains(name) {
                    found[name] = VerilogPort(name: name, direction: dir, range: m[2].isEmpty ? nil : m[2], width: width(of: m[2].isEmpty ? nil : m[2]))
                }
            }
            ports = plainNames.compactMap { found[$0] }
        }
        return ports
    }

    private static let strings = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\r\n])*"?"#)
    static func maskingStrings(_ text: String) -> String {
        let result = NSMutableString(string: text)
        for match in strings.matches(in: text, range: NSRange(location: 0, length: result.length)).reversed() {
            result.replaceCharacters(in: match.range, with: String(repeating: " ", count: match.range.length))
        }
        return result as String
    }

    public static func parse(text: String, url: URL) -> ParsedFile {
        let clean = stripComments(text)
        let code = maskingStrings(clean)
        let map = EditorLineMap(clean)
        let ns = clean as NSString
        let full = NSRange(location: 0, length: ns.length)
        var modules: [VerilogModule] = []
        if let headRe = try? NSRegularExpression(pattern: #"\b(?:macromodule|module)\s+(?:automatic\s+|static\s+)?([A-Za-z_][A-Za-z0-9_$]*)"#),
           let endRe = try? NSRegularExpression(pattern: #"\bendmodule\b"#) {
            let heads = headRe.matches(in: code, range: full)
            let ends = endRe.matches(in: code, range: full)
            for h in heads {
                guard let e = ends.first(where: { $0.range.location > h.range.location }) else { continue }
                let nameRange = h.range(at: 1)
                let innerStart = NSMaxRange(nameRange)
                guard e.range.location >= innerStart else { continue }
                let inner = ns.substring(with: NSRange(location: innerStart, length: e.range.location - innerStart))
                let chars = Array(inner)
                var depth = 0, headerEnd = chars.count
                for (i, ch) in chars.enumerated() {
                    if ch == "(" { depth += 1 } else if ch == ")" { depth -= 1 }
                    else if ch == ";" && depth == 0 { headerEnd = i; break }
                }
                let header = String(chars[0..<headerEnd])
                let body = headerEnd + 1 <= chars.count ? String(chars[min(headerEnd + 1, chars.count)...]) : ""
                let line = map.position(at: h.range.location).line
                let masked = maskingStrings(body)
                let dump = regexMatches(#"\$dumpfile\s*\(\s*"([^"]*)""#, in: body, options: []).first?[1]
                let pkgs = Set(regexMatches(#"\b([A-Za-z_]\w*)::"#, in: maskingStrings(inner), options: []).map { $0[1] })
                modules.append(VerilogModule(
                    name: ns.substring(with: nameRange), file: url, line: line,
                    ports: parsePorts(header: header, body: body), body: body,
                    hasInitial: masked.range(of: #"\binitial\b"#, options: .regularExpression) != nil,
                    hasDumpfile: masked.contains("$dumpfile"), hasDumpvars: masked.contains("$dumpvars"),
                    hasFinish: masked.contains("$finish"), dumpfileName: dump, packageRefs: pkgs))
            }
        }
        let packages = regexMatches(#"\bpackage\s+([A-Za-z_]\w*)\s*;"#, in: code, options: []).map { $0[1] }
        let includes = regexMatches(#"`include\s+"([^"]+)""#, in: clean, options: []).map { $0[1] }
        let refs = Set(regexMatches(#"\b([A-Za-z_]\w*)::"#, in: code, options: []).map { $0[1] })
        return ParsedFile(url: url, modules: modules, packages: packages, includes: includes, packageReferences: refs)
    }
}

public struct DependencyResult: Sendable {
    public var files: [URL]          // compile order: packages first
    public var includeDirs: [URL]
    public var warnings: [String]
}

/// Parsed view of every HDL file in a project folder.
public struct SourceIndex: Sendable {
    public static let hdlExtensions: Set<String> = ["v", "sv", "vh", "svh"]
    public static let compileExtensions: Set<String> = ["v", "sv"]
    public var root: URL
    public var files: [URL: ParsedFile] = [:]
    public var modules: [String: [VerilogModule]] = [:]
    public var packageFiles: [String: URL] = [:]

    public init(root: URL) { self.root = root }

    /// Resolve an HDL project without indexing unrelated sibling projects. With no
    /// opened workspace, only infer a parent from a conventional source/test layout.
    public static func projectRoot(for url: URL, workspaceRoots: [URL]) -> URL {
        let fm = FileManager.default
        let file = url.standardizedFileURL
        var directory: ObjCBool = false
        let start = fm.fileExists(atPath: file.path, isDirectory: &directory) && directory.boolValue
            ? file : file.deletingLastPathComponent()
        // Foundation directory enumeration may return a different spelling of
        // the same path on macOS (/var versus /private/var, for example).
        // Compare physical paths but retain the caller's project URL spelling.
        func contains(_ root: URL, _ child: URL) -> Bool {
            let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
            let childPath = child.resolvingSymlinksInPath().standardizedFileURL.path
            return childPath == rootPath || childPath.hasPrefix(rootPath == "/" ? "/" : rootPath + "/")
        }
        let boundary = workspaceRoots.map(\.standardizedFileURL)
            .filter { contains($0, file) }.max { $0.pathComponents.count < $1.pathComponents.count }
        let sources: Set<String> = ["src", "rtl", "hdl", "design", "source", "sources"]
        let tests: Set<String> = ["testbench", "testbenches", "tb", "test", "tests", "bench", "benches"]
        func normalized(_ name: String) -> String {
            name.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        var current = start
        for _ in 0..<32 {
            if let boundary, !contains(boundary, current) { break }
            if current.path == "/" || current.path == NSHomeDirectory() { break }
            let dirs = (try? fm.contentsOfDirectory(at: current, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let children = dirs.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            let hasSources = children.contains { sources.contains(normalized($0.lastPathComponent)) }
            let hasTests = children.contains { tests.contains(normalized($0.lastPathComponent)) }
            // Without a workspace, require the opened file to belong to one of
            // the conventional directories, not merely to some distant ancestor.
            let belongs = children.contains { (sources.contains(normalized($0.lastPathComponent)) || tests.contains(normalized($0.lastPathComponent))) && contains($0, file) }
            if hasSources && hasTests && (boundary != nil || belongs) { return current }
            if let boundary, contains(current, boundary) { break }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return boundary ?? start
    }

    /// True for a direct or transitive instantiation, not merely a filename match.
    public func instantiates(_ target: String, from module: VerilogModule) -> Bool {
        var visited: Set<String> = [module.name]
        var pending = module.instantiated
        while let name = pending.popLast() {
            if name == target { return true }
            guard visited.insert(name).inserted else { continue }
            pending += modules[name]?.flatMap(\.instantiated) ?? []
        }
        return false
    }

    public static func build(root: URL) -> SourceIndex {
        var idx = SourceIndex(root: root)
        let skip: Set<String> = ["build", "simulation", ".fpga", ".git", "node_modules", "reports", ".build", "DerivedData"]
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return idx }
        for case let url as URL in en {
            if Task.isCancelled { return idx }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir { if skip.contains(url.lastPathComponent) { en.skipDescendants() }; continue }
            guard hdlExtensions.contains(url.pathExtension.lowercased()),
                  let text = try? DocumentSafety.read(url).text else { continue }
            let std = url.standardizedFileURL
            idx.files[std] = VerilogParser.parse(text: text, url: std)
        }
        idx.finalize()
        return idx
    }

    /// Rebuilds name tables and instantiation edges.
    public mutating func finalize() {
        modules = [:]; packageFiles = [:]
        for (_, f) in files {
            for m in f.modules { modules[m.name, default: []].append(m) }
            for p in f.packages { packageFiles[p] = f.url }
        }
        for key in modules.keys { modules[key]?.sort { $0.file.path < $1.file.path } }
        let names = Array(modules.keys)
        for (url, f) in files {
            if Task.isCancelled { return }
            var updated = f
            for i in updated.modules.indices {
                let body = VerilogParser.maskingStrings(updated.modules[i].body)
                updated.modules[i].instantiated = names.filter { n in
                    n != updated.modules[i].name && body.contains(n) &&
                    body.range(of: "(?<![\\w$.`])\(NSRegularExpression.escapedPattern(for: n))\\s*(?:#\\s*\\([^;]*?\\))?\\s*[A-Za-z_]\\w*\\s*(?:\\[[^\\]]*\\])?\\s*\\(",
                               options: .regularExpression) != nil
                }.sorted()
            }
            files[url] = updated
        }
        // refresh table with instantiation edges
        modules = [:]
        for (_, f) in files { for m in f.modules { modules[m.name, default: []].append(m) } }
        for key in modules.keys { modules[key]?.sort { $0.file.path < $1.file.path } }
    }

    public func module(named n: String) -> VerilogModule? { modules[n]?.first }
    public var allModuleNames: [String] { modules.keys.sorted() }

    public func dependencies(of top: String) -> DependencyResult? {
        guard modules[top]?.first != nil else { return nil }
        var visited = Set<String>(), queue = [top]
        var fileSet = Set<URL>(), warnings: [String] = []
        while let name = queue.popLast() {
            guard visited.insert(name).inserted, let defs = modules[name], let m = defs.first else { continue }
            if defs.count > 1 {
                warnings.append("Module '\(name)' is defined in \(defs.count) files; using \(relativePath(m.file, to: root)).")
            }
            fileSet.insert(m.file)
            queue += m.instantiated
            for p in m.packageRefs { if let pf = packageFiles[p] { fileSet.insert(pf) } }
        }
        // Dependencies of imported packages must precede their consumers.
        var pkgFiles: [URL] = []
        var seen = Set<URL>()
        var stack = fileSet.sorted { $0.path > $1.path }.map { ($0, false) }
        while let (url, exiting) = stack.popLast() {
            guard let parsed = files[url] else { continue }
            if exiting {
                if !parsed.packages.isEmpty { pkgFiles.append(url) }
                continue
            }
            guard seen.insert(url).inserted else { continue }
            stack.append((url, true))
            for name in parsed.packageReferences.sorted(by: >) {
                if let dependency = packageFiles[name] { stack.append((dependency, false)) }
            }
        }
        let others = fileSet.subtracting(pkgFiles).sorted { $0.path < $1.path }
        let ordered = pkgFiles + others
        var dirs: [URL] = []
        func addDir(_ u: URL) { let d = u.standardizedFileURL; if !dirs.contains(d) { dirs.append(d) } }
        let headers = files.keys.filter { ["vh", "svh"].contains($0.pathExtension.lowercased()) }
        for f in ordered {
            addDir(f.deletingLastPathComponent())
            for inc in files[f]?.includes ?? [] {
                if let h = headers.first(where: { $0.lastPathComponent == (inc as NSString).lastPathComponent }) { addDir(h.deletingLastPathComponent()) }
            }
        }
        return DependencyResult(files: ordered, includeDirs: dirs, warnings: warnings)
    }
}
