import Foundation

/// Lo que un plugin puede entregar y que un debrid sabe resolver.
public struct DebridLink: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case directURL(URL)
    case torrent(infoHash: String, fileIdx: Int?)
  }

  public let kind: Kind

  public init(kind: Kind) { self.kind = kind }

  /// Mapea una fuente de plugin a algo que el debrid pueda ejecutar.
  /// `nil` cuando la entrada no tiene ni URL ni hash válido.
  public static func from(_ entry: StreamEntry) -> DebridLink? {
    if let raw = entry.url, let url = URL(string: raw), url.scheme != nil {
      return DebridLink(kind: .directURL(url))
    }
    if let raw = entry.infoHash, let hash = Magnet.normalizeHash(raw) {
      return DebridLink(kind: .torrent(infoHash: hash, fileIdx: entry.fileIdx))
    }
    return nil
  }
}

/// Un proveedor debrid concreto (Real-Debrid, AllDebrid, Premiumize, TorBox).
///
/// Contrato: `resolve` devuelve una URL HTTPS reproducible y **no** la persiste;
/// las URLs de debrid expiran en horas, así que se piden en el momento de
/// reproducir y nunca se guardan en la base.
public protocol DebridProvider: Sendable {
  var id: String { get }
  var displayName: String { get }
  func resolve(_ link: DebridLink) async throws -> URL
}

public enum DebridError: Error, Equatable, Sendable {
  case unsupportedLink
  case notCached
  case unauthorized
  case rateLimited
  case rejected(String)
}
