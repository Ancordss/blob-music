import Foundation
import Core
import Providers

public struct AssembledTrack {
  public let identity: TrackIdentity
  public let sources: [Source]
}

public enum LibraryAssembler {
  public static func assemble(_ files: [ScannedFile]) -> [AssembledTrack] {
    var identities: [TrackIdentity] = []
    var hashToIdentity: [String: UUID] = [:]
    var sourcesByHash: [String: [Source]] = [:]

    for file in files {
      let candidate = TrackCandidate(title: file.tags.title, artist: file.tags.artist,
                                     durationMs: file.tags.durationMs)
      if hashToIdentity[file.contentHash] == nil {
        switch IdentityResolver.decide(candidate, among: identities) {
        case .same(let hit):
          hashToIdentity[file.contentHash] = hit.id
        case .propose(_, _), .new:
          let fresh = TrackIdentity(id: UUID(), title: file.tags.title,
                                    baseTitle: candidate.parsed.baseTitle,
                                    edition: candidate.parsed.edition,
                                    artistCredit: file.tags.artist,
                                    artistKey: candidate.artistKey,
                                    durationMs: file.tags.durationMs,
                                    isrc: nil, mbid: nil, confidence: 0.5)
          identities.append(fresh)
          hashToIdentity[file.contentHash] = fresh.id
        }
      }
      sourcesByHash[file.contentHash, default: []].append(
        Source(providerId: "local", providerRef: file.url.path, tier: file.tier,
               method: .localFile, health: .ok, isMeasured: file.isMeasured,
               lastVerifiedAt: file.modifiedAt))
    }

    return identities.map { identity in
      let sources = hashToIdentity.filter { $0.value == identity.id }
        .flatMap { sourcesByHash[$0.key] ?? [] }
      return AssembledTrack(identity: identity, sources: sources)
    }
  }
}

public enum Report {
  public static func render(_ tracks: [AssembledTrack], fileCount: Int) -> String {
    var lines: [String] = []
    lines.append("archivos: \(fileCount) · identidades: \(tracks.count)")
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: .bitPerfect, isOffline: false)

    for track in tracks {
      lines.append("\(track.identity.title) — \(track.identity.artistCredit)")
      let candidates = Resolver.resolve(identityId: track.identity.id, sources: track.sources,
                                        ladder: .standard, overrides: [], env: env)
      if candidates.isEmpty {
        lines.append("   (sin fuentes disponibles)")
      }
      for candidate in candidates {
        let flags = [candidate.source.tier.label,
                     candidate.isBitPerfect ? "bit-perfect" : "conversión",
                     candidate.source.isMeasured ? "medido" : "declarado"]
        lines.append("   \(flags.joined(separator: " · "))")
        lines.append("   \(candidate.source.providerRef)")
      }
    }
    return lines.joined(separator: "\n")
  }
}
