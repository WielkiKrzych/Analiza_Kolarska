import Foundation

struct XCTestFailure: Error {}

final class XCTestRecorder {
    private static let lock = NSLock()
    private static var failures = 0
    private static var currentTest = ""

    static func beginTest(_ name: String) {
        lock.lock()
        currentTest = name
        lock.unlock()
    }

    static func count() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return failures
    }

    static func record(_ message: String, file: StaticString, line: UInt) {
        lock.lock()
        failures += 1
        let test = currentTest
        lock.unlock()
        let path = "\(file)"
        let location = path.isEmpty ? test : "\(path):\(line)"
        FileHandle.standardError.write(Data("\(location): error: \(message)\n".utf8))
    }
}

func XCTMessage(_ message: String) -> String {
    message.isEmpty ? "" : " - \(message)"
}

@MainActor
open class XCTestCase {
    public required init() {}

    open func setUp() {}
    open func tearDown() {}
    open func setUpWithError() throws { setUp() }
    open func tearDownWithError() throws { tearDown() }
}

func XCTAssertEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs == rhs { return }
        XCTestRecorder.record(
            "XCTAssertEqual failed: (\"\(lhs)\") is not equal to (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertEqual failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertEqual<T: FloatingPoint>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    accuracy: T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs == rhs { return }
        if !lhs.isNaN && !rhs.isNaN && abs(lhs - rhs) <= accuracy { return }
        XCTestRecorder.record(
            "XCTAssertEqual failed: (\"\(lhs)\") is not equal to (\"\(rhs)\") +/- \(accuracy)\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertEqual failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertNotEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs != rhs { return }
        XCTestRecorder.record(
            "XCTAssertNotEqual failed: (\"\(lhs)\") is equal to (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertNotEqual failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertTrue(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        if try expression() { return }
        XCTestRecorder.record("XCTAssertTrue failed\(XCTMessage(message()))", file: file, line: line)
    } catch {
        XCTestRecorder.record(
            "XCTAssertTrue failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertFalse(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        if try !expression() { return }
        XCTestRecorder.record("XCTAssertFalse failed\(XCTMessage(message()))", file: file, line: line)
    } catch {
        XCTestRecorder.record(
            "XCTAssertFalse failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertNil(
    _ expression: @autoclosure () throws -> Any?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let value = try expression()
        if value == nil { return }
        XCTestRecorder.record(
            "XCTAssertNil failed: \"\(String(describing: value!))\"\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertNil failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertNotNil(
    _ expression: @autoclosure () throws -> Any?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let value = try expression()
        if value != nil { return }
        XCTestRecorder.record("XCTAssertNotNil failed\(XCTMessage(message()))", file: file, line: line)
    } catch {
        XCTestRecorder.record(
            "XCTAssertNotNil failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertGreaterThan<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs > rhs { return }
        XCTestRecorder.record(
            "XCTAssertGreaterThan failed: (\"\(lhs)\") is not greater than (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertGreaterThan failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertGreaterThanOrEqual<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs >= rhs { return }
        XCTestRecorder.record(
            "XCTAssertGreaterThanOrEqual failed: (\"\(lhs)\") is not greater than or equal to (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertGreaterThanOrEqual failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertLessThan<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs < rhs { return }
        XCTestRecorder.record(
            "XCTAssertLessThan failed: (\"\(lhs)\") is not less than (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertLessThan failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTAssertLessThanOrEqual<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    do {
        let lhs = try expression1()
        let rhs = try expression2()
        if lhs <= rhs { return }
        XCTestRecorder.record(
            "XCTAssertLessThanOrEqual failed: (\"\(lhs)\") is not less than or equal to (\"\(rhs)\")\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        XCTestRecorder.record(
            "XCTAssertLessThanOrEqual failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
    }
}

func XCTFail(
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTestRecorder.record("failed\(XCTMessage(message))", file: file, line: line)
}

func XCTUnwrap<T>(
    _ expression: @autoclosure () throws -> T?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws -> T {
    let optional: T?
    do {
        optional = try expression()
    } catch {
        XCTestRecorder.record(
            "XCTUnwrap failed: threw error \"\(error)\"\(XCTMessage(message()))",
            file: file, line: line
        )
        throw XCTestFailure()
    }
    guard let value = optional else {
        XCTestRecorder.record(
            "XCTUnwrap failed: expected non-nil value\(XCTMessage(message()))",
            file: file, line: line
        )
        throw XCTestFailure()
    }
    return value
}

func XCTAssertThrowsError<T>(
    _ expression: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ errorHandler: (_ error: Error) -> Void = { _ in }
) {
    do {
        _ = try expression()
        XCTestRecorder.record(
            "XCTAssertThrowsError failed: did not throw error\(XCTMessage(message()))",
            file: file, line: line
        )
    } catch {
        errorHandler(error)
    }
}
