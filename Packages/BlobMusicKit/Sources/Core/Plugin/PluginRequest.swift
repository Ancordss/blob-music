import Foundation

/// Construye las cuatro URLs del protocolo. El `id` se codifica entero: los
/// identificadores pueden traer `:` y no deben romper la ruta.
public enum PluginRequest {
  public static func manifest(_ base: URL) -> URL {
    path(base, ["manifest.json"])
  }

  public static func catalog(_ base: URL, type: String, id: String, skip: Int = 0) -> URL {
    var url = path(base, ["catalog", type, "\(id).json"])
    if skip > 0 {
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      components?.queryItems = [URLQueryItem(name: "skip", value: String(skip))]
      url = components?.url ?? url
    }
    return url
  }

  /// `/catalog/{type}/{id}/{extra}.json` — forma canónica de Stremio para
  /// catálogos con extras. Solo se codifica el valor; `=` y `&` viajan legibles.
  public static func catalogSearch(_ base: URL, type: String, id: String, query: String) -> URL {
    // `path` ya codifica cada segmento: pre-codificar aquí produce `%2520`.
    path(base, ["catalog", type, id, "search=\(query).json"])
  }

  /// `/catalog/{type}/{id}/{extra}.json` con un extra con nombre.
  public static func catalogExtra(_ base: URL, type: String, id: String,
                                  key: String, value: String) -> URL {
    path(base, ["catalog", type, id, "\(key)=\(value).json"])
  }

  public static func lyrics(_ base: URL, type: String, id: String) -> URL {
    path(base, ["lyrics", type, "\(id).json"])
  }

  public static func meta(_ base: URL, type: String, id: String) -> URL {
    path(base, ["meta", type, "\(id).json"])
  }

  public static func stream(_ base: URL, type: String, id: String) -> URL {
    path(base, ["stream", type, "\(id).json"])
  }

  private static func path(_ base: URL, _ segments: [String]) -> URL {
    guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
    let basePath = components.percentEncodedPath
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

    // `urlPathAllowed` deja pasar ":" y "/"; dentro de un segmento ambos son
    // ambiguos, así que se codifican (un id o una búsqueda con "AC/DC").
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: ":/")

    let encoded = segments.map { segment in
      segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }
    let parts = ([basePath] + encoded).filter { !$0.isEmpty }
    components.percentEncodedPath = "/" + parts.joined(separator: "/")
    return components.url ?? base
  }
}
