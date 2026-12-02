import Foundation

enum APIError: Error, Equatable {
    case notConfigured
    case offline
    case http(Int, String?)
}

struct APIClient {
    var baseURL: URL
    var token: String
    var session: URLSession = .shared

    private func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                         timeout: TimeInterval = 15) throws -> URLRequest {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw APIError.notConfigured }
        comps.path = path
        comps.queryItems = query.isEmpty ? nil : query
        guard let url = comps.url else { throw APIError.notConfigured }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body { r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return r
    }

    private func run(_ r: URLRequest) async throws -> Data {
        do {
            let (data, resp) = try await session.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { throw APIError.http(code, detail(from: data)) }
            return data
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.offline  // no route to the Mac: show cached data instead
        }
    }

    /// FastAPI error bodies look like {"detail": "..."}; surface that instead of a bare status code.
    private func detail(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let obj = json as? [String: Any] else { return nil }
        return obj["detail"] as? String
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try makeDecoder().decode(T.self, from: try await run(try request("GET", path, query: query)))
    }

    func send(_ method: String, _ path: String, json: [String: Any]? = nil) async throws {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        _ = try await run(try request(method, path, body: body))
    }

    /// A POST that returns a body (ask), unlike send.
    func post<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: json)
        return try makeDecoder().decode(T.self, from: try await run(try request("POST", path, body: body, timeout: 40)))
    }

    /// POST /sync/all runs every source on the host, so it gets a long timeout.
    func sync() async throws -> [String: [String: AnyHashable]] {
        let data = try await run(try request("POST", "/sync/all", timeout: 120))
        return (try JSONSerialization.jsonObject(with: data) as? [String: [String: AnyHashable]]) ?? [:]
    }

    func getData(_ path: String) async throws -> Data {
        try await run(try request("GET", path))
    }
}
