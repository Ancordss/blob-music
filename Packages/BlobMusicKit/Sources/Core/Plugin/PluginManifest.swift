import Foundation

/// Manifest de un plugin, compatible en forma con los addons de Stremio
/// (`/manifest.json`): resources, types, catalogs e idPrefixes.
///
/// `resources` acepta las dos formas del protocolo: `["catalog", "stream"]`
/// o `[{ "name": "catalog", "types": [...], "idPrefixes": [...] }]`.
/// Recursos desconocidos (por ejemplo `subtitles`) se ignoran, no rompen el manifiesto.
public struct PluginManifest: Decodable, Hashable, Sendable {
  public enum Resource: String, Codable, Hashable, Sendable {
    case catalog, meta, stream, lyrics
  }

  public struct Catalog: Decodable, Hashable, Sendable {
    public struct Extra: Decodable, Hashable, Sendable {
      public let name: String
      public let isRequired: Bool?
      public let options: [String]?

      public init(name: String, isRequired: Bool? = nil, options: [String]? = nil) {
        self.name = name
        self.isRequired = isRequired
        self.options = options
      }
    }

    public let type: String
    public let id: String
    public let name: String?
    public let extra: [Extra]?

    public init(type: String, id: String, name: String? = nil, extra: [Extra]? = nil) {
      self.type = type
      self.id = id
      self.name = name
      self.extra = extra
    }
  }

  public let id: String
  public let version: String
  public let name: String
  public let description: String?
  public let resources: [Resource]
  public let types: [String]
  public let catalogs: [Catalog]
  public let idPrefixes: [String]?
  public let logo: String?
  /// Página de configuración del propio plugin (relativa a `base` o absoluta).
  /// La app no guarda credenciales: solo abre esa página.
  public let configUrl: String?

  private enum CodingKeys: String, CodingKey {
    case id, version, name, description, resources, types, catalogs, idPrefixes, logo, configUrl
  }

  private struct NamedResource: Decodable {
    let name: String
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    version = try container.decode(String.self, forKey: .version)
    name = try container.decode(String.self, forKey: .name)
    description = try container.decodeIfPresent(String.self, forKey: .description)
    types = try container.decodeIfPresent([String].self, forKey: .types) ?? []
    catalogs = try container.decodeIfPresent([Catalog].self, forKey: .catalogs) ?? []
    idPrefixes = try container.decodeIfPresent([String].self, forKey: .idPrefixes)
    logo = try container.decodeIfPresent(String.self, forKey: .logo)
    configUrl = try? container.decodeIfPresent(String.self, forKey: .configUrl)

    if let strings = try? container.decode([String].self, forKey: .resources) {
      resources = strings.compactMap(Resource.init(rawValue:))
    } else {
      let objects = try container.decode([NamedResource].self, forKey: .resources)
      resources = objects.compactMap { Resource(rawValue: $0.name) }
    }
  }

  public var servesStreams: Bool { resources.contains(.stream) }
  public var servesCatalogs: Bool { resources.contains(.catalog) }

  public func accepts(id: String) -> Bool {
    guard let idPrefixes, !idPrefixes.isEmpty else { return true }
    return idPrefixes.contains { id.hasPrefix($0) }
  }
}

/// Respuesta de `/catalog/{type}/{id}.json` y `/meta/{type}/{id}.json`.
public struct PluginItems: Decodable, Sendable {
  public struct Item: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let type: String
    public let name: String
    public let poster: String?
    public let artist: String?
    public let album: String?
    public let durationMs: Int?

    private enum CodingKeys: String, CodingKey {
      case id, type, name, poster, artist, album, durationMs
    }

    public init(id: String, type: String = "track", name: String, poster: String? = nil,
                artist: String? = nil, album: String? = nil, durationMs: Int? = nil) {
      self.id = id
      self.type = type
      self.name = name
      self.poster = poster
      self.artist = artist
      self.album = album
      self.durationMs = durationMs
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.decode(String.self, forKey: .id)
      name = try container.decode(String.self, forKey: .name)
      type = try container.decodeIfPresent(String.self, forKey: .type) ?? "track"
      poster = try container.decodeIfPresent(String.self, forKey: .poster)
      artist = Self.text(container, .artist)
      album = Self.text(container, .album)
      durationMs = try container.decodeIfPresent(Int.self, forKey: .durationMs)
    }

    /// Algunos plugins (Internet Archive entre ellos) mandan listas donde el
    /// protocolo dice string. Se aceptan las dos formas.
    private static func text(_ container: KeyedDecodingContainer<CodingKeys>,
                             _ key: CodingKeys) -> String? {
      if let single = try? container.decodeIfPresent(String.self, forKey: key) { return single }
      if let list = try? container.decodeIfPresent([String].self, forKey: key) {
        return list.isEmpty ? nil : list.joined(separator: ", ")
      }
      return nil
    }
  }

  public let items: [Item]

  private enum CodingKeys: String, CodingKey { case metas, items }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let key: CodingKeys = container.contains(.metas) ? .metas : .items
    guard container.contains(key) else {
      items = []
      return
    }
    // Un item malformado no puede vaciar el catálogo entero: se descarta solo.
    let wrapped = (try? container.decode([Failable<Item>].self, forKey: key)) ?? []
    items = wrapped.compactMap(\.value)
  }
}

extension PluginManifest {
  public init(id: String, version: String, name: String, description: String? = nil,
              resources: [Resource], types: [String], catalogs: [Catalog] = [],
              idPrefixes: [String]? = nil, logo: String? = nil,
              configUrl: String? = nil) {
    self.id = id
    self.version = version
    self.name = name
    self.description = description
    self.resources = resources
    self.types = types
    self.catalogs = catalogs
    self.idPrefixes = idPrefixes
    self.logo = logo
    self.configUrl = configUrl
  }

  public func withPrefixes(_ prefixes: [String]?) -> PluginManifest {
    PluginManifest(id: id, version: version, name: name, description: description,
                   resources: resources, types: types, catalogs: catalogs,
                   idPrefixes: prefixes, logo: logo, configUrl: configUrl)
  }
}

/// Decodifica un elemento; si falla, se descarta sin romper el array.
private struct Failable<T: Decodable>: Decodable {
  let value: T?
  init(from decoder: Decoder) throws {
    value = try? T(from: decoder)
  }
}
