public struct QualityLadder: Codable, Sendable, Equatable {
  public var tiers: [QualityTier]

  public init(tiers: [QualityTier]) { self.tiers = tiers }

  public static let standard = QualityLadder(tiers: [
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 192_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    .init(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320),
    .init(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256),
  ])

  /// 0 = mejor. Un tier desconocido se ubica contando cuántos tiers lo superan,
  /// así nunca cae al final por no estar en la lista.
  public func position(of tier: QualityTier) -> Int {
    if let index = tiers.firstIndex(of: tier) { return index }
    return tiers.filter { $0 > tier }.count
  }
}
