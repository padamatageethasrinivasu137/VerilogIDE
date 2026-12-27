import Foundation

/// Native ticks are kept as integers so a waveform can be inspected without
/// a floating point round trip or an assumed time unit.
public struct VCDTrace: Sendable {
    public struct Change: Sendable, Equatable {
        public let tick: UInt64
        public let value: String
    }

    public enum Radix: String, CaseIterable, Sendable {
        case hex = "Hex", binary = "Binary", unsigned = "Unsigned", signed = "Signed"

        public func format(_ value: String, width: Int) -> String {
            guard width > 1, width <= 4096, !value.isEmpty,
                  value.allSatisfy({ "01xz".contains($0) }) else { return value }
            let first = value.first
            let pad: Character = first == "x" ? "x" : (first == "z" ? "z" : "0")
            let bits = String(repeating: String(pad), count: max(0, width - value.count)) + value
            switch self {
            case .binary: return bits
            case .unsigned, .signed:
                guard bits.count <= 64, let n = UInt64(bits, radix: 2) else { return bits }
                if self == .signed, bits.first == "1" {
                    let raw = bits.count == 64 ? n : n | (UInt64.max << bits.count)
                    return String(Int64(bitPattern: raw))
                }
                return String(n)
            case .hex:
                var digits = ""
                var remainder = bits[...]
                while !remainder.isEmpty {
                    let nibble = remainder.suffix(4)
                    if let n = UInt8(nibble, radix: 2) { digits += String(n, radix: 16, uppercase: true) }
                    else if nibble.allSatisfy({ $0 == "z" }) { digits += "Z" }
                    else { digits += "X" }
                    remainder = remainder.dropLast(nibble.count)
                }
                return "0x" + String(digits.reversed())
            }
        }
    }

    public fileprivate(set) var changes: [String: [Change]] = [:]
    /// No complete values may be inferred at or after this time.
    public fileprivate(set) var truncatedAt: UInt64?
    public fileprivate(set) var count = 0
    fileprivate var bytes = 0

