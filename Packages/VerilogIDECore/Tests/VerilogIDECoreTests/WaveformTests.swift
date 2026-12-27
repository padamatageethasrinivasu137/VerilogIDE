import Foundation
import XCTest
@testable import VerilogIDECore

final class WaveformTests: XCTestCase {
    private let header = """
    $comment example $enddefinitions is not a header $end
    $timescale 10 ps $end
    $scope module top $end
    $var reg 1 ! clk $end
    $var wire 8 " data [7:0] $end
    $scope module dut $end
    $var wire 1 ! clock $end
    $var reg 1 # state $end
    $upscope $end $upscope $end
    $enddefinitions $end

    """

    private func inspect(_ content: String, limit: Int = 100_000, cancelled: () -> Bool = { false }) throws -> VCDInfo {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".vcd")
        try Data(content.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try VCDReader.read(url, maxChanges: limit, cancelled: cancelled)
    }

    func testNestedScopesAliasesVectorsAndSameTickValues() throws {
        let trace = try inspect(header + "#0 $dumpvars 0! bx \" 1# $end\r\n#2 1! 0! 1! b0011 \"\n#5 0! 0#\n#11")
        XCTAssertEqual(trace.timescale, "10ps")
        XCTAssertEqual(trace.endTime, 11)
        XCTAssertEqual(trace.orderedVariables.map(\.name), ["clk", "data"])
        XCTAssertEqual(trace.variables.map(\.fullName), ["top.clk", "top.data", "top.dut.clock", "top.dut.state"])
        XCTAssertEqual(trace.variables[1].gtkwaveName, "top.data[7:0]")
        XCTAssertEqual(trace.trace.changes["!"]?.map(\.tick), [0, 2, 5])
        XCTAssertEqual(trace.trace.value(of: trace.variables[2], at: 2), "1")
        XCTAssertEqual(trace.trace.value(of: trace.variables[0], at: 4), "1")
        XCTAssertEqual(trace.trace.value(of: trace.variables[1], at: 1), "x")
        XCTAssertEqual(trace.trace.value(of: trace.variables[3], at: 11), "0")
    }

    func testTimeZeroInvalidFilesSizeBudgetAndCancellation() throws {
        XCTAssertEqual(try inspect(header + "#0\n0!").endTime, 0)
        XCTAssertThrowsError(try inspect(header + "#0\n#10"))
        XCTAssertThrowsError(try inspect(header + "#4 1! #3 0!"))
        XCTAssertThrowsError(try inspect(header + "#18446744073709551616 0!"))
        XCTAssertThrowsError(try inspect(header + "#0 1! b101"))
        XCTAssertThrowsError(try inspect(header + "#0 1! bxyz \""))
        XCTAssertThrowsError(try inspect(header.replacingOccurrences(of: "reg 1", with: "reg -1") + "#0 1!"))
        XCTAssertThrowsError(try inspect(header + "#0 1!", cancelled: { true })) { XCTAssertTrue($0 is CancellationError) }
        let vcd = try inspect(header + "#0 0! #10 1! #15 0! #40 1!", limit: 2)
        XCTAssertEqual(vcd.endTime, 40)
        XCTAssertEqual(vcd.trace.truncatedAt, 15)
        XCTAssertEqual(vcd.trace.value(of: vcd.variables[0], at: 14), "1")
        XCTAssertNil(vcd.trace.value(of: vcd.variables[0], at: 15))
    }

    func testLargeHeaderAndChunkBoundaries() throws {
        let padding = "$comment " + String(repeating: "hello ", count: 1_420_000) + "$end\n"
        let vcd = try inspect(padding + header + "#0 0! #123456 1!")
        XCTAssertGreaterThan(vcd.bytes, 8 * 1024 * 1024)
        XCTAssertEqual(vcd.endTime, 123456)
        XCTAssertEqual(vcd.trace.count, 2)
    }

    func testRadixAndSafeSaveFile() throws {
        XCTAssertEqual(VCDTrace.Radix.hex.format("101011", width: 8), "0x2B")
        XCTAssertEqual(VCDTrace.Radix.hex.format("zzzzxxxx", width: 8), "0xZX")
        XCTAssertEqual(VCDTrace.Radix.binary.format("x", width: 3), "xxx")
        XCTAssertEqual(VCDTrace.Radix.unsigned.format("1111", width: 4), "15")
        XCTAssertEqual(VCDTrace.Radix.signed.format("1111", width: 4), "-1")
        XCTAssertEqual(VCDTrace.Radix.signed.format("1", width: 8), "1")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bad = VCDVariable(name: "x\n[filter]", scopePath: [], type: "wire", width: 1, rangeSuffix: "")
        XCTAssertThrowsError(try WaveformManager.writeSaveFile(vcd: temp, signals: [bad], endTime: 42, to: temp))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
    }
}
