import Foundation

public struct FileTags: Hashable, Sendable {
  public let title: String
  public let artist: String
  public let album: String?
  public let durationMs: Int
  public let codec: String
  public let bitDepth: Int
  public let sampleRateHz: Int
  public let bitrateKbps: Int

  public init(title: String, artist: String, album: String?, durationMs: Int,
              codec: String, bitDepth: Int, sampleRateHz: Int, bitrateKbps: Int) {
    self.title = title
    self.artist = artist
    self.album = album
    self.durationMs = durationMs
    self.codec = codec
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.bitrateKbps = bitrateKbps
  }
}

public protocol FileTagReader: Sendable {
  func read(_ url: URL) throws -> FileTags
}
