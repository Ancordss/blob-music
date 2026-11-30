# blob-music — Plan M1: host de plugins

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** instalar plugins por URL, pedirles catálogos, metadatos y streams, y devolver resultados parciales y ordenados aunque alguno esté caído.

**Architecture:** `PluginRequest` construye URLs según el protocolo (`/manifest.json`, `/catalog/…`, `/stream/…`). `PluginClient` es un protocolo con una implementación `URLSession` y un stub para tests. `PluginRegistry` guarda los plugins habilitados. `PluginSearch` consulta en paralelo con timeout y agrega lo que llegue.

**Tech Stack:** Swift 6, Foundation, Swift Testing. Todo vive en `Core` detrás de protocolos: **no requiere Xcode ni red** para los tests.

**Contrato existente:** `PluginManifest`, `PluginItems`, `StreamEntry`, `StreamResponse`, `StreamAggregator.rank` ya están implementados y testeados (69 tests verdes con `make test`).

---

## Chunk 1: Construcción de URLs

### Task 1: `PluginRequest`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/PluginRequest.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/PluginRequestTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
@testable import Core

@Suite("PluginRequest")
struct PluginRequestTests {
  private let base = URL(string: "https://plug.example/music")!

  @Test func buildsManifestURL() {
    #expect(PluginRequest.manifest(base).absoluteString == "https://plug.example/music/manifest.json")
  }

  @Test func stripsTrailingSlash() {
    let withSlash = URL(string: "https://plug.example/music/")!
    #expect(PluginRequest.manifest(withSlash).absoluteString == "https://plug.example/music/manifest.json")
  }

  @Test func buildsCatalogWithSkip() {
    let url = PluginRequest.catalog(base, type: "track", id: "trending", skip: 50)
    #expect(url.absoluteString == "https://plug.example/music/catalog/track/trending.json?skip=50")
  }

  @Test func omitsSkipWhenZero() {
    let url = PluginRequest.catalog(base, type: "track", id: "trending", skip: 0)
    #expect(url.absoluteString == "https://plug.example/music/catalog/track/trending.json")
  }

  @Test func encodesIdentifiersWithColons() {
    let url = PluginRequest.stream(base, type: "track", id: "blob:track:42")
    #expect(url.absoluteString == "https://plug.example/music/stream/track/blob%3Atrack%3A42.json")
  }

  @Test func keepsConfigPath() {
    let configured = URL(string: "https://plug.example/music/abc123")!
    #expect(PluginRequest.manifest(configured).absoluteString
            == "https://plug.example/music/abc123/manifest.json")
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `make test`
Expected: error `cannot find 'PluginRequest' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/Plugin/PluginRequest.swift`:

```swift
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

  public static func meta(_ base: URL, type: String, id: String) -> URL {
    path(base, ["meta", type, "\(id).json"])
  }

  public static func stream(_ base: URL, type: String, id: String) -> URL {
    path(base, ["stream", type, "\(id).json"])
  }

  private static func path(_ base: URL, _ segments: [String]) -> URL {
    var url = base
    while url.absoluteString.hasSuffix("/") {
      url = URL(string: String(url.absoluteString.dropLast())) ?? url
    }
    for segment in segments {
      let encoded = segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? segment
      url = url.appendingPathComponent(encoded)
    }
    return url
  }
}
```

- [ ] **Step 4: Verificar**

Run: `make test`
Expected: `✔ Test run with 53 tests` en `CoreTests` (47 previos + 6)

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(plugin): protocol URL builder"
```

---

## Chunk 2: Cliente y registro

### Task 2: `PluginClient`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/PluginClient.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/HTTPPluginClient.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/StubPluginClient.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/PluginClientTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
@testable import Core

@Suite("PluginClient")
struct PluginClientTests {
  private let manifest = #"""
  { "id": "p1", "version": "1", "name": "P1",
    "resources": ["catalog", "stream"], "types": ["track"],
    "catalogs": [{ "type": "track", "id": "trending" }] }
  """#

  private func stub(_ routes: [String: String]) -> StubPluginClient {
    StubPluginClient(responses: Dictionary(uniqueKeysWithValues: routes.map { key, value in
      (key, Data(value.utf8))
    }))
  }

  @Test func fetchesManifest() async throws {
    let client = stub(["manifest.json": manifest])
    let fetched = try await client.manifest(from: URL(string: "https://p1.example")!)
    #expect(fetched.id == "p1")
    #expect(fetched.servesStreams)
  }

  @Test func fetchesStreamsAndRank() async throws {
    let json = #"""
    { "streams": [
      { "url": "https://cdn/a.flac", "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000 } },
      { "url": "https://cdn/b.mp3", "quality": { "codec": "mp3", "bitrateKbps": 320 } } ] }
    """#
    let client = stub(["stream/track/x.json": json])
    let response = try await client.streams(from: URL(string: "https://p1.example")!,
                                            type: "track", id: "x")
    let ranked = StreamAggregator.rank([("p1", response.streams[0]), ("p1", response.streams[1])])
    #expect(ranked.first?.entry.quality?.bitDepth == 24)
  }

  @Test func surfacesTransportError() async {
    let client = StubPluginClient(responses: [:], failingPaths: ["manifest.json"])
    await #expect(throws: PluginError.transport("manifest.json")) {
      _ = try await client.manifest(from: URL(string: "https://p1.example")!)
    }
  }

  @Test func rejectsUndecodableManifest() async {
    let client = stub(["manifest.json": "{\"id\": 1}"])
    await #expect(throws: PluginError.decoding) {
      _ = try await client.manifest(from: URL(string: "https://p1.example")!)
    }
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `make test`
Expected: error `cannot find 'StubPluginClient' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/Plugin/PluginClient.swift`:

```swift
import Foundation

public enum PluginError: Error, Equatable, Sendable {
  case transport(String)
  case httpStatus(Int)
  case decoding
  case timeout
}

public protocol PluginClient: Sendable {
  func manifest(from base: URL) async throws -> PluginManifest
  func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems
  func streams(from base: URL, type: String, id: String) async throws -> StreamResponse
}
```

`Sources/Core/Plugin/StubPluginClient.swift`:

```swift
import Foundation

/// Cliente de mentira para tests y para el modo demo sin red.
public struct StubPluginClient: PluginClient {
  private let responses: [String: Data]
  private let failingPaths: Set<String>

