import Testing
@testable import Core

@Suite("EditionParser")
struct EditionParserTests {
  @Test(arguments: [
    ("Bohemian Rhapsody - Remastered 2011", "bohemian rhapsody", "remastered-2011"),
    ("Bohemian Rhapsody (Live Aid)", "bohemian rhapsody", "live"),
    ("Nights", "nights", ""),
    ("Song (feat. SZA)", "song", ""),
    ("Song (Official Video)", "song", ""),
    ("Song (Deluxe Edition)", "song", ""),
    ("Song (Acoustic)", "song", "alt-version"),
    ("Song - 2019 Remaster", "song", "remastered-2019"),
    ("Live Forever", "live forever", ""),
    ("Seaside Rendezvous", "seaside rendezvous", ""),
  ])
  func parsesEditions(raw: String, base: String, edition: String) {
    let parsed = EditionParser.parse(raw)
    #expect(parsed.baseTitle == base)
    #expect(parsed.edition == edition)
  }

  @Test func featMovesToFeaturedArtist() {
    #expect(EditionParser.parse("Kill Bill (feat. SZA)").featuredArtist == "SZA")
  }

  @Test func liveInsideWordIsNotAnEdition() {
    #expect(EditionParser.parse("Live Forever").edition == "")
  }
}
