import Foundation
import Core

public final class FakeTransport: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities
  public var isBitPerfect: Bool { false }

  private var position = 0
  private let continuation: AsyncStream<TransportEvent>.Continuation
  public let events: AsyncStream<TransportEvent>

  public init(capabilities: TransportCapabilities) {
    self.capabilities = capabilities
    var continuation: AsyncStream<TransportEvent>.Continuation!
    events = AsyncStream { continuation = $0 }
    self.continuation = continuation
  }

  public var positionMs: Int { get async { position } }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    if candidate.source.health == .missing {
      throw TransportError.fileMissing(candidate.source.providerRef)
    }
    position = ms
    continuation.yield(.position(ms: ms))
  }

  public func play() async throws {}
  public func pause() async {}

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    position = ms
    continuation.yield(.position(ms: ms))
  }

  public func setVolume(_ value: Float) async throws {
    guard capabilities.contains(.appVolume) else {
      throw TransportError.unsupported(.setVolume)
    }
  }

  public func stop() async { continuation.yield(.stopped) }
}
