import Foundation
import Core

public struct QueueItem: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let identity: TrackIdentity
  public let sources: [Source]

  public init(id: UUID = UUID(), identity: TrackIdentity, sources: [Source]) {
    self.id = id
    self.identity = identity
    self.sources = sources
  }
}

@MainActor
public final class PlaybackController {
  public enum Mode: String, Sendable {
    case bitPerfect, processed
  }

  private let transportFactory: (ResolutionEnvironment.NativeBackend) -> Transport
  private let environment: (ResolutionEnvironment.NativeBackend) -> ResolutionEnvironment
  private let ladder: QualityLadder

  private var queue: [QueueItem] = []
  private var cursor = 0
  private var transport: Transport?

  public private(set) var current: Candidate?
  public private(set) var currentItem: QueueItem?
  public private(set) var lastError: TransportError?
  public private(set) var mode: Mode = .bitPerfect
  public var overrides: [Override] = []

  public init(transportFactory: @escaping (ResolutionEnvironment.NativeBackend) -> Transport,
              environment: @escaping (ResolutionEnvironment.NativeBackend) -> ResolutionEnvironment,
              ladder: QualityLadder = .standard) {
    self.transportFactory = transportFactory
    self.environment = environment
    self.ladder = ladder
  }

  public var activeCapabilities: TransportCapabilities { transport?.capabilities ?? [] }
  public var isBitPerfect: Bool { transport?.isBitPerfect ?? false }
  public var queueSnapshot: [QueueItem] { queue }
  public var cursorIndex: Int { cursor }

  public func enqueue(_ item: QueueItem) { queue.append(item) }

  public func replaceQueue(_ items: [QueueItem], startAt index: Int = 0) {
    queue = items
    cursor = min(max(0, index), max(0, items.count - 1))
  }

  @discardableResult
  public func start(_ item: QueueItem, at ms: Int = 0) async throws -> Candidate {
    if let existing = queue.firstIndex(of: item) {
      cursor = existing
    } else {
      queue.append(item)
      cursor = queue.count - 1
    }
    return try await load(item, at: ms)
  }

  @discardableResult
  public func next() async throws -> Candidate? {
    guard cursor + 1 < queue.count else { return nil }
    cursor += 1
    return try await load(queue[cursor], at: 0)
  }

  @discardableResult
  public func previous() async throws -> Candidate? {
    guard cursor > 0 else { return nil }
    cursor -= 1
    return try await load(queue[cursor], at: 0)
  }

  public func pause() async { await transport?.pause() }
  public func resume() async throws { try await transport?.play() }

  public func seek(to ms: Int) async throws { try await transport?.seek(to: ms) }

  public func positionMs() async -> Int { await transport?.positionMs ?? 0 }

  public func stop() async {
    await transport?.stop()
    transport = nil
    current = nil
    currentItem = nil
  }

  /// Cambiar de backend exige recargar: el transport anterior no sirve.
  public func setDSPEnabled(_ enabled: Bool) async throws {
    mode = enabled ? .processed : .bitPerfect
    guard let item = currentItem else { return }
    let position = await positionMs()
    _ = try await load(item, at: position)
  }

  private func load(_ item: QueueItem, at ms: Int) async throws -> Candidate {
    let env = environment(mode == .bitPerfect ? .bitPerfect : .processed)
    let candidates = Resolver.resolve(identityId: item.identity.id, sources: item.sources,
                                      ladder: ladder, overrides: overrides, env: env)
    guard !candidates.isEmpty else {
      lastError = .playbackFailed("sin fuentes disponibles")
      throw TransportError.playbackFailed("sin fuentes disponibles")
    }

    var lastFailure: TransportError?
    for candidate in candidates {
      let transport = transportFactory(env.nativeBackend)
      do {
        try await transport.load(candidate, startAt: ms)
        try await transport.play()
        self.transport = transport
        self.current = candidate
        self.currentItem = item
        self.lastError = nil
        observe(transport)
        return candidate
      } catch let error as TransportError {
        lastFailure = error
        if case .deviceRejected = error, mode == .bitPerfect {
          mode = .processed
          return try await load(item, at: ms)
        }
      }
    }

    let failure = lastFailure ?? .playbackFailed("todas las fuentes fallaron")
    lastError = failure
    throw failure
  }

  private func observe(_ transport: Transport) {
    Task { [weak self] in
      for await event in transport.events {
        guard let self else { return }
        switch event {
        case .ended:
          guard self.transport === transport else { continue }
          _ = try? await self.next()
        case .failed(let error):
          guard self.transport === transport else { continue }
          self.lastError = error
        case .position, .stopped, .resampled:
          continue
        }
      }
    }
  }
}
