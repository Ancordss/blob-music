import Testing
@testable import Playback

@Suite("PCMRingTests")
struct PCMRingTests {
  @Test func writeThenReadPreservesOrder() {
    let ring = PCMRing(capacity: 8)
    #expect(ring.write([1, 2, 3, 4]) == 4)
    #expect(ring.read(count: 4) == [1, 2, 3, 4])
    #expect(ring.read(count: 4).isEmpty)
  }

  @Test func writeDoesNotOverwriteUnreadSamples() {
    let ring = PCMRing(capacity: 4)
    #expect(ring.write([1, 2, 3]) == 3)
    _ = ring.read(count: 2)
    #expect(ring.write([4, 5, 6]) == 3)
    #expect(ring.read(count: 5) == [3, 4, 5, 6])
  }

  @Test func availableTracksPendingSamples() {
    let ring = PCMRing(capacity: 8)
    _ = ring.write([1, 2, 3])
    #expect(ring.available == 3)
    _ = ring.read(count: 1)
    #expect(ring.available == 2)
  }
}
