public struct QualityTier: Hashable, Codable, Sendable, Comparable {
  public enum Codec: String, Codable, Sendable {
    case flac, alac, wav, aiff, aac, mp3, opus, vorbis
    public var isLossless: Bool {
      switch self {
      case .flac, .alac, .wav, .aiff: true
      case .aac, .mp3, .opus, .vorbis: false
      }
    }
  }

  public let codec: Codec
  public let bitDepth: Int        // 0 en lossy
  public let sampleRateHz: Int
  public let bitrateKbps: Int     // 0 en lossless

  public init(codec: Codec, bitDepth: Int, sampleRateHz: Int, bitrateKbps: Int) {
    self.codec = codec
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.bitrateKbps = bitrateKbps
  }

  public var isLossless: Bool { codec.isLossless }

  public var rank: Int {
    (isLossless ? 1_000_000 : 0) + bitDepth * 1_000 + sampleRateHz / 100 + bitrateKbps / 32
  }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

  public var label: String {
    let name = codec.rawValue.uppercased()
    if isLossless {
      if sampleRateHz > 0 {
        let depth = bitDepth > 0 ? "\(bitDepth)-bit/" : ""
        return "\(name) \(depth)\(sampleRateHz / 1000)"
      }
      return bitDepth > 0 ? "\(name) \(bitDepth)-bit" : name
    }
    return bitrateKbps > 0 ? "\(name) \(bitrateKbps)" : name
  }
}
