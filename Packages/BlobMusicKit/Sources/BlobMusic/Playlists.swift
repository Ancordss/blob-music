import Foundation
import Core

/// Entrada de playlist: la pista y el plugin que la entregó (hace falta para
/// pedirle las fuentes después de reiniciar).
struct PlaylistEntry: Codable, Hashable, Identifiable {
  var item: PluginItems.Item
  var pluginId: String

  var id: String { item.id + "|" + pluginId }
}

struct Playlist: Codable, Hashable, Identifiable {
  var id: UUID = UUID()
  var name: String
  var createdAt: Date = Date()
  var entries: [PlaylistEntry] = []

  var poster: String? { entries.first?.item.poster }
}

/// Persistencia simple en Application Support: un JSON por app, sin base de
/// datos. Si el archivo no existe, la lista arranca vacía.
enum PlaylistStore {
  private static var fileURL: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                        in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    let dir = base.appendingPathComponent("BlobMusic", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("playlists.json")
  }

  static func load() -> [Playlist] {
    guard let data = try? Data(contentsOf: fileURL) else { return [] }
    return (try? JSONDecoder().decode([Playlist].self, from: data)) ?? []
  }

  static func save(_ playlists: [Playlist]) {
    guard let data = try? JSONEncoder().encode(playlists) else { return }
    try? data.write(to: fileURL, options: .atomic)
  }
}
