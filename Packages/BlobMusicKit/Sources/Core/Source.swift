import Foundation

public enum SourceMethod: String, Codable, Sendable {
  case localFile, directURL, bridgedSession
}

public enum SourceHealth: String, Codable, Sendable {
  case ok, stale, missing, duplicate
}

public struct Source: Hashable, Sendable {
  public let providerId: String
  public let providerRef: String
  public let tier: QualityTier
  public let method: SourceMethod
  public let health: SourceHealth
  public let isMeasured: Bool
  public let lastVerifiedAt: Date?

  public init(providerId: String, providerRef: String, tier: QualityTier,
              method: SourceMethod, health: SourceHealth = .ok,
              isMeasured: Bool = false, lastVerifiedAt: Date? = nil) {
    self.providerId = providerId
    self.providerRef = providerRef
    self.tier = tier
    self.method = method
    self.health = health
    self.isMeasured = isMeasured
    self.lastVerifiedAt = lastVerifiedAt
  }

  public var key: String { "\(providerId):\(providerRef)" }
}
