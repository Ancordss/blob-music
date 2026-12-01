import Testing
@testable import Core

@Suite("Version")
struct VersionTests {
  @Test func versionIsSemver() {
    let parts = BlobMusic.version.split(separator: ".")
    #expect(parts.count == 3)
    #expect(parts.allSatisfy { Int($0) != nil })
  }
}
