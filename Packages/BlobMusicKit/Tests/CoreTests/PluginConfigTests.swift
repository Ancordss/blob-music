import Foundation
import Testing
@testable import Core

@Suite("PluginManifest.config")
struct PluginManifestConfigTests {
  @Test func decodesConfigFields() throws {
    let json = #"""
    { "id": "org.blobmusic.indexer", "version": "1.1.0", "name": "Indexer",
      "resources": ["stream"], "types": ["track"],
      "config": [
        { "key": "torbox_api_key", "label": "TorBox API key", "secret": true,
          "required": false, "placeholder": "clave de torbox.app" },
        { "key": "carpeta" }
      ] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    let fields = try #require(manifest.config)
    #expect(fields.count == 2)
    #expect(fields[0].key == "torbox_api_key")
    #expect(fields[0].label == "TorBox API key")
    #expect(fields[0].secret == true)
    #expect(fields[0].required == false)
    #expect(fields[0].placeholder == "clave de torbox.app")
    // Sin label el campo se etiqueta con su key; secret/required valen false.
    #expect(fields[1].label == "carpeta")
    #expect(fields[1].secret == nil)
    #expect(fields[1].required == nil)
    #expect(fields[1].placeholder == nil)
  }

  @Test func manifestWithoutConfigHasNone() throws {
    let json = #"""
    { "id": "x", "version": "1", "name": "x", "resources": ["stream"], "types": ["track"] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.config == nil)
  }

  @Test func dropsMalformedFieldsWithoutBreakingTheManifest() throws {
    let json = #"""
    { "id": "x", "version": "1", "name": "x", "resources": ["stream"], "types": ["track"],
      "config": [
        { "key": "buena", "label": "Buena", "secret": "sí" },
        { "label": "sin key" },
        "basura"
      ] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    let fields = try #require(manifest.config)
    #expect(fields.map(\.key) == ["buena"])
    // Un tipo equivocado en `secret` no invalida el campo.
    #expect(fields[0].secret == nil)
  }

  @Test func malformedConfigBlockIsIgnored() throws {
    let json = #"""
    { "id": "x", "version": "1", "name": "x", "resources": ["stream"],
      "types": ["track"], "config": 7 }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.config == nil)
    #expect(manifest.servesStreams)
  }
}

@Suite("PluginConfigStore")
struct PluginConfigStoreTests {
  private func ephemeralDefaults() -> (UserDefaults, String) {
    let name = "com.blobmusic.tests." + UUID().uuidString
    return (UserDefaults(suiteName: name)!, name)
  }

  @Test func storesTrimsAndRemovesValues() throws {
    let (defaults, name) = ephemeralDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let store = PluginConfigStore(defaults: defaults)
    let plugin = "org.blobmusic.indexer"

    #expect(store.values(forPluginId: plugin).isEmpty)
    #expect(!store.hasValues(forPluginId: plugin))

    store.set("  TB-KEY  ", for: "torbox_api_key", pluginId: plugin)
    #expect(store.value("torbox_api_key", forPluginId: plugin) == "TB-KEY")
    #expect(store.hasValues(forPluginId: plugin))

    // Otra instancia del store (otro proceso, mismo dominio) ve lo guardado.
    let reopened = PluginConfigStore(defaults: defaults)
    #expect(reopened.values(forPluginId: plugin) == ["torbox_api_key": "TB-KEY"])

    // Vaciar un valor lo borra; los demás plugins no se tocan.
    store.set("otro", for: "k", pluginId: "otro.plugin")
    store.set("", for: "torbox_api_key", pluginId: plugin)
    #expect(store.value("torbox_api_key", forPluginId: plugin) == nil)
    #expect(store.value("k", forPluginId: "otro.plugin") == "otro")

    store.removeAll(forPluginId: "otro.plugin")
    #expect(store.values(forPluginId: "otro.plugin").isEmpty)
  }

  @Test func headerValueIsBase64JSONAndEmptyWithoutConfig() throws {
    let (defaults, name) = ephemeralDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let store = PluginConfigStore(defaults: defaults)

    #expect(store.headerValue(forPluginId: "p") == "")

    store.set("TB-KEY", for: "torbox_api_key", pluginId: "p")
    store.set("ñandú", for: "nombre", pluginId: "p")

    let encoded = store.headerValue(forPluginId: "p")
    #expect(!encoded.isEmpty)
    let data = try #require(Data(base64Encoded: encoded))
    let decoded = try JSONDecoder().decode([String: String].self, from: data)
    #expect(decoded == ["torbox_api_key": "TB-KEY", "nombre": "ñandú"])
  }
}

// MARK: - Cabecera en los clientes

/// Captura las peticiones de un `URLSession` de test sin tocar la red.
private final class RequestLog: @unchecked Sendable {
  static let shared = RequestLog()
  private let lock = NSLock()
  private var headers: [String: [String: String]] = [:]

  func record(_ request: URLRequest) {
    guard let url = request.url else { return }
    lock.lock()
    headers[url.absoluteString] = request.allHTTPHeaderFields ?? [:]
    lock.unlock()
  }

