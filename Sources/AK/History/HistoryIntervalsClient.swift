import Foundation
import CryptoKit

enum HistoryIntervalsError: Error, LocalizedError {
    case missingAPIKey
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Brak klucza API Intervals.icu. Ustaw INTERVALS_ICU_API_KEY w pliku .env (intervals.icu → Settings → Developer Settings → API Key)."
        case .http(let status):
            return "Intervals.icu API HTTP \(status)"
        }
    }
}

protocol HistoryHTTPTransport {
    func perform(_ request: URLRequest) throws -> (Data, HTTPURLResponse)
}

struct HistoryURLSessionTransport: HistoryHTTPTransport {
    func perform(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let semaphore = DispatchSemaphore(value: 0)
        var resultData: Data?
        var resultResponse: URLResponse?
        var resultError: Error?
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: request) { data, response, error in
            resultData = data
            resultResponse = response
            resultError = error
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()
        session.finishTasksAndInvalidate()
        if let error = resultError { throw error }
        guard let data = resultData, let response = resultResponse as? HTTPURLResponse else {
            throw HistoryIntervalsError.http(0)
        }
        return (data, response)
    }
}

protocol HistoryIntervalsDataProvider {
    func getWellness(daysBack: Int) throws -> [[String: Any]]
    func getActivities(daysBack: Int) throws -> [[String: Any]]
    func getActivityDetails(activityId: String) throws -> [String: Any]
    func getPowerCurves(sport: String, daysBack: Int) throws -> Any
    func getPaceCurves(sport: String, daysBack: Int) throws -> Any
    func getCalendarEvents(daysAhead: Int, daysBack: Int) throws -> [[String: Any]]
    func getFitness() throws -> [String: Any]
    func getAthleteProfile() throws -> [String: Any]
}

/// Port of `modules/intervals_icu/client.py` — REST client with file cache,
/// rate-limit handling and retries. Network is only touched when a key is set
/// and a method is called; tests inject a fake provider/transport.
final class HistoryIntervalsClient: HistoryIntervalsDataProvider {
    static let apiBase = "https://intervals.icu/api/v1"
    static let userAgent = "Mozilla/5.0 TriDashboard/1.0"

    let baseURL: String
    let apiKey: String
    let athleteID: String
    let cacheDir: URL
    let cacheTTLShort: TimeInterval
    let cacheTTLLong: TimeInterval
    let transport: HistoryHTTPTransport
    let sleepFn: (TimeInterval) -> Void
    var bypassCache = false

    init(
        apiKey: String? = nil,
        athleteID: String? = nil,
        cacheDir: URL? = nil,
        transport: HistoryHTTPTransport = HistoryURLSessionTransport(),
        cacheTTLShort: TimeInterval = 300,
        cacheTTLLong: TimeInterval = 3600,
        sleepFn: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        let env = ProcessInfo.processInfo.environment
        self.baseURL = HistoryIntervalsClient.apiBase
        self.apiKey = apiKey ?? env["INTERVALS_ICU_API_KEY"] ?? ""
        self.athleteID = athleteID ?? env["INTERVALS_ICU_ATHLETE_ID"] ?? "39505110"
        self.cacheDir = cacheDir ?? HistoryPaths.intervalsCacheDir
        self.cacheTTLShort = cacheTTLShort
        self.cacheTTLLong = cacheTTLLong
        self.transport = transport
        self.sleepFn = sleepFn
    }

    private static func pythonJSON(_ params: [String: String]) -> String {
        if params.isEmpty { return "{}" }
        let body = params.keys.sorted().map { key in
            let value = (params[key] ?? "").replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(key)\": \"\(value)\""
        }.joined(separator: ", ")
        return "{\(body)}"
    }

