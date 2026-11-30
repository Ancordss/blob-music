import Testing
@testable import Core

@Suite("Version")
struct VersionTests {
  @Test func versionIsExposed() {
    #expect(BlobMusic.version == "0.1.0")
  }
}
