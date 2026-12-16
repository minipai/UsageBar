import Foundation
import SQLite3

func goUsage() -> [Meter] {
    guard let key = goKey(), let data = fetchGoUsage(key: key) else { return [] }
    return parseGoUsage(data)
}

func parseGoUsage(_ data: Data) -> [Meter] {
    guard let response = try? JSONDecoder().decode(GoResponse.self, from: data) else { return [] }
    let windows = [
        (response.usage.rolling, 300),
        (response.usage.weekly, 10080),
        (response.usage.monthly, 43200),
    ]
    return windows.compactMap { window, minutes in
        guard let window else { return nil }
        let reset = parseReset(window.resetsAt, description: nil)
        return Meter(minutes: minutes, used: window.percent, reset: reset)
    }
}

private func goKey() -> String? {
    let path = NSHomeDirectory() + "/.local/share/opencode/opencode.db"
    var db: OpaquePointer?
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        if let db { sqlite3_close(db) }
        return nil
    }
    defer { sqlite3_close(db) }

    let sql =
        "select json_extract(value,'$.key') from credential where integration_id='opencode-go' and active=1 limit 1"
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else {
        return nil
    }
    let key = String(cString: text)
    return key.isEmpty ? nil : key
}

private func fetchGoUsage(key: String) -> Data? {
    guard let url = URL(string: "https://opencode.ai/inference/go/v1/usage") else { return nil }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 15
    configuration.urlCache = nil
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.httpMethod = "GET"
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    let session = URLSession(
        configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let semaphore = DispatchSemaphore(value: 0)
    var payload: Data?
    let task = session.dataTask(with: request) { data, response, error in
        defer { semaphore.signal() }
        guard error == nil, let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
        payload = data
    }
    task.resume()
    guard semaphore.wait(timeout: .now() + 20) == .success else {
        task.cancel()
        return nil
    }
    return payload
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct GoResponse: Decodable {
    let usage: GoUsage
}

private struct GoUsage: Decodable {
    let rolling, weekly, monthly: GoWindow?
}

private struct GoWindow: Decodable {
    let percent: Double
    let resetsAt: String?
}
