import Foundation

/// Campo de configuración que un Plugin declara en su Manifest: la app lo
/// convierte en un campo de formulario dentro de Ajustes y se lo reenvía en
/// cada petición. El Plugin decide qué hacer con esos valores (una clave de
/// debrid, un token de un índice, una carpeta…).
public struct ConfigField: Decodable, Hashable, Sendable, Identifiable {
  public let key: String
  public let label: String
  public let secret: Bool?
  public let required: Bool?
  public let placeholder: String?

  public var id: String { key }

  private enum CodingKeys: String, CodingKey {
    case key, label, secret, required, placeholder
  }

  public init(key: String, label: String? = nil, secret: Bool? = nil,
              required: Bool? = nil, placeholder: String? = nil) {
    self.key = key
    self.label = label ?? key
    self.secret = secret
    self.required = required
    self.placeholder = placeholder
  }

  /// Tolerante como el resto del Manifest: sin `key` el campo se descarta; los
  /// demás datos toman un valor razonable en lugar de romper la decodificación.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    key = try container.decode(String.self, forKey: .key)
    label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? key
    secret = try? container.decodeIfPresent(Bool.self, forKey: .secret)
    required = try? container.decodeIfPresent(Bool.self, forKey: .required)
    placeholder = try? container.decodeIfPresent(String.self, forKey: .placeholder)
  }
}

/// Valores de configuración por Plugin, persistidos en `UserDefaults`.
///
/// Vive en `Core` (no en la app) porque es el cliente HTTP quien tiene que
/// adjuntarlos a cada petición, y así el CLI y los tests usan exactamente el
/// mismo almacén que la app. El dominio es compartido entre procesos: los
/// ejecutables SPM no tienen bundle id, así que `UserDefaults.standard` no se
/// vería desde `blobmusic-cli` mientras la app escribe en el suyo.
public struct PluginConfigStore: @unchecked Sendable {
  public static let headerName = "X-Blob-Config"
  public static let suiteName = "com.blobmusic.shared"

  private let defaults: UserDefaults

  public init(defaults: UserDefaults? = nil) {
    self.defaults = defaults ?? UserDefaults(suiteName: Self.suiteName) ?? .standard
  }

  private static func storageKey(_ pluginId: String) -> String {
    "pluginConfig." + pluginId
  }

  public func values(forPluginId id: String) -> [String: String] {
    defaults.dictionary(forKey: Self.storageKey(id)) as? [String: String] ?? [:]
  }

  public func value(_ key: String, forPluginId id: String) -> String? {
    values(forPluginId: id)[key]
  }

  public func hasValues(forPluginId id: String) -> Bool {
    !values(forPluginId: id).isEmpty
  }

  /// Guarda un valor; `nil` o vacío lo borra. Nunca se guarda un valor con
  /// espacios alrededor: es una credencial, no texto libre.
  public func set(_ value: String?, for key: String, pluginId: String) {
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var current = values(forPluginId: pluginId)
    if trimmed.isEmpty {
      current.removeValue(forKey: key)
    } else {
      current[key] = trimmed
    }
    let storage = Self.storageKey(pluginId)
    if current.isEmpty {
      defaults.removeObject(forKey: storage)
    } else {
      defaults.set(current, forKey: storage)
    }
  }

  public func removeAll(forPluginId id: String) {
    defaults.removeObject(forKey: Self.storageKey(id))
  }

  /// Valores listos para viajar en `X-Blob-Config`: JSON en base64 para que la
  /// cabecera siga siendo ASCII aunque la clave traiga otros caracteres.
  /// Vacío cuando no hay nada configurado: el cliente omite la cabecera.
  public func headerValue(forPluginId id: String) -> String {
    let values = values(forPluginId: id)
    guard !values.isEmpty,
          let data = try? JSONSerialization.data(withJSONObject: values,
                                                 options: [.sortedKeys])
    else { return "" }
    return data.base64EncodedString()
  }
}
