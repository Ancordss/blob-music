import Foundation
import Testing
import Core
@testable import Playback

@Suite("Transport")
struct TransportTests {
  private func candidate(_ tier: QualityTier) -> Candidate {
    Candidate(source: Source(providerId: "local", providerRef: "/tmp/x.flac",
                             tier: tier, method: .localFile),
              capabilities: [.seek], isBitPerfect: false)
  }

  @Test func fakeRejectsUndeclaredOperations() async {
    let transport = FakeTransport(capabilities: [.hostQueue])
    await #expect(throws: TransportError.unsupported(.seek)) {
      try await transport.seek(to: 1)
    }
    await #expect(throws: TransportError.unsupported(.setVolume)) {
      try await transport.setVolume(0.5)
    }
  }

  @Test func fakeAcceptsDeclaredOperations() async throws {
    let transport = FakeTransport(capabilities: [.seek, .appVolume])
    try await transport.load(candidate(QualityTier(codec: .flac, bitDepth: 24,
                                                  sampleRateHz: 96_000, bitrateKbps: 0)),
                             startAt: 10)
    try await transport.seek(to: 500)
    try await transport.setVolume(0.5)
    #expect(await transport.positionMs == 500)
  }
}
