import Foundation

/// Magnet de BitTorrent, reducido a lo que un proveedor debrid necesita:
/// el info hash, el nombre de despliegue y los trackers.
///
/// Acepta `urn:btih:` en hex (40) y en base32 (32). Cualquier otra cosa
/// devuelve `nil` en lugar de propagar un hash inválido a la API del debrid.
public struct Magnet: Hashable, Sendable {
  public let infoHash: String   // hex minúsculas, 40 caracteres
  public let displayName: String?
  public let trackers: [String]

  public init(infoHash: String, displayName: String? = nil, trackers: [String] = []) {
    self.infoHash = infoHash
    self.displayName = displayName
    self.trackers = trackers
  }

  public static func parse(_ raw: String) -> Magnet? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.lowercased().hasPrefix("magnet:?") else { return nil }

    var hash: String?
    var name: String?
    var trackers: [String] = []

    for pair in trimmed.dropFirst("magnet:?".count).split(separator: "&") {
      let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2 else { continue }
      let key = parts[0].lowercased()
      let value = String(parts[1]).removingPercentEncoding ?? String(parts[1])

      switch key {
      case "xt":
        if value.lowercased().hasPrefix("urn:btih:") {
          hash = normalizeHash(String(value.dropFirst("urn:btih:".count)))
        }
      case "dn":
        name = value
      case "tr":
        trackers.append(value)
      default:
        continue
      }
    }

    guard let hash else { return nil }
    return Magnet(infoHash: hash, displayName: name, trackers: trackers)
  }

  /// Hex de 40 o base32 de 32; devuelve hex minúsculas de 40 o `nil`.
  public static func normalizeHash(_ raw: String) -> String? {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if value.count == 40, value.allSatisfy({ $0.isHexDigit }) { return value }
    if value.count == 32 { return base32ToHex(value) }
    return nil
  }

  static func base32ToHex(_ value: String) -> String? {
    let alphabet = "abcdefghijklmnopqrstuvwxyz234567"
    var bits = 0
    var acc = 0
    var bytes: [UInt8] = []

    for character in value {
      guard let index = alphabet.firstIndex(of: character) else { return nil }
      acc = (acc << 5) | alphabet.distance(from: alphabet.startIndex, to: index)
      bits += 5
      if bits >= 8 {
        bits -= 8
        bytes.append(UInt8((acc >> bits) & 0xFF))
      }
    }

    guard bytes.count >= 20 else { return nil }
    return bytes.prefix(20).map { String(format: "%02x", $0) }.joined()
  }
}