    public func value(of signal: VCDVariable, at tick: UInt64) -> String? {
        if let truncatedAt, tick >= truncatedAt { return nil }
        guard let entries = changes[signal.identifierCode] else { return nil }
        var low = 0, high = entries.count
        while low < high {
            let mid = low + (high - low) / 2
            if entries[mid].tick <= tick { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? entries[low - 1].value : nil
    }

    fileprivate mutating func record(code: String, tick: UInt64, value: String, limit: Int) {
        guard truncatedAt == nil else { return }
        // Cap both events and value storage. Keep scanning later timestamps
        // without retaining an incorrect flat line past the preview cutoff.
        guard count < limit, bytes + value.utf8.count <= 4 * 1024 * 1024 else {
            truncatedAt = tick
            return
        }
        let change = Change(tick: tick, value: value)
        if let previous = changes[code]?.last {
            if previous.value == value { return }
            if previous.tick == tick {
                let i = (changes[code]?.count ?? 1) - 1
                changes[code]?[i] = change
                bytes += value.utf8.count - previous.value.utf8.count
                return
            }
        }
        changes[code, default: []].append(change)
        count += 1
        bytes += value.utf8.count
    }
}

/// Tokenize across chunk boundaries. Both long comments and long value streams
/// have fixed memory bounds. Nothing in a file can execute a viewer command.
enum VCDReader {
    static func read(_ url: URL, maxChanges: Int = 100_000,
                     cancelled: () -> Bool = { false }) throws -> VCDInfo {
        guard FileManager.default.fileExists(atPath: url.path) else { throw WaveformError.missing(url) }
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
        guard attributes.isRegularFile == true else { throw WaveformError.invalid("Choose a regular VCD file.") }
        guard let size = attributes.fileSize, size > 0 else { throw WaveformError.empty(url) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var metadata = true, skipping = false, sawTime = false
        var declaration: String?
        var fields: [String] = []
        var scopes: [String] = []
        var variables: [VCDVariable] = []
        var codes = Set<String>()
        var timescale: String?
        var tick: UInt64 = 0
        var pendingVector: String?
        var trace = VCDTrace()
        var nameBytes = 0
        var headerBytes = 0

        func consume(_ token: String) throws {
            if skipping {
                if token == "$end" { skipping = false }
                return
            }
            if metadata {
                headerBytes += token.utf8.count
                guard headerBytes <= 32 * 1024 * 1024 else {
                    throw WaveformError.invalid("The VCD header exceeds the 32 MiB declaration limit.")
                }
                guard let command = declaration else {
                    switch token {
                    case "$timescale", "$scope", "$upscope", "$var", "$enddefinitions":
                        declaration = token
                        fields.removeAll(keepingCapacity: true)
                    case "$comment", "$date", "$version": skipping = true
                    default: throw WaveformError.notVCD(url)
                    }
                    return
                }
                if token != "$end" || (command == "$var" && fields.count == 2) {
                    guard fields.count < 12, token.utf8.count <= 16_384 else { throw WaveformError.notVCD(url) }
                    fields.append(token)
                    return
                }
                declaration = nil
                switch command {
                case "$timescale": timescale = fields.joined()
                case "$scope":
                    guard fields.count >= 2, scopes.count < 128 else { throw WaveformError.notVCD(url) }
                    scopes.append(fields[1])
                case "$upscope":
                    guard !scopes.isEmpty else { throw WaveformError.notVCD(url) }
                    scopes.removeLast()
                case "$var":
                    guard fields.count >= 4, let width = Int(fields[1]), (1...1_048_576).contains(width) else {
                        throw WaveformError.invalid("The VCD contains a malformed signal declaration or width.")
                    }
                    nameBytes += scopes.reduce(fields[3].utf8.count) { $0 + $1.utf8.count + 1 }
                    guard variables.count < 200_000, nameBytes <= 32 * 1024 * 1024 else {
                        throw WaveformError.invalid("Too many VCD signals for the IDE. Reduce the scope of $dumpvars.")
                    }
                    variables.append(VCDVariable(name: fields[3], scopePath: scopes, type: fields[0], width: width,
                        rangeSuffix: fields.dropFirst(4).joined(), identifierCode: fields[2]))
                    codes.insert(fields[2])
                case "$enddefinitions":
                    guard !variables.isEmpty else { throw WaveformError.noVariables(url) }
                    metadata = false
                default: break
                }
                return
            }

            if let pending = pendingVector {
                pendingVector = nil
                guard codes.contains(token) else { throw WaveformError.invalid("Unknown VCD vector identifier.") }
                trace.record(code: token, tick: tick, value: pending, limit: maxChanges)
                return
            }
            guard let first = token.utf8.first else { return }
            switch first {
            case 35: // '#'
                guard let timestamp = UInt64(token.dropFirst()), timestamp >= tick else {
                    throw WaveformError.invalid("VCD timestamps must be nonnegative and in order.")
                }
                tick = timestamp
                sawTime = true
            case 36: // '$'
                if token == "$comment" { skipping = true }
            case 48, 49, 88, 90, 120, 122: // 0, 1, X, Z
                if trace.truncatedAt != nil { return }
                let code = String(token.dropFirst())
                guard codes.contains(code) else { throw WaveformError.invalid("Unknown VCD scalar identifier.") }
                trace.record(code: code, tick: tick, value: token.prefix(1).lowercased(), limit: maxChanges)
            case 66, 98: // binary
                let value = token.dropFirst().lowercased()
                guard !value.isEmpty, value.utf8.allSatisfy({ $0 == 48 || $0 == 49 || $0 == 120 || $0 == 122 }) else {
                    throw WaveformError.invalid("The VCD contains an invalid binary value.")
                }
                pendingVector = value
            case 82, 114, 83, 115: // real or string
                pendingVector = String(token.dropFirst())
            default: throw WaveformError.invalid("Unsupported VCD value record.")
            }
        }

        var carry: [UInt8] = []
        var processed = 0
        while true {
            if cancelled() || Task.isCancelled { throw CancellationError() }
            let data = try file.read(upToCount: 256 * 1024) ?? Data()
            if data.isEmpty { break }
            processed += data.count
            guard processed <= size else { throw WaveformError.invalid("The VCD changed while reading. Try again.") }
            try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                var start = 0
                for i in bytes.indices where bytes[i] <= 32 {
                    if start < i || !carry.isEmpty {
                        if carry.isEmpty { try consume(String(decoding: bytes[start..<i], as: UTF8.self)) }
                        else {
                            carry.append(contentsOf: bytes[start..<i])
                            try consume(String(decoding: carry, as: UTF8.self))
                            carry.removeAll(keepingCapacity: true)
                        }
                    }
                    start = i + 1
                }
                carry.append(contentsOf: bytes[start...])
                if carry.count > 1_048_576 { throw WaveformError.invalid("VCD token exceeds the preview limit.") }
            }
        }
        if !carry.isEmpty { try consume(String(decoding: carry, as: UTF8.self)) }
        guard !metadata, pendingVector == nil, !skipping else { throw WaveformError.notVCD(url) }
        guard sawTime, trace.count > 0 else { throw WaveformError.noData(url) }
        guard processed == size, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate == attributes.contentModificationDate else {
            throw WaveformError.invalid("The VCD changed while reading. Try again.")
        }
        return VCDInfo(url: url, bytes: size, timescale: timescale, variables: variables, endTime: tick, trace: trace)
    }
}
