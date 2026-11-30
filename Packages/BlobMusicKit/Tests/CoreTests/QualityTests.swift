import Testing
@testable import Core

@Suite("Quality")
struct QualityTests {
  private func t(_ c: QualityTier.Codec, _ d: Int, _ r: Int, _ b: Int = 0) -> QualityTier {
    QualityTier(codec: c, bitDepth: d, sampleRateHz: r, bitrateKbps: b)
  }

  @Test func losslessBeatsLossy() {
    #expect(t(.flac, 16, 44_100) > t(.aac, 0, 44_100, 320))
    #expect(t(.flac, 16, 44_100).isLossless)
    #expect(!t(.aac, 0, 44_100, 256).isLossless)
  }

  @Test func bitDepthBreaksTies() {
    #expect(t(.flac, 24, 96_000) > t(.flac, 16, 44_100))
  }

  @Test func unknownTierFallsBetweenKnownOnes() {
    let ladder = QualityLadder.standard
    let unknown = t(.flac, 20, 48_000)
    #expect(ladder.position(of: unknown) > ladder.position(of: t(.flac, 24, 96_000)))
    #expect(ladder.position(of: unknown) < ladder.position(of: t(.aac, 0, 44_100, 256)))
  }

  @Test func aac256IsLastInStandardLadder() {
    let ladder = QualityLadder.standard
    #expect(ladder.position(of: t(.aac, 0, 44_100, 256)) == ladder.tiers.count - 1)
  }
}
