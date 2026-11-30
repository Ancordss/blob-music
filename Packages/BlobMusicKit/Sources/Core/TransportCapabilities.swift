public struct TransportCapabilities: OptionSet, Codable, Sendable, Hashable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }

  public static let seek           = TransportCapabilities(rawValue: 1 << 0)
  public static let gapless        = TransportCapabilities(rawValue: 1 << 1)
  public static let rateMatch      = TransportCapabilities(rawValue: 1 << 2)
  public static let appVolume      = TransportCapabilities(rawValue: 1 << 3)
  public static let equalizer      = TransportCapabilities(rawValue: 1 << 4)
  public static let crossfade      = TransportCapabilities(rawValue: 1 << 5)
  public static let qualityControl = TransportCapabilities(rawValue: 1 << 6)
  public static let hostQueue      = TransportCapabilities(rawValue: 1 << 7)
}
