import Testing
import Foundation
@testable import Core

@Suite("Resolver")
struct ResolverTests {
  private func tier(_ c: QualityTier.Codec, _ d: Int, _ r: Int, _ b: Int = 0) -> QualityTier {
    QualityTier(codec: c, bitDepth: d, sampleRateHz: r, bitrateKbps: b)
  }
  private let flac24 = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  private let flac16 = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
  private let alac24 = QualityTier(codec: .alac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0)

  private func source(_ provider: String, _ tier: QualityTier,
                      method: SourceMethod = .localFile,
                      health: SourceHealth = .ok) -> Source {
    Source(providerId: provider, providerRef: "\(provider)-1", tier: tier,
           method: method, health: health)
  }

  private func env(providers: Set<String> = ["local", "rd", "apple"],
                   authorized: Set<String> = ["apple"],
                   backend: ResolutionEnvironment.NativeBackend = .bitPerfect,
                   offline: Bool = false) -> ResolutionEnvironment {
    ResolutionEnvironment(availableProviders: providers, authorizedProviders: authorized,
                          nativeBackend: backend, isOffline: offline)
  }

  private let id = UUID()

  @Test func ladderOrderPutsBestFirst() {
    let sources = [source("apple", alac24), source("local", flac24), source("rd", flac16)]
    let out = Resolver.resolve(identityId: id, sources: sources, ladder: .standard,
                               overrides: [], env: env())
    #expect(out.map(\.source.providerId) == ["local", "apple", "rd"])
  }

  @Test func candidatesCarryRealCapabilities() {
    let bitPerfect = Resolver.resolve(identityId: id, sources: [source("local", flac24)],
                                      ladder: .standard, overrides: [], env: env())
    #expect(bitPerfect.first?.isBitPerfect == true)
    #expect(bitPerfect.first?.capabilities.contains(.rateMatch) == true)

    let processed = Resolver.resolve(identityId: id, sources: [source("local", flac24)],
                                     ladder: .standard, overrides: [],
                                     env: env(backend: .processed))
    #expect(processed.first?.isBitPerfect == false)
    #expect(processed.first?.capabilities.contains(.appVolume) == true)
  }

  @Test func bridgedCandidateCanSeekButNotReshapeAudio() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [], env: env())
    #expect(out.first?.capabilities.contains(.seek) == true)
    #expect(out.first?.capabilities.contains(.rateMatch) == false)
    #expect(out.first?.isBitPerfect == false)
  }

  @Test func missingAndDuplicateSourcesAreExcluded() {
    let sources = [source("local", flac24, health: .missing),
                   source("rd", flac16, health: .duplicate),
                   source("apple", alac24)]
    let out = Resolver.resolve(identityId: id, sources: sources, ladder: .standard,
                               overrides: [], env: env())
    #expect(out.map(\.source.providerId) == ["apple"])
  }

  @Test func unavailableProviderIsExcluded() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24), source("local", flac24)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["local"], authorized: []))
    #expect(out.map(\.source.providerId) == ["local"])
  }

  @Test func bridgedNeedsAuthorization() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["apple"], authorized: []))
    #expect(out.isEmpty)
  }

  @Test func userOverrideBeatsTheLadder() {
    let override = Override(id: UUID(), identityId: id, preferredProviderId: "apple",
                            preferredSourceRef: nil, createdAt: .now, deletedAt: nil)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24),
                                         source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [override], env: env())
    #expect(out.first?.source.providerId == "apple")
  }

  @Test func overrideForAnotherIdentityIsIgnored() {
    let other = Override(id: UUID(), identityId: UUID(), preferredProviderId: "apple",
                         preferredSourceRef: nil, createdAt: .now, deletedAt: nil)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24), source("apple", alac24)],
                               ladder: .standard, overrides: [other], env: env())
    #expect(out.first?.source.providerId == "local")
  }

  @Test func deletedOverrideIsIgnored() {
    let dead = Override(id: UUID(), identityId: id, preferredProviderId: "apple",
                        preferredSourceRef: nil, createdAt: .now, deletedAt: .now)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24), source("apple", alac24)],
                               ladder: .standard, overrides: [dead], env: env())
    #expect(out.first?.source.providerId == "local")
  }

  @Test func offlineDropsDirectURL() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("rd", flac16, method: .directURL),
                                         source("local", flac24)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["rd", "local"], authorized: [], offline: true))
    #expect(out.map(\.source.providerId) == ["local"])
  }
}