    private func cacheKey(url: String, params: [String: String]) -> String {
        let raw = url + HistoryIntervalsClient.pythonJSON(params)
        let digest = Insecure.MD5.hash(data: Data(raw.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(16))
    }

    private func cachePath(for key: String) -> URL {
        cacheDir.appendingPathComponent("\(key).json")
    }

    private func readCache(path: URL, ttl: TimeInterval) -> Any? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path.path),
              let attributes = try? fm.attributesOfItem(atPath: path.path),
              let modified = attributes[.modificationDate] as? Date else { return nil }
        let age = Date().timeIntervalSince(modified)
        guard age < ttl else { return nil }
        guard let data = try? Data(contentsOf: path),
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return nil
        }
        return object
    }

    private func writeCache(path: URL, data: Data) {
        try? FileManager.default.createDirectory(
            at: cacheDir, withIntermediateDirectories: true
        )
        try? data.write(to: path, options: .atomic)
    }

    private func request(
        endpoint: String, params: [String: String]? = nil, ttl: TimeInterval? = nil
    ) throws -> Any {
        guard !apiKey.isEmpty else { throw HistoryIntervalsError.missingAPIKey }
        let fullURL = baseURL + endpoint
        var components = URLComponents(string: fullURL)
        let queryParams = params ?? [:]
        if !queryParams.isEmpty {
            components?.queryItems = queryParams.keys.sorted().map {
                URLQueryItem(name: $0, value: queryParams[$0])
            }
        }
        guard let url = components?.url else { throw HistoryIntervalsError.http(0) }
        let key = cacheKey(url: fullURL, params: queryParams)
        let path = cachePath(for: key)
        let effectiveTTL = ttl ?? cacheTTLLong
        if !bypassCache, let cached = readCache(path: path, ttl: effectiveTTL) {
            return cached
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue(HistoryIntervalsClient.userAgent, forHTTPHeaderField: "User-Agent")
        let credentials = Data("API_KEY:\(apiKey)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")

        for attempt in 0..<3 {
            let data: Data
            let response: HTTPURLResponse
            do {
                let result = try transport.perform(request)
                data = result.0
                response = result.1
            } catch {
                if attempt < 2 {
                    sleepFn(pow(2.0, Double(attempt)))
                    continue
                }
                return [String: Any]()
            }

            let status = response.statusCode
            if status == 429 {
                let retryAfter = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30.0
                sleepFn(retryAfter)
                continue
            }
            if status == 401 || status == 403 {
                throw HistoryIntervalsError.http(status)
            }
            if status >= 400 && status < 500 {
                // Other client errors degrade gracefully to "no data".
                return [String: Any]()
            }
            if status < 200 || status >= 300 {
                if attempt < 2 {
                    sleepFn(pow(2.0, Double(attempt)))
                    continue
                }
                return [String: Any]()
            }
            do {
                let object = try JSONSerialization.jsonObject(with: data, options: [])
                writeCache(path: path, data: data)
                return object
            } catch {
                return [String: Any]()
            }
        }
        return [String: Any]()
    }

    // MARK: - Wellness

    func getWellness(daysBack: Int = 90) throws -> [[String: Any]] {
        let now = Date()
        let oldestDate = Calendar.current.date(byAdding: .day, value: -daysBack, to: now) ?? now
        let oldest = HistoryDates.formatLocal(oldestDate, "yyyy-MM-dd")
        let newest = HistoryDates.formatLocal(now, "yyyy-MM-dd")
        let data = try request(
            endpoint: "/athlete/\(athleteID)/wellness",
            params: ["oldest": oldest, "newest": newest],
            ttl: cacheTTLShort
        )
        var records = HistoryJSON.records(data)
        for index in records.indices {
            if let id = HistoryJSON.string(records[index]["id"]), HistoryDates.parseDay(id) != nil {
                records[index]["date"] = String(id.prefix(10))
            }
        }
        return records
    }

    // MARK: - Activities

    func getActivities(daysBack: Int = 90) throws -> [[String: Any]] {
        let now = Date()
        let oldestDate = Calendar.current.date(byAdding: .day, value: -daysBack, to: now) ?? now
        let oldest = HistoryDates.formatLocal(oldestDate, "yyyy-MM-dd") + "T00:00:00"
        let newest = HistoryDates.formatLocal(now, "yyyy-MM-dd") + "T23:59:59"
        let data = try request(
            endpoint: "/athlete/\(athleteID)/activities",
            params: ["oldest": oldest, "newest": newest],
            ttl: cacheTTLShort
        )
        var records = HistoryJSON.records(data)
        for index in records.indices {
            if let raw = HistoryJSON.string(records[index]["start_date_local"]),
               HistoryDates.parseDay(raw) != nil {
                records[index]["date"] = String(raw.prefix(10))
            }
        }
        return records
    }

    func getActivityDetails(activityId: String) throws -> [String: Any] {
        let data = try request(
            endpoint: "/activity/\(activityId)",
            params: ["intervals": "true"],
            ttl: cacheTTLLong
        )
        return HistoryJSON.dict(data)
    }

    // MARK: - Power / Pace Curves

    func getPowerCurves(sport: String = "Ride", daysBack: Int = 180) throws -> Any {
        return try request(
            endpoint: "/athlete/\(athleteID)/power-curves",
            params: ["type": sport, "curves": "1y,90d,42d"],
            ttl: cacheTTLShort
        )
    }

    func getPaceCurves(sport: String = "Run", daysBack: Int = 180) throws -> Any {
        return try request(
            endpoint: "/athlete/\(athleteID)/pace-curves",
            params: ["type": sport, "curves": "1y,90d,42d"],
            ttl: cacheTTLShort
        )
    }

    // MARK: - Calendar / Events

    func getCalendarEvents(daysAhead: Int = 90, daysBack: Int = 30) throws -> [[String: Any]] {
        let now = Date()
        let oldestDate = Calendar.current.date(byAdding: .day, value: -daysBack, to: now) ?? now
        let newestDate = Calendar.current.date(byAdding: .day, value: daysAhead, to: now) ?? now
        let oldest = HistoryDates.formatLocal(oldestDate, "yyyy-MM-dd")
        let newest = HistoryDates.formatLocal(newestDate, "yyyy-MM-dd")
        let data = try request(
            endpoint: "/athlete/\(athleteID)/events",
            params: ["oldest": oldest, "newest": newest],
            ttl: cacheTTLShort
        )
        var records = HistoryJSON.records(data)
        for index in records.indices {
            if let raw = HistoryJSON.string(records[index]["start_date_local"]),
               HistoryDates.parseDay(raw) != nil {
                records[index]["date"] = String(raw.prefix(10))
            }
        }
        return records
    }

    // MARK: - Fitness / Profile

    func getFitness() throws -> [String: Any] {
        let data = try request(
            endpoint: "/athlete/\(athleteID)/fitness", ttl: cacheTTLShort
        )
        return HistoryJSON.dict(data)
    }

    func getAthleteProfile() throws -> [String: Any] {
        let data = try request(
            endpoint: "/athlete/\(athleteID)", ttl: cacheTTLLong
        )
        return HistoryJSON.dict(data)
    }
}
