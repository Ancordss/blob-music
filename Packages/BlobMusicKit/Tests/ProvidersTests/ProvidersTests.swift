import Testing
@testable import Providers

@Suite("Providers")
struct ProvidersTests {
  @Test func flacIsSupported() {
    #expect(ProvidersModule.supportedExtensions.contains("flac"))
  }
}
