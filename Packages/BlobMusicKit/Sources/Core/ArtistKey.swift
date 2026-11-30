import Foundation

public enum ArtistKey {
  public static func normalize(_ raw: String) -> String {
    // "&" se expande ANTES de normalizar: `EditionParser.normalize` convierte la
    // puntuación en espacio y "Simon & Garfunkel" se perdería.
    var prepared = raw.replacingOccurrences(of: "&", with: " and ")
    if let bracket = prepared.range(of: " (") {
      prepared = String(prepared[..<bracket.lowerBound])
    }
    var n = EditionParser.normalize(prepared)
    if n.hasPrefix("the ") { n.removeFirst(4) }
    for stop in [" feat ", " ft ", " featuring "] {
      if let range = n.range(of: stop) { n = String(n[..<range.lowerBound]) }
    }
    return n.trimmingCharacters(in: .whitespaces)
  }
}
