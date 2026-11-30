import Foundation
import Testing
import Core
@testable import Playback

@MainActor
@Suite("PlaybackControllerTests")
struct PlaybackControllerTests {
  private let flac = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  private let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256)

  private func item(_ sources: [Source]) -> QueueItem {
    QueueItem(identity: TrackIdentity(id: UUID(), title: "T", baseTitle: "t", edition: "",
                                      artistCredit: "A", artistKey: "a", durationMs: 1000,
                                      isrc: nil, mbid: nil, confidence: 0),
              sources: sources)
  }

  private func source(_ provider: String, _ ref: String, _ tier: QualityTier,
                      health: SourceHealth = .ok) -> Source {
    Source(providerId: provider, providerRef: ref, tier: tier, method: .localFile, health: health)
  }

  private func controller(_ factory: @escaping (ResolutionEnvironment.NativeBackend) -> Transport,
                          providers: Set<String> = ["local", "apple"]) -> PlaybackController {
    PlaybackController(
      transportFactory: factory,
      environment: { backend in
        ResolutionEnvironment(availableProviders: providers, authorizedProviders: ["apple"],
                              nativeBackend: backend, isOffline: false)
      })
  }

  @Test func fallsBackToNextCandidate() async throws {
    let failing = source("local", "/no/existe.flac", flac, health: .missing)
    let ok = source("apple", "/tmp/ok.caf", aac)
    let c = controller({ _ in FakeTransport(capabilities: [.seek, .hostQueue]) })
    let chosen = try await c.start(item([failing, ok]))
    #expect(chosen.source.providerId == "apple")
  }

  @Test func emptyEnvironmentThrows() async {
    let c = controller({ _ in FakeTransport(capabilities: [.hostQueue]) }, providers: [])
    await #expect(throws: TransportError.self) {
      try await c.start(item([source("local", "/a", flac)]))
    }
  }

  @Test func nextAdvancesAndStopsAtEnd() async throws {
    let c = controller({ _ in FakeTransport(capabilities: [.seek, .hostQueue]) })
    try await c.start(item([source("local", "/a", flac)]))
    try await c.enqueue(item([source("local", "/b", flac)]))
    #expect(try await c.next()?.source.providerRef == "/b")
    #expect(try await c.next() == nil)
  }

  @Test func enablingDSPReloadsWithNewBackend() async throws {
    let c = controller({ backend in
      backend == .bitPerfect
        ? FakeTransport(capabilities: [.rateMatch, .seek])
        : FakeTransport(capabilities: [.equalizer, .seek])
    })
    try await c.start(item([source("local", "/a", flac)]))
    #expect(c.activeCapabilities.contains(.rateMatch))
    try await c.setDSPEnabled(true)
    #expect(c.activeCapabilities.contains(.equalizer))
    #expect(c.activeCapabilities.contains(.rateMatch) == false)
  }

  @Test func stopClearsCurrent() async throws {
    let c = controller({ _ in FakeTransport(capabilities: [.seek]) })
    try await c.start(item([source("local", "/a", flac)]))
    await c.stop()
    #expect(c.current == nil)
  }
}
