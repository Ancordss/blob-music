import Foundation
import AVFoundation
import Core

public final class EngineOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities =
    [.seek, .appVolume, .equalizer, .crossfade, .hostQueue]
  public var isBitPerfect: Bool { false }

  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let equalizer = AVAudioUnitEQ(numberOfBands: 6)
  private var file: AVAudioFile?
  private var segmentStartMs = 0
  private var generation = 0
  private var connected = false
  private var ticker: Task<Void, Never>?

  private let continuation: AsyncStream<TransportEvent>.Continuation
  public let events: AsyncStream<TransportEvent>

  public init() {
    var continuation: AsyncStream<TransportEvent>.Continuation!
    events = AsyncStream { continuation = $0 }
    self.continuation = continuation
    engine.attach(player)
    engine.attach(equalizer)
  }

  public var positionMs: Int {
    get async {
      guard let nodeTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: nodeTime),
            playerTime.sampleRate > 0 else { return segmentStartMs }
      return segmentStartMs + Int(Double(playerTime.sampleTime) / playerTime.sampleRate * 1000)
    }
  }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    let url = URL(fileURLWithPath: candidate.source.providerRef)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw TransportError.fileMissing(url.path)
    }
    let opened = try AVAudioFile(forReading: url)
    // Invalida los completion handlers de segmentos anteriores antes de pararlos.
    generation += 1
    player.stop()
    if engine.isRunning { engine.stop() }

    if !connected {
      engine.connect(player, to: equalizer, format: opened.processingFormat)
      engine.connect(equalizer, to: engine.mainMixerNode, format: opened.processingFormat)
      connected = true
    }

    file = opened
    try engine.start()
    schedule(from: max(0, ms))
  }

  public func play() async throws {
    guard file != nil else { throw TransportError.playbackFailed("nada cargado") }
    if !engine.isRunning { try engine.start() }
    player.play()
    startTicker()
  }

  public func pause() async {
    player.pause()
    ticker?.cancel()
    ticker = nil
  }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard file != nil else { throw TransportError.playbackFailed("nada cargado") }
    // El token sube antes de `player.stop()`: AVAudioPlayerNode también invoca
    // el completion handler de un segmento detenido, y sin esto el seek emitiría
    // `.ended` como si la pista hubiera terminado.
    generation += 1
    player.stop()
    schedule(from: max(0, ms))
    player.play()
    startTicker()
    continuation.yield(.position(ms: max(0, ms)))
  }

  public func setVolume(_ value: Float) async throws {
    guard capabilities.contains(.appVolume) else {
      throw TransportError.unsupported(.setVolume)
    }
    engine.mainMixerNode.outputVolume = min(max(value, 0), 1)
  }

  public func stop() async {
    ticker?.cancel()
    ticker = nil
    generation += 1
    player.stop()
    engine.stop()
    file = nil
    continuation.yield(.stopped)
  }

  // MARK: - private

  /// Programa un segmento desde disco (sin buffer en memoria) y usa una
  /// generación para que los completion handlers de un seek/stop previos
  /// no puedan emitir `.ended`.
  private func schedule(from ms: Int) {
    guard let file else { return }
    generation += 1
    let token = generation
    let rate = file.processingFormat.sampleRate
    let startFrame = AVAudioFramePosition(Double(ms) / 1000 * rate)
    segmentStartMs = ms

    let remaining = file.length - startFrame
    guard remaining > 0 else {
      continuation.yield(.ended)
      return
    }

    let signal = continuation
    player.scheduleSegment(file, startingFrame: startFrame,
                           frameCount: AVAudioFrameCount(remaining), at: nil) {
      [weak self] in
      guard let self, token == self.generation else { return }
      signal.yield(.ended)
    }
  }

  /// Emite `.position` mientras el nodo reproduce: es la única señal de avance
  /// que tiene el resto del sistema, y además mantiene vivo el stream durante
  /// un seek sin terminar la pista.
  private func startTicker() {
    ticker?.cancel()
    ticker = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard let self, !Task.isCancelled else { return }
        guard self.player.isPlaying else { continue }
        self.continuation.yield(.position(ms: await self.positionMs))
      }
    }
  }
}
