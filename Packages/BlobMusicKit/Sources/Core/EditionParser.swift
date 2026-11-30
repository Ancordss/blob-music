import Foundation

public struct ParsedTitle: Hashable, Sendable {
  public let baseTitle: String
  public let edition: String        // "", "live", "alt-version", "remastered-2011"
  public let featuredArtist: String?
}

public enum EditionParser {
  private static let bracket = try! NSRegularExpression(pattern: #"[\(\[]([^\)\]]*)[\)\]]"#)
  private static let featPrefix = try! NSRegularExpression(
    pattern: #"^(feat\.?|ft\.?|featuring|with)\s+"#, options: [.caseInsensitive])

  public static func parse(_ raw: String) -> ParsedTitle {
    var head = raw
    var decorations: [String] = []

    // Separadores " - Algo" al final, solo si Algo es una decoración conocida.
    while let sep = head.range(of: " - ", options: .backwards) {
      let tail = String(head[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
      guard isDecoration(tail) else { break }
      decorations.insert(tail, at: 0)
      head = String(head[..<sep.lowerBound])
    }

    // Grupos entre paréntesis o corchetes, en cualquier posición.
    let ns = head as NSString
    for match in bracket.matches(in: head, range: NSRange(location: 0, length: ns.length)).reversed() {
      decorations.insert(ns.substring(with: match.range(at: 1)), at: 0)
      head = (head as NSString).replacingCharacters(in: match.range, with: "")
    }

    var edition = ""
    var featured: String?
    for decoration in decorations {
      let result = classify(decoration)
      if featured == nil, let f = result.featured { featured = f }
      if edition.isEmpty, let e = result.edition { edition = e }
    }

    let base = normalize(head)
    return ParsedTitle(baseTitle: base.isEmpty ? normalize(raw) : base,
                       edition: edition, featuredArtist: featured)
  }

  private static func isDecoration(_ text: String) -> Bool {
    let result = classify(text)
    return result.edition != nil || result.featured != nil || isNoise(text)
  }

  private static func isNoise(_ text: String) -> Bool {
    let n = normalize(text)
    return ["official", "lyric", "audio", "deluxe", "bonus", "explicit", "video", "edition"]
      .contains { n.contains($0) }
  }

  private static func classify(_ raw: String) -> (edition: String?, featured: String?) {
    let n = normalize(raw)
    if let match = featPrefix.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
       let range = Range(match.range, in: raw) {
      return (nil, String(raw[range.upperBound...]).trimmingCharacters(in: .whitespaces))
    }
    if n.contains("remaster") {
      let year = raw.components(separatedBy: CharacterSet.decimalDigits.inverted)
        .first { $0.count == 4 }
      return (year.map { "remastered-\($0)" } ?? "remastered", nil)
    }
    if n.hasPrefix("live") { return ("live", nil) }
    if ["acoustic", "unplugged", "demo", "instrumental", "a cappella", "acapella"]
        .contains(where: { n.contains($0) }) { return ("alt-version", nil) }
    return (nil, nil)
  }

  static func normalize(_ text: String) -> String {
    let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                              locale: Locale(identifier: "en_US_POSIX"))
    let cleaned = folded.replacingOccurrences(of: #"[\p{P}\p{S}]+"#, with: " ",
                                              options: .regularExpression)
    return cleaned.split(separator: " ").joined(separator: " ")
  }
}
