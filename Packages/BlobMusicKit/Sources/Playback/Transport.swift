import Core

public enum TransportOperation: String, Sendable {
  case seek, setVolume, setQuality, next
}

public enum TransportError: Error, Equatable, Sendable {
  case unsupported(TransportOperation)
  case fileMissing(String)
  case deviceRejected(String)
  case playbackFailed(String)
}

public enum TransportEvent: Sendable, Equatable {
  case position(ms: Int)
  case ended
  case stopped
  case failed(TransportError)
  case resampled(from: Int, to: Int)
}

public protocol Transport: AnyObject, Sendable {
  var capabilities: TransportCapabilities { get }
  var isBitPerfect: Bool { get }
  func load(_ candidate: Candidate, startAt ms: Int) async throws
  func play() async throws
  func pause() async
  func seek(to ms: Int) async throws
  func setVolume(_ value: Float) async throws
  func stop() async
  var events: AsyncStream<TransportEvent> { get }
  var positionMs: Int { get async }
}
