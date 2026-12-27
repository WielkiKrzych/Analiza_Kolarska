import Foundation
import Darwin

private func matches(_ name: String, _ filters: [String]) -> Bool {
    guard !filters.isEmpty else { return true }
    for filter in filters {
        let normalized = filter.replacingOccurrences(of: "/", with: ".")
        if name.localizedCaseInsensitiveContains(normalized) { return true }
    }
    return false
}

@MainActor
func runSuite<T: XCTestCase>(
    _ type: T.Type,
    _ filters: [String],
    _ methods: [(String, @MainActor (T) throws -> Void)]
) -> (executed: Int, failures: Int) {
    let className = String(describing: type)
    var executed = 0
    var failures = 0
    for (methodName, body) in methods {
        let testName = "\(className).\(methodName)"
        guard matches(testName, filters) else { continue }
        executed += 1
        XCTestRecorder.beginTest(testName)
        let before = XCTestRecorder.count()
        let instance = type.init()
        do {
            try instance.setUpWithError()
            try body(instance)
        } catch {
            if !(error is XCTestFailure) {
                XCTestRecorder.record("threw error: \(error)", file: "", line: 0)
            }
        }
        do {
            try instance.tearDownWithError()
        } catch {
            XCTestRecorder.record("tearDown threw error: \(error)", file: "", line: 0)
        }
        if XCTestRecorder.count() == before {
            print("Test Case '\(testName)' passed")
        } else {
            print("Test Case '\(testName)' failed")
            failures += 1
        }
    }
    return (executed: executed, failures: failures)
}

@MainActor
private func runAll(filters: [String]) -> Int32 {
    let results = akRunGeneratedSuites(filters: filters)
    var executed = 0
    var failed = 0
    for result in results {
        executed += result.executed
        failed += result.failures
    }
    if filters.isEmpty && executed != akGeneratedTestCount {
        FileHandle.standardError.write(Data(
            "error: discovered \(akGeneratedTestCount) tests but executed \(executed)\n".utf8
        ))
        return 1
    }
    print("Executed \(executed) tests, with \(failed) failures")
    return (failed == 0 && XCTestRecorder.count() == 0) ? 0 : 1
}

@main
struct AKTestRunner {
    static func main() {
        var filters: [String] = []
        let args = CommandLine.arguments
        var index = 1
        while index < args.count {
            let arg = args[index]
            if arg == "--filter", index + 1 < args.count {
                filters.append(args[index + 1])
                index += 2
            } else if arg.hasPrefix("--filter=") {
                filters.append(String(arg.dropFirst("--filter=".count)))
                index += 1
            } else if arg.hasPrefix("-") {
                index += 1
            } else {
                filters.append(arg)
                index += 1
            }
        }
        let code = MainActor.assumeIsolated {
            runAll(filters: filters)
        }
        Darwin.exit(code)
    }
}