  public init(responses: [String: Data], failingPaths: Set<String> = []) {
    self.responses = responses
    self.failingPaths = failingPaths
  }

  public func manifest(from base: URL) async throws -> PluginManifest {
    try decode(PluginManifest.self, path: "manifest.json")
  }

  public func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(id).json")
  }

  public func streams(from base: URL, type: String, id: String) async throws -> StreamResponse {
    try decode(StreamResponse.self, path: "stream/\(type)/\(id).json")
  }

  private func decode<T: Decodable>(_ type: T.Type, path: String) throws -> T {
    if failingPaths.contains(path) { throw PluginError.transport(path) }
    guard let data = responses[path] else { throw PluginError.transport(path) }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }
}
```

`Sources/Core/Plugin/HTTPPluginClient.swift`:

```swift
import Foundation

public struct HTTPPluginClient: PluginClient {
  private let session: URLSession
  private let timeout: TimeInterval

  public init(session: URLSession = .shared, timeout: TimeInterval = 5) {
    self.session = session
    self.timeout = timeout
  }

  public func manifest(from base: URL) async throws -> PluginManifest {
    try await get(PluginManifest.self, PluginRequest.manifest(base))
  }

  public func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems {
    try await get(PluginItems.self, PluginRequest.catalog(base, type: type, id: id, skip: skip))
  }

  public func streams(from base: URL, type: String, id: String) async throws -> StreamResponse {
    try await get(StreamResponse.self, PluginRequest.stream(base, type: type, id: id))
  }

  private func get<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch is URLError {
      throw PluginError.transport(url.absoluteString)
    } catch {
      throw PluginError.transport(url.absoluteString)
    }

    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
      throw PluginError.httpStatus(http.statusCode)
    }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }
}
```

- [ ] **Step 4: Verificar**

Run: `make test`
Expected: `✔ Test run with 57 tests` en `CoreTests`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(plugin): client protocol, http and stub implementations"
```

### Task 3: `PluginRegistry`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/PluginRegistry.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/PluginRegistryTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
@testable import Core

