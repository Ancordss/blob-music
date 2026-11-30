import Foundation

public struct TrackCandidate: Hashable, Sendable {
  public let title: String
  public let artist: String
  public let durationMs: Int
  public let isrc: String?
  public let mbid: String?

  public init(title: String, artist: String, durationMs: Int,
              isrc: String? = nil, mbid: String? = nil) {
    self.title = title
    self.artist = artist
    self.durationMs = durationMs
    self.isrc = isrc
    self.mbid = mbid
  }

  public var parsed: ParsedTitle { EditionParser.parse(title) }
  public var artistKey: String { ArtistKey.normalize(artist) }
}

public struct TrackIdentity: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let title: String
  public let baseTitle: String
  public let edition: String
  public let artistCredit: String
  public let artistKey: String
  public let durationMs: Int
  public let isrc: String?
  public let mbid: String?
  public let confidence: Double
  public let releaseGroupMbid: String?

  public init(id: UUID, title: String, baseTitle: String, edition: String,
              artistCredit: String, artistKey: String, durationMs: Int,
              isrc: String?, mbid: String?, confidence: Double,
              releaseGroupMbid: String? = nil) {
    self.id = id
    self.title = title
    self.baseTitle = baseTitle
    self.edition = edition
    self.artistCredit = artistCredit
    self.artistKey = artistKey
    self.durationMs = durationMs
    self.isrc = isrc
    self.mbid = mbid
    self.confidence = confidence
    self.releaseGroupMbid = releaseGroupMbid
  }
}
