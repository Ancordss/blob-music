import Foundation
import Core
import Providers

let arguments = CommandLine.arguments.dropFirst()

func usage() -> Never {
  print("""
  uso:
    blobmusic-cli scan <carpeta>            escanea audio local
    blobmusic-cli demo                     plugins de ejemplo y ranking de fuentes
    blobmusic-cli install <url>            valida e instala un plugin por URL
    blobmusic-cli resolve <url> <track>    instala el plugin, busca fuentes y muestra su URL
  """)
  exit(64)
}

guard let command = arguments.first else { usage() }

switch command {
case "scan":
  guard let path = arguments.dropFirst().first else { usage() }
  let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
  let scanned = try LocalScanner(reader: AVFileTagReader()).scan([root])
  print(Report.render(LibraryAssembler.assemble(scanned), fileCount: scanned.count))

case "demo":
  let client = StubPluginClient(responses: DemoPlugin.responses)
  var registry = PluginRegistry()
  registry.install(DemoPlugin.manifest(id: "demo-a"), base: URL(string: "https://a.example")!)
  registry.install(DemoPlugin.manifest(id: "demo-b"), base: URL(string: "https://b.example")!)
  let search = PluginSearch(client: client, registry: registry)

  let catalog = await search.catalog(type: "track", id: "top")
  print("catálogo: \(catalog.items.count) items · fallos: \(catalog.failures)")

  let candidates = await search.streams(type: "track", id: "1")
  print("fuentes para track/1:")
  for (index, candidate) in candidates.enumerated() {
    print("  \(index + 1). \(candidate.pluginId) · \(candidate.label) · \(candidate.entry.url ?? candidate.entry.infoHash ?? "-")")
  }

case "install":
  guard let raw = arguments.dropFirst().first, let url = URL(string: raw) else { usage() }
  do {
    let installed = try await PluginInstaller().install(from: url)
    print("instalado: \(installed.manifest.name) (\(installed.manifest.id)) en \(installed.base)")
  } catch {
    print("no se pudo instalar: \(error)")
    exit(1)
  }

case "resolve":
  guard arguments.count >= 3,
        let url = URL(string: arguments[arguments.index(arguments.startIndex, offsetBy: 1)]),
        let trackId = arguments.dropFirst(2).first else { usage() }

  // El plugin recibe su configuración (clave de debrid incluida) en cada
  // petición; el CLI lee el mismo almacén que Ajustes.
  let client = HTTPPluginClient(config: PluginConfigStore())
  let installed = try await PluginInstaller(client: client).install(from: url)
  var registry = PluginRegistry()
  registry.install(installed.manifest, base: installed.base)

  let candidates = await PluginSearch(client: client, registry: registry)
    .streams(type: "track", id: trackId)
  // Un plugin puede publicar torrents que no resolvió: para el CLI cuenta la
  // mejor fuente que ya sea reproducible (URL directa).
  guard let best = candidates.first(where: { $0.entry.url != nil }) ?? candidates.first else {
    print("sin fuentes para \(trackId)")
    exit(1)
  }
  print("mejor fuente: \(best.pluginId) · \(best.label)\(best.entry.url == nil ? " (sin resolver)" : "")")

  guard let link = DebridLink.from(best.entry) else {
    print("la fuente no tiene URL ni hash")
    exit(1)
  }
  switch link.kind {
  case .directURL(let direct):
    print("URL directa: \(direct)")
  case .torrent:
    print("la fuente es un torrent sin resolver: configura el debrid en el plugin y vuelve a intentar")
    exit(1)
  }

default:
  usage()
}