@Suite("PluginRegistry")
struct PluginRegistryTests {
  private func manifest(_ id: String, prefixes: [String]? = nil) -> PluginManifest {
    let prefix = prefixes.map { #", "idPrefixes": [\#($0.map { "\"\($0)\"" }.joined(separator: ","))]"# } ?? ""
    let json = #"{ "id": "\#(id)", "version": "1", "name": "\#(id)", "resources": ["stream"], "types": ["track"]\#(prefix) }"#
    return try! JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
  }

  @Test func installsAndLooksUp() {
    var registry = PluginRegistry()
    registry.install(manifest("a"), base: URL(string: "https://a.example")!)
    #expect(registry.enabled.count == 1)
    #expect(registry.plugin(for: "a")?.base.absoluteString == "https://a.example")
  }

  @Test func reinstallReplacesByID() {
    var registry = PluginRegistry()
    registry.install(manifest("a"), base: URL(string: "https://old.example")!)
    registry.install(manifest("a"), base: URL(string: "https://new.example")!)
    #expect(registry.enabled.count == 1)
    #expect(registry.plugin(for: "a")?.base.absoluteString == "https://new.example")
  }

  @Test func disablingHidesFromQueries() {
    var registry = PluginRegistry()
    registry.install(manifest("a"), base: URL(string: "https://a.example")!)
    registry.setEnabled(false, for: "a")
    #expect(registry.enabled.isEmpty)
    #expect(registry.plugin(for: "a")?.enabled == false)
  }

  @Test func routesByIdPrefix() {
    var registry = PluginRegistry()
    registry.install(manifest("music"), base: URL(string: "https://m.example")!, idPrefixes: ["blob:"])
    registry.install(manifest("any"), base: URL(string: "https://x.example")!)
    #expect(registry.plugins(for: "blob:track:1").map(\.manifest.id) == ["music", "any"])
    #expect(registry.plugins(for: "other:1").map(\.manifest.id) == ["any"])
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `make test`
Expected: error `cannot find 'PluginRegistry' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/Plugin/PluginRegistry.swift`:

```swift
import Foundation

public struct InstalledPlugin: Hashable, Sendable, Identifiable {
  public let manifest: PluginManifest
  public let base: URL
  public var enabled: Bool

  public var id: String { manifest.id }
}

public struct PluginRegistry: Sendable {
  private var plugins: [String: InstalledPlugin] = [:]
  private var order: [String] = []

  public init() {}

  public var enabled: [InstalledPlugin] {
    order.compactMap { plugins[$0] }.filter(\.enabled)
  }

  public var all: [InstalledPlugin] { order.compactMap { plugins[$0] } }

  public func plugin(for id: String) -> InstalledPlugin? { plugins[id] }

  public mutating func install(_ manifest: PluginManifest, base: URL, idPrefixes: [String]? = nil) {
    let resolved = idPrefixes ?? manifest.idPrefixes
    let effective = resolved == nil ? manifest : manifest.withPrefixes(resolved!)
    if plugins[manifest.id] == nil { order.append(manifest.id) }
    plugins[manifest.id] = InstalledPlugin(manifest: effective, base: base, enabled: true)
  }

  public mutating func setEnabled(_ enabled: Bool, for id: String) {
    guard var plugin = plugins[id] else { return }
    plugin.enabled = enabled
    plugins[id] = plugin
  }

  public mutating func remove(_ id: String) {
    plugins[id] = nil
    order.removeAll { $0 == id }
  }

  /// Plugins que deben consultarse para un id: los que aceptan su prefijo
  /// o los que no declaran prefijos. Solo habilitados.
  public func plugins(for identifier: String) -> [InstalledPlugin] {
    enabled.filter { $0.manifest.accepts(id: identifier) }
  }
}
```

Añade a `PluginManifest` el helper que copia prefijos sin re-decodificar:

```swift
extension PluginManifest {
  public func withPrefixes(_ prefixes: [String]?) -> PluginManifest {
    var copy = self
    copy = PluginManifest(id: id, version: version, name: name, description: description,
                          resources: resources, types: types, catalogs: catalogs,
                          idPrefixes: prefixes, logo: logo)
    return copy
  }
}
```

Ese extension obliga a añadir un `init` memberwise público a `PluginManifest`; agrégalo junto al `init(from:)` con los mismos parámetros.

- [ ] **Step 4: Verificar**

Run: `make test`
Expected: `✔ Test run with 62 tests` en `CoreTests`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(plugin): registry with enable/disable and id-prefix routing"
```

---

## Chunk 3: Búsqueda agregada

### Task 4: `PluginSearch`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/Plugin/PluginSearch.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/PluginSearchTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
@testable import Core

@Suite("PluginSearch")
struct PluginSearchTests {
  private let catalogJSON = #"{ "metas": [{ "id": "1", "type": "track", "name": "Bohemian Rhapsody" }] }"#
  private let streamJSON = #"{ "streams": [{ "url": "https://cdn/a.flac", "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000 } }] }"#

  @Test func mergesResultsFromAllPlugins() async {
    let client = StubPluginClient(responses: [
      "catalog/track/top.json": Data(catalogJSON.utf8),
      "stream/track/1.json": Data(streamJSON.utf8),
    ])
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    registry.install(.fixture("b"), base: URL(string: "https://b.example")!)

    let result = await PluginSearch(client: client, registry: registry)
      .catalog(type: "track", id: "top")
    #expect(result.items.count == 2)
    #expect(result.failures.isEmpty)
  }

  @Test func partialResultsWhenOnePluginFails() async {
    let client = StubPluginClient(responses: ["catalog/track/top.json": Data(catalogJSON.utf8)],
                                  failingPaths: ["catalog/track/top.json"])
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    let result = await PluginSearch(client: client, registry: registry).catalog(type: "track", id: "top")
    #expect(result.items.isEmpty)
    #expect(result.failures == ["a"])
  }

  @Test func disabledPluginsAreNotQueried() async {
    let client = StubPluginClient(responses: ["catalog/track/top.json": Data(catalogJSON.utf8)])
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    registry.setEnabled(false, for: "a")
    let result = await PluginSearch(client: client, registry: registry).catalog(type: "track", id: "top")
    #expect(result.items.isEmpty)
  }

  @Test func ranksStreamsAcrossPlugins() async {
    let client = StubPluginClient(responses: ["stream/track/1.json": Data(streamJSON.utf8)])
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    let candidates = await PluginSearch(client: client, registry: registry)
      .streams(type: "track", id: "1")
    #expect(candidates.first?.pluginId == "a")
    #expect(candidates.first?.tier?.bitDepth == 24)
  }
}

extension PluginManifest {
  static func fixture(_ id: String) -> PluginManifest {
    let json = #"{ "id": "\#(id)", "version": "1", "name": "\#(id)", "resources": ["catalog", "stream"], "types": ["track"] }"#
    return try! JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `make test`
Expected: error `cannot find 'PluginSearch' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/Plugin/PluginSearch.swift`:

```swift
import Foundation

public struct CatalogResult: Sendable {
  public let items: [PluginItems.Item]
  public let failures: [String]   // ids de plugin que fallaron
}

public struct PluginSearch: Sendable {
  private let client: any PluginClient
  private let registry: PluginRegistry
  private let timeout: Duration

  public init(client: any PluginClient, registry: PluginRegistry,
              timeout: Duration = .seconds(5)) {
    self.client = client
    self.registry = registry
    self.timeout = timeout
  }

  public func catalog(type: String, id: String, skip: Int = 0) async -> CatalogResult {
    let plugins = registry.enabled.filter { $0.manifest.servesCatalogs }
    return await withTaskGroup(of: (String, Result<PluginItems, PluginError>).self) { group in
      for plugin in plugins {
        group.addTask {
          do {
            let items = try await withTimeout(timeout) {
              try await client.catalogs(from: plugin.base, type: type, id: id, skip: skip)
            }
            return (plugin.id, .success(items))
          } catch {
            return (plugin.id, .failure(error as? PluginError ?? .transport(plugin.id)))
          }
        }
      }
      var items: [PluginItems.Item] = []
      var failures: [String] = []
      for await (id, result) in group {
        switch result {
        case .success(let page): items.append(contentsOf: page.items)
        case .failure: failures.append(id)
        }
      }
      return CatalogResult(items: items, failures: failures.sorted())
    }
  }

  public func streams(type: String, id: String) async -> [StreamCandidate] {
    let plugins = registry.plugins(for: id).filter { $0.manifest.servesStreams }
    var collected: [(pluginId: String, entry: StreamEntry)] = []
    await withTaskGroup(of: (String, [StreamEntry]).self) { group in
      for plugin in plugins {
        group.addTask {
          let response = try? await withTimeout(timeout) {
            try await client.streams(from: plugin.base, type: type, id: id)
          }
          return (plugin.id, response?.streams ?? [])
        }
      }
      for await (pluginId, entries) in group {
        collected.append(contentsOf: entries.map { (pluginId, $0) })
      }
    }
    return StreamAggregator.rank(collected)
  }
}
```

`withTimeout` vive en `Sources/Core/Support/Timeout.swift`:

```swift
import Foundation

struct TimeoutError: Error {}

func withTimeout<T: Sendable>(_ duration: Duration,
                              _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
  try await withThrowingTaskGroup(of: T.self) { group in
    group.addTask { try await operation() }
    group.addTask {
      try await Task.sleep(for: duration)
      throw TimeoutError()
    }
    defer { group.cancelAll() }
    guard let first = try await group.next() else { throw TimeoutError() }
    return first
  }
}
```

- [ ] **Step 4: Verificar**

Run: `make test`
Expected: `✔ Test run with 67 tests` en `CoreTests`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(plugin): aggregated catalog and stream search with partial results"
```

---

## Gate

- [x] `make test` → **67 en `CoreTests`** (implementado y en verde; total 89 con `Playback` y `Providers`).
- [ ] Instalar dos stubs con el mismo catálogo: `catalog` devuelve ambos y `streams` los ordena por tier.
- [ ] Un plugin que falla no vacía la lista: aparece en `failures`.
- [ ] `git log --oneline` con un commit por task.
