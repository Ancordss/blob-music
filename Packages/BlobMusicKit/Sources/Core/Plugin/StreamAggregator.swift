import Foundation

/// Una fuente ya ordenada, con el plugin que la propuso y su tier si lo declaró.
public struct StreamCandidate: Hashable, Sendable {
  public let pluginId: String
  public let entry: StreamEntry
  public let tier: QualityTier?

  public init(pluginId: String, entry: StreamEntry, tier: QualityTier?) {
    self.pluginId = pluginId
    self.entry = entry
    self.tier = tier
  }

  /// Etiqueta para la UI. Sin `quality` declarado no se inventa un formato.
  public var label: String {
    guard let quality = entry.quality else { return entry.name ?? "fuente sin metadatos" }
    if let tier = self.tier { return tier.label }
    return "\(quality.codec.uppercased()) \(quality.bitrateKbps ?? 0)"
  }
}

/// Convierte la salida de N plugins en una sola lista ordenada.
///
/// Reglas, en orden: tier declarado según la Quality Ladder; sin tier, al final;
/// luego bitrate, luego tamaño; luego id de plugin y URL para que el orden sea
/// determinista entre ejecuciones.
public enum StreamAggregator {
  public static func tier(for entry: StreamEntry) -> QualityTier? {
    guard let quality = entry.quality,
          let codec = QualityTier.Codec(rawValue: quality.codec.lowercased())
    else { return nil }
    return QualityTier(codec: codec,
                       bitDepth: quality.bitDepth ?? 0,
                       sampleRateHz: quality.sampleRateHz ?? 0,
                       bitrateKbps: quality.bitrateKbps ?? 0)
  }

  public static func rank(_ entries: [(pluginId: String, entry: StreamEntry)],
                          ladder: QualityLadder = .standard) -> [StreamCandidate] {
    var seen = Set<String>()
    var unique: [(pluginId: String, entry: StreamEntry)] = []
    for item in entries {
      let key = item.entry.identityKey ?? "\(item.pluginId)|\(item.entry.name ?? "")|\(item.entry.title ?? "")"
      guard seen.insert(key).inserted else { continue }
      unique.append(item)
    }

    return unique
      .map { StreamCandidate(pluginId: $0.pluginId, entry: $0.entry, tier: tier(for: $0.entry)) }
      .sorted { a, b in
        let pa = a.tier.map { ladder.position(of: $0) } ?? Int.max
        let pb = b.tier.map { ladder.position(of: $0) } ?? Int.max
        if pa != pb { return pa < pb }

        let ra = a.entry.quality?.bitrateKbps ?? 0
        let rb = b.entry.quality?.bitrateKbps ?? 0
        if ra != rb { return ra > rb }

        let sa = a.entry.quality?.sizeBytes ?? 0
        let sb = b.entry.quality?.sizeBytes ?? 0
        if sa != sb { return sa > sb }

        if a.pluginId != b.pluginId { return a.pluginId < b.pluginId }
        return (a.entry.url ?? "") < (b.entry.url ?? "")
      }
  }
}
