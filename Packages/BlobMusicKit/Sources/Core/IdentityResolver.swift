public enum IdentityDecision: Hashable, Sendable {
  case same(TrackIdentity)
  case propose(TrackIdentity, confidence: Double)
  case new
}

public enum IdentityResolver {
  public static let autoLinkGapMs = 2_000
  public static let proposalGapMs = 5_000

  public static func decide(_ candidate: TrackCandidate,
                            among existing: [TrackIdentity]) -> IdentityDecision {
    if let isrc = candidate.isrc,
       let hit = existing.first(where: { $0.isrc == isrc }) {
      return .same(hit)
    }
    if let mbid = candidate.mbid,
       let hit = existing.first(where: { $0.mbid == mbid }) {
      return .same(hit)
    }

    let parsed = candidate.parsed
    let key = candidate.artistKey

    var proposal: (TrackIdentity, Double)?
    for identity in existing {
      guard identity.baseTitle == parsed.baseTitle,
            identity.edition == parsed.edition,
            identity.artistKey == key else { continue }
      let gap = abs(identity.durationMs - candidate.durationMs)
      if gap <= autoLinkGapMs { return .same(identity) }
      if gap <= proposalGapMs, proposal == nil { proposal = (identity, 0.4) }
    }

    if let (identity, confidence) = proposal {
      return .propose(identity, confidence: confidence)
    }
    return .new
  }
}
