import Foundation
import Testing
import AVFoundation
import Core
@testable import Playback

@Suite("EngineOutputTests")
struct EngineOutputTests {
  private func makeCAF(seconds: Double) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings,
                               commonFormat: .pcmFormatFloat32, interleaved: false)
    let frames = AVAudioFrameCount(44_100 * seconds)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
    buffer.frameLength = frames
    try file.write(from: buffer)
    return url
  }

  private func candidate(_ path: String) -> Candidate {
    Candidate(source: Source(providerId: "local", providerRef: path,
                             tier: QualityTier(codec: .wav, bitDepth: 24,
                                               sampleRateHz: 44_100, bitrateKbps: 0),
                             method: .localFile),
              capabilities: [.seek], isBitPerfect: false)
  }

  @Test func seekMovesPositionForward() async throws {
    let url = try makeCAF(seconds: 2)
    let engine = EngineOutput()
    try await engine.load(candidate(url.path), startAt: 0)
    try await engine.seek(to: 500)
    #expect(await engine.positionMs >= 400)
    await engine.stop()
  }

  @Test func stopEmitsStoppedAndNeverEnded() async throws {
    let url = try makeCAF(seconds: 2)
    let engine = EngineOutput()
    try await engine.load(candidate(url.path), startAt: 0)
    await engine.stop()
    var seen: [TransportEvent] = []
    for await event in engine.events {
      seen.append(event)
      if event == .stopped { break }
    }
    #expect(seen == [.stopped])
  }

  @Test func seekDoesNotEmitEnded() async throws {
    let url = try makeCAF(seconds: 2)
    let engine = EngineOutput()
    try await engine.load(candidate(url.path), startAt: 0)
    try await engine.seek(to: 300)
    try await Task.sleep(nanoseconds: 150_000_000)
    var events: [TransportEvent] = []
    for await event in engine.events {
      events.append(event)
      if events.count >= 3 { break }
    }
    #expect(!events.contains(.ended))
    await engine.stop()
  }

  @Test func missingFileIsRejected() async {
    let engine = EngineOutput()
    await #expect(throws: TransportError.fileMissing("/no/existe.caf")) {
      try await engine.load(candidate("/no/existe.caf"), startAt: 0)
    }
  }
}
