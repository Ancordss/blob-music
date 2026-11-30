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
    blobmusic-cli resolve <url> <track>    instala, busca fuentes y resuelve la mejor con TorBox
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

  let client = HTTPPluginClient()
  let installed = try await PluginInstaller(client: client).install(from: url)
  var registry = PluginRegistry()
  registry.install(installed.manifest, base: installed.base)

  let candidates = await PluginSearch(client: client, registry: registry)
    .streams(type: "track", id: trackId)
  guard let best = candidates.first else {
    print("sin fuentes para \(trackId)")
    exit(1)
  }
  print("mejor fuente: \(best.pluginId) · \(best.label)")

  guard let link = DebridLink.from(best.entry) else {
    print("la fuente no tiene URL ni hash")
    exit(1)
  }
  switch link.kind {
  case .directURL(let direct):
    print("URL directa: \(direct)")
  case .torrent(let hash, let fileIdx):
    let token = ProcessInfo.processInfo.environment["TORBOX_API_KEY"]
      ?? (try? String(contentsOf: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/blob-music/torbox.token"), encoding: .utf8)) ?? ""
    guard !token.isEmpty else { print("falta la clave de TorBox"); exit(1) }
    let resolved = try await TorBoxProvider(token: token.trimmingCharacters(in: .whitespacesAndNewlines))
      .resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: fileIdx)))
    print("resuelto por TorBox: \(resolved.absoluteString)")
  }

default:
  usage()
}
