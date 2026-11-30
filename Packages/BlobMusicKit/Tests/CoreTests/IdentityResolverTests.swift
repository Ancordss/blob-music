import Testing
import Foundation
@testable import Core

@Suite("IdentityResolver")
struct IdentityResolverTests {
  private func candidate(_ title: String, _ artist: String, _ ms: Int,
                         isrc: String? = nil, mbid: String? = nil) -> TrackCandidate {
    TrackCandidate(title: title, artist: artist, durationMs: ms, isrc: isrc, mbid: mbid)
  }

  private func identity(from c: TrackCandidate) -> TrackIdentity {
    TrackIdentity(id: UUID(), title: c.title, baseTitle: c.parsed.baseTitle,
                  edition: c.parsed.edition, artistCredit: c.artist,
                  artistKey: c.artistKey, durationMs: c.durationMs,
                  isrc: c.isrc, mbid: c.mbid, confidence: 0)
  }

  @Test func isrcMatchWinsEvenAcrossEditions() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000, isrc: "USUM71703861"))
    let incoming = candidate("Nights (Remastered 2020)", "Frank Ocean", 303_000, isrc: "USUM71703861")
    guard case .same(let hit) = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .same"); return
    }
    #expect(hit.id == existing.id)
  }

  @Test func sameArtistTitleAndCloseDurationIsSame() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    let incoming = candidate("Nights", "Frank Ocean", 304_800)
    guard case .same = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .same"); return
    }
  }

  @Test func durationBetweenTwoAndFiveSecondsNeedsConfirmation() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    let incoming = candidate("Nights", "Frank Ocean", 306_500)
    guard case .propose(_, let confidence) = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .propose"); return
    }
    #expect(abs(confidence - 0.4) < 0.0001)
  }

  @Test func durationBeyondFiveSecondsIsNew() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    #expect(IdentityResolver.decide(candidate("Nights", "Frank Ocean", 312_000),
                                    among: [existing]) == .new)
  }

  @Test func differentEditionIsNew() {
    let existing = identity(from: candidate("Bohemian Rhapsody", "Queen", 354_000))
    #expect(IdentityResolver.decide(candidate("Bohemian Rhapsody (Live Aid)", "Queen", 354_000),
                                    among: [existing]) == .new)
  }

  @Test func artistKeyCollapsesArticlesAndAccents() {
    #expect(ArtistKey.normalize("The Beatles") == ArtistKey.normalize("Beatles"))
    #expect(ArtistKey.normalize("Björk") == ArtistKey.normalize("Bjork"))
    #expect(ArtistKey.normalize("Simon & Garfunkel") == "simon and garfunkel")
  }
}
