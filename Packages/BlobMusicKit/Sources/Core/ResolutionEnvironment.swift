public struct ResolutionEnvironment: Sendable {
  public enum NativeBackend: String, Codable, Sendable {
    case bitPerfect, processed
  }

  public let availableProviders: Set<String>
  public let authorizedProviders: Set<String>
  public let nativeBackend: NativeBackend
  public let isOffline: Bool

  public init(availableProviders: Set<String>, authorizedProviders: Set<String>,
              nativeBackend: NativeBackend, isOffline: Bool) {
    self.availableProviders = availableProviders
    self.authorizedProviders = authorizedProviders
    self.nativeBackend = nativeBackend
    self.isOffline = isOffline
  }
}
