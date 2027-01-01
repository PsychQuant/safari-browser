import Darwin
import Foundation
import XCTest
@testable import SafariBrowser

final class MCPStdioTests: XCTestCase, @unchecked Sendable {
    // spectra-scenario: mcp-cli-facade / Coalesced input consumption / Coalesced input consumption
    func testManyShortFramesFollowedBySplitExactLimitFrame() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD, maximumFrameBytes: 4096)
        let rows = (0..<700).map { $0 % 5 == 0 ? "" : String($0) }
        pipe.put(rows.joined(separator: "\n") + "\ntail")
        var received = [Data]()
        for _ in rows { received.append(try await reader.next() ?? Data([255])) }
        pipe.put(String(repeating: "a", count: 4092) + "\nend\n")
        pipe.closeWrite()
        let last = try await reader.next()
        let end = try await reader.next()
        let eof = try await reader.next()
        XCTAssertEqual(last, Data(("tail" + String(repeating: "a", count: 4092)).utf8))
        XCTAssertEqual(end, Data("end".utf8))
        XCTAssertNil(eof)
        XCTAssertEqual(received, rows.map { Data($0.utf8) })
        XCTAssertTrue(received.allSatisfy { $0.startIndex == 0 })
        await reader.close()
    }

    private final class Pipe: @unchecked Sendable {
        var readFD: Int32
        var writeFD: Int32
        init() throws {
            var descriptors: [Int32] = [-1, -1]
            guard Darwin.pipe(&descriptors) == 0 else {
                throw MCPStdioError.systemCall("pipe", errno)
            }
            readFD = descriptors[0]
            writeFD = descriptors[1]
        }
        func put(_ string: String) {
            let bytes = Array(string.utf8)
            XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(writeFD, $0.baseAddress, $0.count) }, bytes.count)
        }
        func closeWrite() { if writeFD >= 0 { Darwin.close(writeFD); writeFD = -1 } }
        func closeRead() { if readFD >= 0 { Darwin.close(readFD); readFD = -1 } }
        deinit { closeRead(); closeWrite() }
    }

    func testCoalescedFramesAndCleanEOF() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        pipe.put("first\n\nthird\n")
        pipe.closeWrite()
        let first = try await reader.next()
        let second = try await reader.next()
        let third = try await reader.next()
        let eof = try await reader.next()
        XCTAssertEqual(first, Data("first".utf8))
        XCTAssertEqual(second, Data())
        XCTAssertEqual(third, Data("third".utf8))
        XCTAssertNil(eof)
        await reader.close()
    }

    func testSplitFrameAndExactSizeLimit() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD, maximumFrameBytes: 5)
        let reading = Task { try await reader.next() }
        pipe.put("ab")
        await Task.yield()
        pipe.put("cde\n")
        let frame = try await reading.value
        XCTAssertEqual(frame, Data("abcde".utf8))
        await reader.close()
    }

    func testOversizedFrameFailsWithoutWaitingForNewline() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD, maximumFrameBytes: 4)
        pipe.put("12345")
        do { _ = try await reader.next(); XCTFail("accepted oversized frame") }
        catch { XCTAssertEqual(error as? MCPStdioError, .frameTooLarge) }
        await reader.close()
    }

    func testPartialEOFIsAnError() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        pipe.put("{}")
        pipe.closeWrite()
        do { _ = try await reader.next(); XCTFail("accepted frame without newline") }
        catch { XCTAssertEqual(error as? MCPStdioError, .unterminatedFrame) }
        await reader.close()
    }

    func testCancelledReadDoesNotWaitForInput() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let reading = Task { try await reader.next() }
        reading.cancel()
        do { _ = try await reading.value; XCTFail("cancelled read succeeded") }
        catch { XCTAssertTrue(error is CancellationError) }
        await reader.close()
    }

    func testWriterAddsOnlyOneDelimiterAndPreservesEscapedNewline() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD)
        let payload = Data(#"{"message":"hello\nthere"}"#.utf8)
        try await writer.write(payload)
        let frame = try await reader.next()
        XCTAssertEqual(frame, payload)
        await writer.close()
        pipe.closeWrite()
        let eof = try await reader.next()
        XCTAssertNil(eof)
        await reader.close()
    }

    func testWriterRejectsOversizeAndLiteralNewlineBeforeWriting() async throws {
        let pipe = try Pipe()
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD, maximumFrameBytes: 4)
        do { try await writer.write(Data("abcde".utf8)); XCTFail("accepted oversized frame") }
        catch { XCTAssertEqual(error as? MCPStdioError, .frameTooLarge) }
        do { try await writer.write(Data("a\nb".utf8)); XCTFail("accepted embedded newline") }
        catch { XCTAssertEqual(error as? MCPStdioError, .embeddedNewline) }
        await writer.close()
    }

    func testBrokenOutputPipeBecomesErrorWithoutSIGPIPE() async throws {
        let pipe = try Pipe()
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD)
        pipe.closeRead()
        do { try await writer.write(Data("{}".utf8)); XCTFail("closed pipe accepted output") }
        catch { XCTAssertEqual(error as? MCPStdioError, .systemCall("write", EPIPE)) }
        await writer.close()
    }

    /// The detail comes out of a 256-byte buffer `strerror_r` fills (#393): the system's words, and nothing after them.
    func testASystemCallFailureCarriesTheSystemsWords() {
        for code in [EPIPE, EBADF, ENOENT] {
            XCTAssertEqual(MCPStdioError.systemCall("write", code).errorDescription,
                           "MCP write failed (errno \(code)): \(String(cString: strerror(code))).")
        }
    }

    func testLargeWriteUsesBackpressureAndReaderReassemblesChunks() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD)
        let payload = Data(repeating: 120, count: 512 * 1024)
        let writing = Task { try await writer.write(payload) }
        let frame = try await reader.next()
        try await writing.value
        XCTAssertEqual(frame, payload)
        await writer.close()
        await reader.close()
    }

    func testCancellationStopsWriteBlockedOnBackpressure() async throws {
        let pipe = try Pipe()
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD)
        let writing = Task { try await writer.write(Data(repeating: 120, count: 512 * 1024)) }
        try await Task.sleep(for: .milliseconds(20))
        writing.cancel()
        do { try await writing.value; XCTFail("cancelled write succeeded") }
        catch { XCTAssertTrue(error is CancellationError) }
        await writer.close()
    }

    func testConcurrentWritesNeverInterleaveFrames() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD)
        let first = Data(repeating: 97, count: 128 * 1024)
        let second = Data(repeating: 98, count: 128 * 1024)
        let firstWrite = Task { try await writer.write(first) }
        let secondWrite = Task { try await writer.write(second) }
        let frame1 = try await reader.next()
        let frame2 = try await reader.next()
        try await firstWrite.value
        try await secondWrite.value
        XCTAssertEqual(Set([frame1, frame2]), Set([first, second]))
        await writer.close()
        await reader.close()
    }

    func testConcurrentReadsAreRejectedAndCloseUnblocksOriginalRead() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let firstRead = Task { try await reader.next() }
        try await Task.sleep(for: .milliseconds(20))
        do { _ = try await reader.next(); XCTFail("accepted concurrent reader") }
        catch { XCTAssertEqual(error as? MCPStdioError, .concurrentRead) }
        await reader.close()
        do { _ = try await firstRead.value; XCTFail("closed reader completed normally") }
        catch { XCTAssertEqual(error as? MCPStdioError, .closed) }
    }

    /// How writes ended, in the order they did; nil is a write that went out.
    private final class Endings: @unchecked Sendable {
        private let lock = NSLock(); private var values: [MCPStdioError?] = []
        func add(_ value: MCPStdioError?) { lock.withLock { values.append(value) } }
        var all: [MCPStdioError?] { lock.withLock { values } }
    }

    /// Waits for `condition`, for at most a minute from the call. Nothing depends on how long it takes: the
    /// assertion after it says what is missing.
    private func wait(until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(60)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(2)) }
    }

    func testOutputQueueHasBoundedAdmissionEvenWhenPipeIsBlocked() async throws {
        let pipe = try Pipe()
        let size = 512 * 1024
        let writer = try MCPStdioWriter(fileDescriptor: pipe.writeFD, maximumFrameBytes: size)
        let payload = Data(repeating: 120, count: size), full = 2 * (size + 1)
        let ended = Endings()
        // In tasks of their own: a queue without a bound admits every write, and closing the writer ends them.
        func start(_ frame: Data) {
            Task {
                do { try await writer.write(frame); ended.add(nil) }
                catch { ended.add(error as? MCPStdioError) }
            }
        }
        start(payload)
        start(payload)
        try await wait { writer.queuedBytes >= full || !ended.all.isEmpty }
        XCTAssertEqual(ended.all, [], "two full frames fit")
        XCTAssertEqual(writer.queuedBytes, full)
        XCTAssertEqual(writer.reservedBytes, full)
        for (count, frame) in [(1, payload), (2, Data("{}".utf8))] {
            start(frame)
            try await wait { ended.all.count >= count || writer.reservedBytes > full }
            XCTAssertEqual(ended.all, Array(repeating: .writeQueueFull, count: count), "a frame of \(frame.count) bytes at a full queue")
        }
        // A frame that went out makes room for another one.
        var out = 0, buffer = [UInt8](repeating: 0, count: 65_536)
        while out < size + 1 {
            let count = Darwin.read(pipe.readFD, &buffer, min(buffer.count, size + 1 - out))
            guard count > 0 else { return XCTFail("the pipe gave \(count), errno \(errno)") }
            out += count
        }
        try await wait { ended.all.count >= 3 }
        XCTAssertEqual(ended.all, [.writeQueueFull, .writeQueueFull, nil], "the first frame went out")
        XCTAssertEqual(writer.queuedBytes, size + 1)
        start(payload)
        try await wait { writer.queuedBytes >= full }
        XCTAssertEqual(writer.queuedBytes, full)
        await writer.close()
        try await wait { ended.all.count >= 5 }
        XCTAssertEqual(ended.all, [.writeQueueFull, .writeQueueFull, nil, .closed, .closed], "closing ends the two blocked frames")
        XCTAssertEqual(writer.reservedBytes, 0, "a write that ended gives its place back")
        _ = pipe
    }

    func testFramingPreservesNonUTF8ForProtocolLayerValidation() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD)
        let raw: [UInt8] = [0xff, 0, 10]
        XCTAssertEqual(raw.withUnsafeBytes { Darwin.write(pipe.writeFD, $0.baseAddress, $0.count) }, raw.count)
        let frame = try await reader.next()
        XCTAssertEqual(frame, Data([0xff, 0]))
        await reader.close()
    }

    func testCoalescedOversizedSecondFrameDoesNotLoseFirstFrame() async throws {
        let pipe = try Pipe()
        let reader = try MCPStdioReader(fileDescriptor: pipe.readFD, maximumFrameBytes: 4)
        pipe.put("ok\n12345\n")
        let first = try await reader.next()
        XCTAssertEqual(first, Data("ok".utf8))
        do { _ = try await reader.next(); XCTFail("oversized second frame accepted") }
        catch { XCTAssertEqual(error as? MCPStdioError, .frameTooLarge) }
        await reader.close()
    }

    func testInvalidDescriptorsAndLimitsFailAtInitialization() throws {
        XCTAssertThrowsError(try MCPStdioReader(fileDescriptor: -1))
        XCTAssertThrowsError(try MCPStdioWriter(fileDescriptor: -1))
        let pipe = try Pipe()
        for limit in [0, -1, Int.max] {
            XCTAssertThrowsError(try MCPStdioReader(fileDescriptor: pipe.readFD, maximumFrameBytes: limit))
            XCTAssertThrowsError(try MCPStdioWriter(fileDescriptor: pipe.writeFD, maximumFrameBytes: limit))
        }
    }
}
