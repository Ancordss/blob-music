import Foundation

public struct DebridRequest: Sendable {
  public let method: String
  public let url: URL
  public let headers: [String: String]
  public let body: Data?

  public init(method: String, url: URL, headers: [String: String] = [:], body: Data? = nil) {
    self.method = method
    self.url = url
    self.headers = headers
    self.body = body
  }

  /// Cuerpo `application/x-www-form-urlencoded` a partir de pares ordenados.
  public static func form(_ fields: [(String, String)]) -> Data {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&=+")
    return fields
      .map { key, value in
        let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return "\(key)=\(encoded)"
      }
      .joined(separator: "&")
      .data(using: .utf8) ?? Data()
  }
}

public struct DebridResponse: Sendable {
  public let status: Int
  public let data: Data

  public init(status: Int, data: Data) {
    self.status = status
    self.data = data
  }

  public var isSuccess: Bool { (200..<300).contains(status) }
}

/// Transporte HTTP inyectable. Los tests usan un doble con respuestas
/// guionizadas; la app usa `URLSession`.
public protocol DebridHTTP: Sendable {
  func send(_ request: DebridRequest) async throws -> DebridResponse
}

public struct URLSessionDebridHTTP: DebridHTTP {
  private let session: URLSession

  public init(session: URLSession = .shared) { self.session = session }

  public func send(_ request: DebridRequest) async throws -> DebridResponse {
    var urlRequest = URLRequest(url: request.url, timeoutInterval: 15)
    urlRequest.httpMethod = request.method
    urlRequest.httpBody = request.body
    for (key, value) in request.headers {
      urlRequest.setValue(value, forHTTPHeaderField: key)
    }
    let (data, response) = try await session.data(for: urlRequest)
    return DebridResponse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
  }
}
