import Foundation

/// Client for the app's own REST endpoints, authenticated with the session bearer token.
nonisolated final class APIClient: Sendable {
    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = APIConfiguration.baseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func send<Response: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: (some Encodable & Sendable)? = String?.none,
        token: String? = nil
    ) async throws(APIError) -> Response {
        let data = try await perform(method, path, query: query, body: body, token: token)
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw .server(status: 200, code: "DECODING_FAILED")
        }
    }

    func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: (some Encodable & Sendable)? = String?.none,
        token: String? = nil
    ) async throws(APIError) {
        _ = try await perform(method, path, query: query, body: body, token: token)
    }

    /// Sends raw bytes, such as a photo, to an API endpoint and decodes its JSON response.
    func send<Response: Decodable>(
        _ method: String,
        _ path: String,
        data: Data,
        contentType: String,
        token: String? = nil
    ) async throws(APIError) -> Response {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = data
        let response = try await validate(request)
        do {
            return try Self.decoder.decode(Response.self, from: response)
        } catch {
            throw .server(status: 200, code: "DECODING_FAILED")
        }
    }

    /// Uploads straight to storage through a presigned URL, so no bearer token is sent.
    func upload(_ data: Data, to url: URL, contentType: String) async throws(APIError) {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        try await validate(request, upload: data)
    }

    func upload(fileAt fileURL: URL, to url: URL, contentType: String) async throws(APIError) {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let urlResponse: URLResponse
        do {
            (_, urlResponse) = try await session.upload(for: request, fromFile: fileURL)
        } catch {
            throw .network
        }
        guard let response = urlResponse as? HTTPURLResponse else { throw .network }
        guard (200..<300).contains(response.statusCode) else {
            throw APIError(status: response.statusCode, response: nil)
        }
    }

    private func perform(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: (some Encodable & Sendable)?,
        token: String?
    ) async throws(APIError) -> Data {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw .validation }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            do {
                request.httpBody = try JSONEncoder().encode(body)
            } catch {
                throw .server(status: 0, code: "ENCODING_FAILED")
            }
        }
        return try await validate(request)
    }

    @discardableResult
    private func validate(_ request: URLRequest, upload: Data? = nil) async throws(APIError) -> Data {
        let data: Data
        let urlResponse: URLResponse
        do {
            if let upload {
                (data, urlResponse) = try await session.upload(for: request, from: upload)
            } else {
                (data, urlResponse) = try await session.data(for: request)
            }
        } catch {
            throw .network
        }
        guard let response = urlResponse as? HTTPURLResponse else { throw .network }
        guard (200..<300).contains(response.statusCode) else {
            throw APIError(status: response.statusCode, response: try? Self.decoder.decode(APIErrorResponse.self, from: data))
        }
        return data
    }

    static let decoder = AuthClient.decoder
}
