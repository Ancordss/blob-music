import Foundation

public struct Candidate: Hashable, Sendable {
  public let source: Source
  public let capabilities: TransportCapabilities
  public let isBitPerfect: Bool

  public init(source: Source, capabilities: TransportCapabilities, isBitPerfect: Bool) {
    self.source = source
    self.capabilities = capabilities
    self.isBitPerfect = isBitPerfect
  }
}

public enum Resolver {
  public static func capabilities(for method: SourceMethod,
                                  backend: ResolutionEnvironment.NativeBackend)
    -> (TransportCapabilities, Bool) {
    switch method {
    case .bridgedSession:
      return ([.seek, .hostQueue], false)
    case .localFile, .directURL:
      switch backend {
      case .bitPerfect:
        return ([.seek, .gapless, .rateMatch, .hostQueue], true)
      case .processed:
        return ([.seek, .gapless, .appVolume, .equalizer, .crossfade, .hostQueue], false)
      }
    }
  }

  public static func resolve(identityId: UUID, sources: [Source], ladder: QualityLadder,
                             overrides: [Override],
                             env: ResolutionEnvironment) -> [Candidate] {
    let override = overrides.first { $0.identityId == identityId && $0.deletedAt == nil }

    return sources
      .filter { $0.health != .missing && $0.health != .duplicate }
      .filter { env.availableProviders.contains($0.providerId) }
      .filter { !(env.isOffline && $0.method == .directURL) }
      .filter { $0.method != .bridgedSession || env.authorizedProviders.contains($0.providerId) }
      .map { source in
        let (capabilities, bitPerfect) = capabilities(for: source.method, backend: env.nativeBackend)
        return Candidate(source: source, capabilities: capabilities, isBitPerfect: bitPerfect)
      }
      .sorted { a, b in
        if let o = override {
          let aPinned = o.preferredSourceRef != nil && a.source.providerRef == o.preferredSourceRef
          let bPinned = o.preferredSourceRef != nil && b.source.providerRef == o.preferredSourceRef
          if aPinned != bPinned { return aPinned }
          let aHit = a.source.providerId == o.preferredProviderId
          let bHit = b.source.providerId == o.preferredProviderId
          if aHit != bHit { return aHit }
        }
        let pa = ladder.position(of: a.source.tier)
        let pb = ladder.position(of: b.source.tier)
        if pa != pb { return pa < pb }
        if a.source.health != b.source.health { return a.source.health == .ok }
        let da = a.source.lastVerifiedAt ?? .distantPast
        let db = b.source.lastVerifiedAt ?? .distantPast
        if da != db { return da > db }
        return a.source.providerId < b.source.providerId
      }
  }
}
