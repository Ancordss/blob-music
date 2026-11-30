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

default:
  usage()
}
