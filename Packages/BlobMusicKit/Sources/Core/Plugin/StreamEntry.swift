import Foundation

/// Una fuente concreta devuelta por `/stream/{type}/{id}.json`.
///
/// Reutiliza la forma de Stremio (`url` o `infoHash` + `fileIdx`) y le añade
/// un bloque `quality` opcional: sin él, el cliente no puede ordenar fuentes
/// y el usuario vería una lista arbitraria.
public struct StreamEntry: Decodable, Hashable, Sendable {
  public struct Quality: Decodable, Hashable, Sendable {
    public let codec: String
    public let bitDepth: Int?
    public let sampleRateHz: Int?
    public let bitrateKbps: Int?
    public let sizeBytes: Int64?

    public init(codec: String, bitDepth: Int? = nil, sampleRateHz: Int? = nil,
                bitrateKbps: Int? = nil, sizeBytes: Int64? = nil) {
      self.codec = codec
      self.bitDepth = bitDepth
      self.sampleRateHz = sampleRateHz
      self.bitrateKbps = bitrateKbps
      self.sizeBytes = sizeBytes
    }
  }

  public struct BehaviorHints: Decodable, Hashable, Sendable {
    public let notWebReady: Bool?
    public let bingeGroup: String?
    public let filename: String?
  }

  public let url: String?
  public let infoHash: String?
  public let fileIdx: Int?
  public let name: String?
  public let title: String?
  public let behaviorHints: BehaviorHints?
  public let quality: Quality?

  public init(url: String? = nil, infoHash: String? = nil, fileIdx: Int? = nil,
              name: String? = nil, title: String? = nil,
              behaviorHints: BehaviorHints? = nil, quality: Quality? = nil) {
    self.url = url
    self.infoHash = infoHash
    self.fileIdx = fileIdx
    self.name = name
    self.title = title
    self.behaviorHints = behaviorHints
    self.quality = quality
  }

  /// Identidad estable de la fuente, para deduplicar entre plugins.
  public var identityKey: String? {
    if let url { return "url:" + url }
    if let infoHash {
      return "hash:" + infoHash.lowercased() + "#" + String(fileIdx ?? -1)
    }
    return nil
  }
}

public struct StreamResponse: Decodable, Sendable {
  public let streams: [StreamEntry]

  public init(streams: [StreamEntry]) { self.streams = streams }
}