  func headers(for url: URL) -> [String: String]? {
    lock.lock()
    defer { lock.unlock() }
    return headers[url.absoluteString]
  }
}

final class CapturingURLProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    RequestLog.shared.record(request)
    let body = #"{"id":"p1","version":"1","name":"P1","resources":["stream"],"types":["track"]}"#
    let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                   httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite("Configuración en la petición")
struct PluginConfigHeaderTests {
  private func capturingSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CapturingURLProtocol.self]
    return URLSession(configuration: configuration)
  }

  private func ephemeralDefaults() -> (UserDefaults, String) {
    let name = "com.blobmusic.tests." + UUID().uuidString
    return (UserDefaults(suiteName: name)!, name)
  }

  @Test func httpClientSendsConfigOnEveryRequest() async throws {
    let (defaults, name) = ephemeralDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let store = PluginConfigStore(defaults: defaults)
    store.set("TB-SECRET", for: "torbox_api_key", pluginId: "org.blobmusic.indexer")

    let client = HTTPPluginClient(session: capturingSession(), config: store)
    let base = URL(string: "https://cfg.example")!
    let target = PluginTarget(id: "org.blobmusic.indexer", base: base)

    let manifest = try await client.manifest(from: target)
    #expect(manifest.id == "p1")

    let headers = try #require(RequestLog.shared.headers(for: PluginRequest.manifest(base)))
    let raw = try #require(headers[PluginConfigStore.headerName])
    let decoded = try JSONDecoder().decode(
      [String: String].self, from: try #require(Data(base64Encoded: raw)))
    #expect(decoded == ["torbox_api_key": "TB-SECRET"])
    #expect(headers["Accept"] == "application/json")
  }

  @Test func httpClientOmitsHeaderWithoutConfig() async throws {
    let (defaults, name) = ephemeralDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let client = HTTPPluginClient(session: capturingSession(),
                                  config: PluginConfigStore(defaults: defaults))
    let base = URL(string: "https://noconfig.example")!
    _ = try await client.manifest(from: PluginTarget(id: "vacío", base: base))

    let headers = try #require(RequestLog.shared.headers(for: PluginRequest.manifest(base)))
    #expect(headers[PluginConfigStore.headerName] == nil)
  }

  @Test func stubClientRecordsTheSameHeader() async throws {
    let (defaults, name) = ephemeralDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let store = PluginConfigStore(defaults: defaults)
    store.set("k1", for: "torbox_api_key", pluginId: "p1")

    let stub = StubPluginClient(
      responses: ["stream/track/x.json": Data(#"{"streams":[]}"#.utf8)],
      config: store)
    _ = try await stub.streams(from: PluginTarget(id: "p1",
                                                  base: URL(string: "https://p1.example")!),
                               type: "track", id: "x")

    let raw = try #require(stub.headerSent(for: "stream/track/x.json"))
    let data = try #require(Data(base64Encoded: raw))
    #expect(String(decoding: data, as: UTF8.self) == #"{"torbox_api_key":"k1"}"#)
  }

  @Test func stubWithoutConfigHasNoHeader() async throws {
    let stub = StubPluginClient(
      responses: ["manifest.json": Data(
        #"{"id":"p","version":"1","name":"p","resources":["stream"],"types":["track"]}"#.utf8)])
    _ = try await stub.manifest(from: PluginTarget(id: "p", base: URL(string: "https://p.example")!))
    #expect(stub.headerSent(for: "manifest.json") == nil)
  }
}

// MARK: - Búsqueda agrupada

@Suite("Búsqueda global agrupada")
struct PluginSearchGroupsTests {
  private let itemJSON = #"{ "metas": [{ "id": "t1", "type": "track", "name": "Una canción" }] }"#

  private func manifest(_ id: String, catalogId: String) -> PluginManifest {
    PluginManifest(
      id: id, version: "1", name: "Plugin \(id)",
      resources: [.catalog], types: ["track"],
      catalogs: [.init(type: "track", id: catalogId, name: "Buscar",
                       extra: [.init(name: "search", isRequired: true)])])
  }

  private func registry() -> PluginRegistry {
    var registry = PluginRegistry()
    registry.install(manifest("a", catalogId: "search"), base: URL(string: "https://a.example")!)
    registry.install(manifest("b", catalogId: "search"), base: URL(string: "https://b.example")!)
    registry.install(manifest("c", catalogId: "sinrespuesta"),
                     base: URL(string: "https://c.example")!)
    return registry
  }

  @Test func groupsResultsByPluginAndReportsFailures() async {
    let client = StubPluginClient(responses: [
      "catalog/track/search/search=queen.json": Data(itemJSON.utf8),
    ])
    let result = await PluginSearch(client: client, registry: registry())
      .searchGrouped(type: "track", query: "queen")

    #expect(result.groups.map(\.pluginId) == ["a", "b"])
    #expect(result.groups.map(\.pluginName) == ["Plugin a", "Plugin b"])
    #expect(result.groups.allSatisfy { $0.items.map(\.name) == ["Una canción"] })
    #expect(result.failures == ["c"])
    #expect(result.items.count == 2)
  }

  @Test func flatSearchStillReturnsEverything() async {
    let client = StubPluginClient(responses: [
      "catalog/track/search/search=queen.json": Data(itemJSON.utf8),
    ])
    let result = await PluginSearch(client: client, registry: registry())
      .search(type: "track", query: "queen")
    #expect(result.items.count == 2)
    #expect(result.failures == ["c"])
  }
}
