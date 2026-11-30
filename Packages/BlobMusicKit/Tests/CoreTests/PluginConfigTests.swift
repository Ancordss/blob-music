import Foundation
import Testing
@testable import Core

@Suite("PluginManifest.configUrl")
struct PluginManifestConfigUrlTests {
  @Test func decodesConfigUrl() throws {
    let json = #"""
    { "id": "org.blobmusic.soulseek", "version": "1.0.0", "name": "Soulseek",
      "resources": ["stream"], "types": ["track"],
      "configUrl": "/settings" }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.configUrl == "/settings")
  }

  @Test func missingConfigUrlIsNil() throws {
    let json = #"""
    { "id": "demo", "version": "1", "name": "Demo",
      "resources": ["catalog"], "types": ["track"] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.configUrl == nil)
  }
}
