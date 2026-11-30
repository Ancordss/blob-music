import Foundation

public struct LyricLine: Hashable, Sendable {
  public let ms: Int
  public let text: String
  public init(ms: Int, text: String) { self.ms = ms; self.text = text }
}

public enum LyricsParser {
  public static func lrcURL(beside audio: URL) -> URL? {
    let candidate = audio.deletingPathExtension().appendingPathExtension("lrc")
    return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
  }

  public static func parse(_ raw: String) -> [LyricLine] {
    var lines: [LyricLine] = []
    for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { continue }
      let stamp = trimmed[trimmed.index(after: trimmed.startIndex)..<close]
      let text = trimmed[trimmed.index(after: close)...]
        .trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty, let ms = milliseconds(stamp) else { continue }
      lines.append(LyricLine(ms: ms, text: text))
    }
    return lines.sorted { $0.ms < $1.ms }
  }

  public static func index(atMs ms: Int, in lines: [LyricLine]) -> Int? {
    guard !lines.isEmpty else { return nil }
    guard ms >= lines[0].ms else { return 0 }
    var result = 0
    for (index, line) in lines.enumerated() where line.ms <= ms { result = index }
    return result
  }

  private static func milliseconds(_ stamp: Substring) -> Int? {
    let parts = stamp.split(separator: ":")
    guard parts.count == 2, let minutes = Int(parts[0]) else { return nil }
    let seconds = parts[1].split(separator: ".")
    guard let whole = Int(seconds[0]) else { return nil }
    let fraction = seconds.count > 1
      ? Int(String(seconds[1]).padding(toLength: 3, withPad: "0", startingAt: 0).prefix(3)) ?? 0
      : 0
    return (minutes * 60 + whole) * 1000 + fraction
  }
}
