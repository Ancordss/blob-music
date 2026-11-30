import Testing
import Foundation
@testable import Core

@Suite("LyricsTests")
struct LyricsTests {
  private let lrc = """
  [00:12.00]Baby, stay with me instead
  [00:18.50]I know ya sayin' that you're tired
  [00:26.10]There's a little dance in ya left
  """

  @Test func parsesTimedLines() {
    let lines = LyricsParser.parse(lrc)
    #expect(lines.count == 3)
    #expect(lines[1].ms == 18_500)
    #expect(lines[1].text == "I know ya sayin' that you're tired")
  }

  @Test func ignoresMetadataTags() {
    #expect(LyricsParser.parse("[ar:ODESZA]\n[ti:Across the Room]\n[01:00]Hola").count == 1)
  }

  @Test func currentLineFollowsPosition() {
    let lines = LyricsParser.parse(lrc)
    #expect(LyricsParser.index(atMs: 20_000, in: lines) == 1)
    #expect(LyricsParser.index(atMs: 0, in: lines) == 0)
    #expect(LyricsParser.index(atMs: 99_000, in: lines) == 2)
    #expect(LyricsParser.index(atMs: 0, in: []) == nil)
  }

  @Test func fileNextToAudioIsFound() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let audio = dir.appendingPathComponent("Song.flac")
    try Data().write(to: audio)
    try lrc.write(to: dir.appendingPathComponent("Song.lrc"), atomically: true, encoding: .utf8)
    #expect(LyricsParser.lrcURL(beside: audio)?.lastPathComponent == "Song.lrc")
    #expect(LyricsParser.lrcURL(beside: dir.appendingPathComponent("Other.flac")) == nil)
  }
}
