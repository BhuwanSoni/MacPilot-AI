import Foundation

enum NetworkError: LocalizedError {
    case invalidURL
    case invalidResponse
    case status(Int, String?)
    case emptyBody
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "The service URL is invalid."
        case .invalidResponse: return "The server returned an invalid response."
        case .status(let code, let detail):
            return "Server returned HTTP \(code)\(detail.map { ": \($0)" } ?? ".")"
        case .emptyBody: return "The server returned an empty response."
        case .decoding(let detail): return "Could not read the server response: \(detail)"
        }
    }
}

final class NetworkClient {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = request.timeoutInterval > 0 ? request.timeoutInterval : 20
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue("MacPilotDesktop/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data.prefix(500), encoding: .utf8)
            throw NetworkError.status(http.statusCode, detail)
        }
        return (data, http)
    }

    func json<T: Decodable>(_ type: T.Type, from request: URLRequest, decoder: JSONDecoder = JSONDecoder()) async throws -> T {
        let (data, _) = try await data(for: request)
        guard !data.isEmpty else { throw NetworkError.emptyBody }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw NetworkError.decoding(error.localizedDescription)
        }
    }
}

extension URLRequest {
    static func get(_ urlString: String, headers: [String: String] = [:]) throws -> URLRequest {
        guard let url = URL(string: urlString) else { throw NetworkError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }
}
