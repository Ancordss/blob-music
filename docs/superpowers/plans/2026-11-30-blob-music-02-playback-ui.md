# blob-music — Plan 2: playback y UI

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** una app macOS que escanea una carpeta real, reproduce por HAL directo o por AVAudioEngine, mantiene la cola con fallback entre fuentes y expone la UI editorial con el inspector de fuentes.

**Architecture:** `Playback` añade `Transport`, `HALOutput`, `EngineOutput` y `PlaybackController`. La UI no tiene datos de mentira: `AppModel` escanea `~/Music/blob-music`, construye `QueueItem`s desde los tags, y todo lo que muestra sale de `Resolver` o del `Transport` activo.

**Tech Stack:** Swift 6.0, macOS 14+, SwiftUI, AudioToolbox/CoreAudio, AVFoundation, Swift Testing, XcodeGen.

**Contrato del Plan 1:** `Candidate(source:capabilities:isBitPerfect:)`, `TransportCapabilities`, `Source`, `TrackIdentity`, `Resolver.resolve(identityId:sources:ladder:overrides:env:)`, `QualityLadder.position(of:)`, `LocalScanner.scan(_:) -> ScanResult`.

**Diferido a propósito:** gapless y crossfade no se anuncian como capacidad en M2. Anunciar `gapless` sin implementarlo haría que la UI mintiera, que es exactamente lo que el ADR 0002 prohíbe.

## Prerrequisitos

- Xcode 16+ (`sudo xcode-select -s /Applications/Xcode.app`).
- Plan 1 completo y en verde.
- Un dispositivo de salida real y al menos dos FLAC para el gate.

---

## Chunk 1: Targets

### Task 1: `Playback` y app

**Files:**
- Modify: `Packages/BlobMusicKit/Package.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/Transport.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/FakeTransport.swift`
- Create: `Packages/BlobMusicKit/Tests/PlaybackTests/TransportTests.swift`
- Create: `App/project.yml`
- Create: `App/Sources/BlobMusicApp.swift`

- [ ] **Step 1: Manifiesto**

Añadir a `products`:

```swift
    .library(name: "Playback", targets: ["Playback"]),
```

y a `targets`:

```swift
    .target(name: "Playback", dependencies: ["Core"]),
    .testTarget(name: "PlaybackTests", dependencies: ["Playback", "Core"]),
```

- [ ] **Step 2: Protocolo**

`Sources/Playback/Transport.swift`:

```swift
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
```

- [ ] **Step 3: Test**

`Tests/PlaybackTests/TransportTests.swift`:

```swift
import Foundation
import Testing
import Core
@testable import Playback

@Suite("Transport")
struct TransportTests {
  private func candidate(_ tier: QualityTier) -> Candidate {
    Candidate(source: Source(providerId: "local", providerRef: "/tmp/x.flac",
                             tier: tier, method: .localFile),
              capabilities: [.seek], isBitPerfect: false)
  }

  @Test func fakeRejectsUndeclaredOperations() async {
    let transport = FakeTransport(capabilities: [.hostQueue])
    await #expect(throws: TransportError.unsupported(.seek)) {
      try await transport.seek(to: 1)
    }
    await #expect(throws: TransportError.unsupported(.setVolume)) {
      try await transport.setVolume(0.5)
    }
  }

  @Test func fakeAcceptsDeclaredOperations() async throws {
    let transport = FakeTransport(capabilities: [.seek, .appVolume])
    try await transport.load(candidate(QualityTier(codec: .flac, bitDepth: 24,
                                                  sampleRateHz: 96_000, bitrateKbps: 0)),
                             startAt: 10)
    try await transport.seek(to: 500)
    try await transport.setVolume(0.5)
    #expect(await transport.positionMs == 500)
  }
}
```

- [ ] **Step 4: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "TransportTests/"`
Expected: error `cannot find 'FakeTransport' in scope`

- [ ] **Step 5: Implementar el doble**

`Sources/Playback/FakeTransport.swift`:

```swift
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
```

- [ ] **Step 6: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "TransportTests/"`
Expected: `✔ Test run with 2 tests passed`

El filtro va anclado con `/` porque `--filter` es una regex sin anclar: `--filter Transport` también casaría `FakeTransport` de otras suites.

- [ ] **Step 7: Proyecto**

`App/project.yml`:

```yaml
name: BlobMusic
options:
  bundleIdPrefix: com.blobmusic
  deploymentTarget:
    macOS: "14.0"
packages:
  BlobMusicKit:
    path: ../Packages/BlobMusicKit
targets:
  BlobMusic:
    type: application
    platform: macOS
    sources: [Sources]
    info:
      path: Info.plist
      properties:
        CFBundleName: blob-music
        LSMinimumSystemVersion: "14.0"
    dependencies:
      - { package: BlobMusicKit, product: Core }
      - { package: BlobMusicKit, product: Playback }
      - { package: BlobMusicKit, product: Store }
      - { package: BlobMusicKit, product: Providers }
    settings:
      base:
        SWIFT_VERSION: "6.0"
        CODE_SIGN_IDENTITY: "-"
        CODE_SIGNING_REQUIRED: "NO"
schemes:
  BlobMusic:
    build:
      targets:
        BlobMusic: all
    run:
      config: Debug
```

- [ ] **Step 8: App mínima**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI

@main
struct BlobMusicApp: App {
  var body: some Scene {
    WindowGroup {
      Text("blob-music").frame(minWidth: 1_100, minHeight: 700)
    }
  }
}
```

- [ ] **Step 9: Verificar**

```bash
brew install xcodegen
cd App && xcodegen generate
xcodebuild -project BlobMusic.xcodeproj -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 10: Commit**

```bash
git add Packages App && git commit -m "feat(playback): transport protocol and app target"
```

---

## Chunk 2: Backend procesado

### Task 2: `EngineOutput`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/EngineOutput.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/EngineOutputTests.swift`

- [ ] **Step 1: Test**

```swift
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
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "EngineOutputTests/"`
Expected: error `cannot find 'EngineOutput' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/EngineOutput.swift`:

```swift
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
  }

  public func pause() async { player.pause() }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard file != nil else { throw TransportError.playbackFailed("nada cargado") }
    player.stop()
    schedule(from: max(0, ms))
    player.play()
    continuation.yield(.position(ms: max(0, ms)))
  }

  public func setVolume(_ value: Float) async throws {
    guard capabilities.contains(.appVolume) else {
      throw TransportError.unsupported(.setVolume)
    }
    engine.mainMixerNode.outputVolume = min(max(value, 0), 1)
  }

  public func stop() async {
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
    player.scheduleSegment(file, startingFrame: startFrame, frameCount: remaining, at: nil) {
      guard token == self.generation else { return }
      signal.yield(.ended)
    }
  }
}
```

`scheduleSegment` lee del disco bajo demanda: no retiene el archivo en RAM, a diferencia de un `AVAudioPCMBuffer` con todo el resto.

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "EngineOutputTests/"`
Expected: `✔ Test run with 4 tests passed`

Si `seekDoesNotEmitEnded` falla con `.ended`, el token de generación no se está comprobando y cada seek saltaría de pista.

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): AVAudioEngine transport with generation-guarded segments"
```

---

## Chunk 3: Backend bit-perfect

### Task 3: `AudioDevice`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/AudioDevice.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/AudioDeviceTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
@testable import Playback

@Suite("AudioDeviceTests")
struct AudioDeviceTests {
  @Test func nearestRatePicksClosest() {
    let rates: [Double] = [44_100, 48_000, 96_000]
    #expect(AudioDevice.nearestRate(target: 88_200, among: rates) == 96_000)
    #expect(AudioDevice.nearestRate(target: 44_100, among: rates) == 44_100)
  }

  @Test func nearestRateWithNoRatesReturnsTarget() {
    #expect(AudioDevice.nearestRate(target: 48_000, among: []) == 48_000)
  }

  @Test func nearestRateTieIsDeterministic() {
    #expect(AudioDevice.nearestRate(target: 72_000, among: [48_000, 96_000]) == 48_000)
  }

  @Test func verdictComparesRateThenFormat() {
    let file = Bits(bitDepth: 24, sampleRateHz: 96_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: file) == .bitPerfect)
    let lower = Bits(bitDepth: 24, sampleRateHz: 48_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: lower) == .resampled(from: 96_000, to: 48_000))
    let asFloat = Bits(bitDepth: 32, sampleRateHz: 96_000, isFloat: true, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: asFloat) == .converted)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "AudioDeviceTests/"`
Expected: error `cannot find 'AudioDevice' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/AudioDevice.swift`:

```swift
import Foundation
import CoreAudio
import Darwin

public struct Bits: Hashable, Sendable {
  public let bitDepth: Int
  public let sampleRateHz: Int
  public let isFloat: Bool
  public let channels: Int

  public init(bitDepth: Int, sampleRateHz: Int, isFloat: Bool, channels: Int) {
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.isFloat = isFloat
    self.channels = channels
  }
}

public enum BitPerfectVerdict: Equatable, Sendable {
  case bitPerfect
  case resampled(from: Int, to: Int)
  case converted
}

public enum AudioDevice {
  public static func nearestRate(target: Double, among rates: [Double]) -> Double {
    guard let best = rates.min(by: { abs($0 - target) < abs($1 - target) }) else { return target }
    return best
  }

  public static func verdict(file: Bits, device: Bits) -> BitPerfectVerdict {
    if file.sampleRateHz != device.sampleRateHz {
      return .resampled(from: file.sampleRateHz, to: device.sampleRateHz)
    }
    if file.isFloat != device.isFloat || file.bitDepth != device.bitDepth
        || file.channels != device.channels {
      return .converted
    }
    return .bitPerfect
  }

  public static func defaultOutputDevice() -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                            &address, 0, nil, &size, &device)
    return status == noErr && device != 0 ? device : nil
  }

  @discardableResult
  public static func takeHogMode(_ device: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var pid: pid_t = getpid()
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<pid_t>.size), &pid) == noErr
  }

  @discardableResult
  public static func releaseHogMode(_ device: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var pid: pid_t = -1
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<pid_t>.size), &pid) == noErr
  }

  public static func nominalSampleRate(_ device: AudioDeviceID) -> Double? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var rate = Float64(0)
    var size = UInt32(MemoryLayout<Float64>.size)
    let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
    return status == noErr ? rate : nil
  }

  @discardableResult
  public static func setNominalSampleRate(_ device: AudioDeviceID, _ rate: Double) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value = rate
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<Double>.size), &value) == noErr
  }

  public static func deviceStreamFormat(_ device: AudioDeviceID) -> Bits? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamFormat,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
    var asbd = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &asbd) == noErr else {
      return nil
    }
    return Bits(bitDepth: Int(asbd.mBitsPerChannel),
                sampleRateHz: Int(asbd.mSampleRate),
                isFloat: asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                channels: Int(asbd.mChannelsPerFrame))
  }

  public static func availableRates(_ device: AudioDeviceID) -> [Double] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(0)
    guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    let count = Int(size) / MemoryLayout<AudioValueRange>.size
    var ranges = [AudioValueRange](repeating: AudioValueRange(mMinimum: 0, mMaximum: 0),
                                   count: count)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &ranges) == noErr else {
      return []
    }
    return ranges.flatMap { $0.mMinimum == $0.mMaximum ? [$0.mMinimum] : [$0.mMinimum, $0.mMaximum] }
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "AudioDeviceTests/"`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Spike de hardware**

`App/Sources/Spikes/HogModeSpike.swift` (temporal, se borra al final del task):

```swift
import Playback

enum HogModeSpike {
  static func run() {
    guard let device = AudioDevice.defaultOutputDevice() else { print("sin dispositivo"); return }
    print("rate antes:", AudioDevice.nominalSampleRate(device) ?? -1)
    print("formato:", AudioDevice.deviceStreamFormat(device) as Any)
    print("hog:", AudioDevice.takeHogMode(device))
    print("rates:", AudioDevice.availableRates(device))
    print("set 96k:", AudioDevice.setNominalSampleRate(device, 96_000))
    print("rate después:", AudioDevice.nominalSampleRate(device) ?? -1)
    print("release:", AudioDevice.releaseHogMode(device))
  }
}
```

Llamarlo una vez desde `BlobMusicApp` con `onAppear`, mirar la consola y documentar en `docs/spikes/hog-mode.md`:

```md
# Hog mode — <Mac>, macOS <versión>
hog: <true|false> · set 96k: <true|false> · rate después: <valor>
Conclusión: bit-perfect alcanzable / no alcanzable
```

Si `hog: false`, cerrar apps de audio y repetir. Si sigue fallando, `HALOutput` siempre reportará `isBitPerfect = false` y la UI lo dirá; eso es un resultado válido, no un bloqueo.

- [ ] **Step 6: Commit**

```bash
git add Packages docs/spikes && git commit -m "feat(playback): device layer, format inspection and hog-mode spike"
```

### Task 4: `HALOutput`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/PCMRing.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/HALOutput.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/PCMRingTests.swift`

- [ ] **Step 1: Test del ring**

```swift
import Testing
@testable import Playback

@Suite("PCMRingTests")
struct PCMRingTests {
  @Test func writeThenReadPreservesOrder() {
    let ring = PCMRing(capacity: 8)
    #expect(ring.write([1, 2, 3, 4]) == 4)
    #expect(ring.read(count: 4) == [1, 2, 3, 4])
    #expect(ring.read(count: 4).isEmpty)
  }

  @Test func writeDoesNotOverwriteUnreadSamples() {
    let ring = PCMRing(capacity: 4)
    #expect(ring.write([1, 2, 3]) == 3)
    _ = ring.read(count: 2)
    #expect(ring.write([4, 5, 6]) == 3)
    #expect(ring.read(count: 5) == [3, 4, 5, 6])
  }

  @Test func availableTracksPendingSamples() {
    let ring = PCMRing(capacity: 8)
    _ = ring.write([1, 2, 3])
    #expect(ring.available == 3)
    _ = ring.read(count: 1)
    #expect(ring.available == 2)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "PCMRingTests/"`
Expected: error `cannot find 'PCMRing' in scope`

- [ ] **Step 3: Implementar el ring**

`Sources/Playback/PCMRing.swift`:

```swift
import Foundation

public final class PCMRing: @unchecked Sendable {
  private var storage: [Float]
  private var readIndex = 0
  private var writeIndex = 0
  private var count = 0
  private let lock = NSLock()

  public init(capacity: Int) {
    storage = [Float](repeating: 0, count: max(1, capacity))
  }

  public var available: Int {
    lock.lock(); defer { lock.unlock() }
    return count
  }

  @discardableResult
  public func write(_ samples: [Float]) -> Int {
    lock.lock(); defer { lock.unlock() }
    var written = 0
    for sample in samples where count < storage.count {
      storage[writeIndex] = sample
      writeIndex = (writeIndex + 1) % storage.count
      count += 1
      written += 1
    }
    return written
  }

  public func read(count requested: Int) -> [Float] {
    lock.lock(); defer { lock.unlock() }
    let n = min(requested, count)
    guard n > 0 else { return [] }
    var out = [Float](repeating: 0, count: n)
    for i in 0..<n {
      out[i] = storage[readIndex]
      readIndex = (readIndex + 1) % storage.count
    }
    count -= n
    return out
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "PCMRingTests/"`
Expected: `✔ Test run with 3 tests passed`

- [ ] **Step 5: Implementar `HALOutput`**

`Sources/Playback/HALOutput.swift`:

```swift
import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Core

public final class HALOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities = [.seek, .rateMatch, .hostQueue]
  public private(set) var isBitPerfect = false

  private var unit: AudioUnit?
  private var device: AudioDeviceID = 0
  private var file: AVAudioFile?
  private var ring: PCMRing?
  private var producer: Task<Void, Never>?
  private var segmentStartMs = 0
  private var channels = 2
  private var sampleRate: Double = 44_100
  private var fileBits = Bits(bitDepth: 0, sampleRateHz: 0, isFloat: true, channels: 2)

  private let continuation: AsyncStream<TransportEvent>.Continuation
  public let events: AsyncStream<TransportEvent>

  public init() {
    var continuation: AsyncStream<TransportEvent>.Continuation!
    events = AsyncStream { continuation = $0 }
    self.continuation = continuation
  }

  public var positionMs: Int { get async { segmentStartMs } }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    let url = URL(fileURLWithPath: candidate.source.providerRef)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw TransportError.fileMissing(url.path)
    }
    await stop()

    let opened = try AVAudioFile(forReading: url)
    file = opened
    sampleRate = opened.processingFormat.sampleRate
    channels = Int(opened.processingFormat.channelCount)
    fileBits = Bits(bitDepth: candidate.source.tier.bitDepth,
                    sampleRateHz: candidate.source.tier.sampleRateHz,
                    isFloat: false,
                    channels: channels)

    guard let output = AudioDevice.defaultOutputDevice() else {
      throw TransportError.deviceRejected("sin dispositivo de salida")
    }
    device = output
    let gotHog = AudioDevice.takeHogMode(output)
    var rateOK = AudioDevice.setNominalSampleRate(output, sampleRate)
    if !rateOK {
      let fallback = AudioDevice.nearestRate(target: sampleRate,
                                             among: AudioDevice.availableRates(output))
      rateOK = AudioDevice.setNominalSampleRate(output, fallback)
      if rateOK { continuation.yield(.resampled(from: Int(sampleRate), to: Int(fallback))) }
    }

    let deviceBits = AudioDevice.deviceStreamFormat(output)
      ?? Bits(bitDepth: 0, sampleRateHz: Int(sampleRate), isFloat: true, channels: channels)
    let verdict = AudioDevice.verdict(file: fileBits, device: deviceBits)
    isBitPerfect = gotHog && rateOK && verdict == .bitPerfect

    try makeUnit()
    try startProducer(from: max(0, ms))
    guard AudioUnitInitialize(unit!) == noErr else {
      throw TransportError.deviceRejected("no se pudo inicializar el AudioUnit")
    }
  }

  public func play() async throws {
    guard let unit else { throw TransportError.playbackFailed("nada cargado") }
    guard AudioOutputUnitStart(unit) == noErr else {
      throw TransportError.playbackFailed("no arrancó")
    }
  }

  public func pause() async {
    if let unit { AudioOutputUnitStop(unit) }
  }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard let file else { throw TransportError.playbackFailed("nada cargado") }
    producer?.cancel()
    ring = nil
    file.framePosition = AVAudioFramePosition(Double(ms) / 1000 * file.processingFormat.sampleRate)
    try startProducer(from: ms)
  }

  public func setVolume(_ value: Float) async throws {
    throw TransportError.unsupported(.setVolume)
  }

  public func stop() async {
    producer?.cancel()
    producer = nil
    if let unit {
      AudioOutputUnitStop(unit)
      AudioUnitUninitialize(unit)
      AudioComponentInstanceDispose(unit)
    }
    unit = nil
    ring = nil
    file = nil
    if device != 0 { AudioDevice.releaseHogMode(device) }
    device = 0
    isBitPerfect = false
    continuation.yield(.stopped)
  }

  // MARK: - private

  private func makeUnit() throws {
    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Output,
      componentSubType: kAudioUnitSubType_HALOutput,
      componentManufacturer: kAudioUnitManufacturer_Apple,
      componentFlags: 0, componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else {
      throw TransportError.deviceRejected("sin componente HAL")
    }
    var created: AudioUnit?
    guard AudioComponentInstanceNew(component, &created) == noErr, let created else {
      throw TransportError.deviceRejected("no se pudo crear el AudioUnit")
    }
    unit = created

    var deviceID = device
    guard AudioUnitSetProperty(created, kAudioOutputUnitProperty_CurrentDevice,
                               kAudioUnitScope_Global, 0, &deviceID,
                               UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else {
      throw TransportError.deviceRejected("HAL rechazó el dispositivo")
    }

    var format = AudioStreamBasicDescription(
      mSampleRate: sampleRate,
      mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: UInt32(4 * channels),
      mFramesPerPacket: 1,
      mBytesPerFrame: UInt32(4 * channels),
      mChannelsPerFrame: UInt32(channels),
      mBitsPerChannel: 32,
      mReserved: 0)
    guard AudioUnitSetProperty(created, kAudioUnitProperty_StreamFormat,
                               kAudioUnitScope_Input, 0, &format,
                               UInt32(MemoryLayout<AudioStreamBasicDescription>.size)) == noErr else {
      throw TransportError.deviceRejected("formato rechazado")
    }

    var callback = AURenderCallbackStruct(
      inputProc: { inRefCon, _, _, _, frames, ioData in
        guard let ioData else { return noErr }
        let output = Unmanaged<HALOutput>.fromOpaque(inRefCon).takeUnretainedValue()
        return output.render(frames: frames, ioData: ioData)
      },
      inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
    AudioUnitSetProperty(created, kAudioUnitProperty_SetRenderCallback,
                         kAudioUnitScope_Input, 0, &callback,
                         UInt32(MemoryLayout<AURenderCallbackStruct>.size))
  }

  private func startProducer(from ms: Int) throws {
    guard let file else { return }
    segmentStartMs = ms
    let ring = PCMRing(capacity: Int(sampleRate) * channels * 2)
    self.ring = ring
    file.framePosition = AVAudioFramePosition(Double(ms) / 1000 * sampleRate)

    let signal = continuation
    let channelCount = channels
    producer = Task.detached(priority: .userInitiated) {
      while !Task.isCancelled, file.framePosition < file.length {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                           frameCapacity: 2048) else { break }
        guard (try? file.read(into: buffer, frameCount: 2048)) != nil else { break }
        guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
        let frames = Int(buffer.frameLength)
        var interleaved = [Float](repeating: 0, count: frames * channelCount)
        for frame in 0..<frames {
          for channel in 0..<channelCount {
            interleaved[frame * channelCount + channel] = data[channel][frame]
          }
        }
        while ring.write(interleaved) < interleaved.count && !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 2_000_000)
        }
      }
      if !Task.isCancelled { signal.yield(.ended) }
    }
  }

  fileprivate func render(frames: AVAudioFrameCount,
                          ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
    guard let ring else { return noErr }
    let buffers = UnsafeMutableAudioBufferListPointer(ioData)
    let samples = ring.read(count: Int(frames) * channels)
    guard !samples.isEmpty, let first = buffers.first,
          let target = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
    for i in 0..<samples.count { target[i] = samples[i] }
    segmentStartMs += Int(Double(samples.count / max(1, channels)) / sampleRate * 1000)
    return noErr
  }
}
```

`isBitPerfect` solo es `true` si se obtuvo hog mode, el dispositivo aceptó el rate exacto y el ASBD real del dispositivo coincide en rate/formato/canales con el archivo. Si algo no coincide, es `false` — la app nunca declara bit-perfect una ruta que convierte.

- [ ] **Step 6: Verificar build y hardware**

```bash
swift build --package-path Packages/BlobMusicKit
cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`. Con un FLAC 24/96, en `Audio MIDI Setup` el dispositivo debe pasar a 96000 Hz durante la reproducción; si no pasa, `isBitPerfect` debe ser `false`.

- [ ] **Step 7: Commit**

```bash
git add Packages && git commit -m "feat(playback): HAL output with hog mode, ASBD verdict and ring buffer"
```

---

## Chunk 4: Controlador

### Task 5: `PlaybackController`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/PlaybackController.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/PlaybackControllerTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
import Core
@testable import Playback

@MainActor
@Suite("PlaybackControllerTests")
struct PlaybackControllerTests {
  private let flac = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  private let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256)

  private func item(_ sources: [Source]) -> QueueItem {
    QueueItem(identity: TrackIdentity(id: UUID(), title: "T", baseTitle: "t", edition: "",
                                      artistCredit: "A", artistKey: "a", durationMs: 1000,
                                      isrc: nil, mbid: nil, confidence: 0),
              sources: sources)
  }

  private func source(_ provider: String, _ ref: String, _ tier: QualityTier,
                      health: SourceHealth = .ok) -> Source {
    Source(providerId: provider, providerRef: ref, tier: tier, method: .localFile, health: health)
  }

  private func controller(_ factory: @escaping (ResolutionEnvironment.NativeBackend) -> Transport,
                          providers: Set<String> = ["local", "apple"]) -> PlaybackController {
    PlaybackController(
      transportFactory: factory,
      environment: { backend in
        ResolutionEnvironment(availableProviders: providers, authorizedProviders: ["apple"],
                              nativeBackend: backend, isOffline: false)
      })
  }

  @Test func fallsBackToNextCandidate() async throws {
    let failing = source("local", "/no/existe.flac", flac, health: .missing)
    let ok = source("apple", "/tmp/ok.caf", aac)
    let c = controller({ _ in FakeTransport(capabilities: [.seek, .hostQueue]) })
    let chosen = try await c.start(item([failing, ok]))
    #expect(chosen.source.providerId == "apple")
  }

  @Test func emptyEnvironmentThrows() async {
    let c = controller({ _ in FakeTransport(capabilities: [.hostQueue]) }, providers: [])
    await #expect(throws: TransportError.self) {
      try await c.start(item([source("local", "/a", flac)]))
    }
  }

  @Test func nextAdvancesAndStopsAtEnd() async throws {
    let c = controller({ _ in FakeTransport(capabilities: [.seek, .hostQueue]) })
    try await c.start(item([source("local", "/a", flac)]))
    try await c.enqueue(item([source("local", "/b", flac)]))
    #expect(try await c.next()?.source.providerRef == "/b")
    #expect(try await c.next() == nil)
  }

  @Test func enablingDSPReloadsWithNewBackend() async throws {
    let c = controller({ backend in
      backend == .bitPerfect
        ? FakeTransport(capabilities: [.rateMatch, .seek])
        : FakeTransport(capabilities: [.equalizer, .seek])
    })
    try await c.start(item([source("local", "/a", flac)]))
    #expect(c.activeCapabilities.contains(.rateMatch))
    try await c.setDSPEnabled(true)
    #expect(c.activeCapabilities.contains(.equalizer))
    #expect(c.activeCapabilities.contains(.rateMatch) == false)
  }

  @Test func stopClearsCurrent() async throws {
    let c = controller({ _ in FakeTransport(capabilities: [.seek]) })
    try await c.start(item([source("local", "/a", flac)]))
    await c.stop()
    #expect(c.current == nil)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "PlaybackControllerTests/"`
Expected: error `cannot find 'PlaybackController' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/PlaybackController.swift`:

```swift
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
```

`setDSPEnabled` recarga y espera; sin eso el test pasaría por accidente con el transport viejo.

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "PlaybackControllerTests/"`
Expected: `✔ Test run with 5 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): controller with fallback, backend reload and queue"
```

---

## Chunk 5: UI

### Task 6: Modelo de app con datos reales

**Files:**
- Create: `App/Sources/AppModel.swift`
- Create: `App/Sources/AppModel+Library.swift`

- [ ] **Step 1: Modelo**

`App/Sources/AppModel.swift`:

```swift
import Foundation
import Observation
import Core
import Playback

@MainActor
@Observable
final class AppModel {
  enum NavSection: String, CaseIterable {
    case album = "Álbum", library = "Biblioteca", queue = "Cola"
  }

  struct InspectorSource: Identifiable, Hashable {
    let id: UUID
    let providerId: String
    let providerName: String
    let tierLabel: String
    let methodLabel: String
    let isHighRes: Bool
    let isLossy: Bool
    let isBitPerfect: Bool
    let capabilities: [Capability]
    let source: Source
  }

  struct Capability: Identifiable, Hashable {
    let id: String
    let name: String
    let enabled: Bool
  }

  var section: NavSection = .album
  var inspectorOpen = false
  var inspected: Int?
  var selectedProviderId: String?
  var searchText = ""

  private(set) var items: [QueueItem] = []
  private(set) var libraryPath: URL?
  private(set) var errorMessage: String?
  private(set) var isPlaying = false
  var dspEnabled = false {
    didSet { Task { try? await controller.setDSPEnabled(dspEnabled) } }
  }

  let controller: PlaybackController
  private let overridesBox: Box = Box()

  init(controller: PlaybackController) {
    self.controller = controller
  }

  // MARK: - derivados

  func candidate(_ item: QueueItem) -> Candidate? {
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: dspEnabled ? .processed : .bitPerfect,
                                    isOffline: false)
    return Resolver.resolve(identityId: item.identity.id, sources: item.sources,
                            ladder: .standard, overrides: overridesBox.value, env: env).first
  }

  func label(_ item: QueueItem) -> String {
    guard let candidate = candidate(item) else { return "—" }
    return candidate.source.tier.label
  }

  func inspectorSources(for item: QueueItem) -> [InspectorSource] {
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: dspEnabled ? .processed : .bitPerfect,
                                    isOffline: false)
    return Resolver.resolve(identityId: item.identity.id, sources: item.sources,
                            ladder: .standard, overrides: overridesBox.value, env: env)
      .map { candidate in
        InspectorSource(id: UUID(), providerId: candidate.source.providerId,
                        providerName: "Local", tierLabel: candidate.source.tier.label,
                        methodLabel: dspEnabled ? "AVAudioEngine · procesado" : "HAL · bit-perfect",
                        isHighRes: candidate.source.tier.bitDepth >= 24,
                        isLossy: !candidate.source.tier.isLossless,
                        isBitPerfect: candidate.isBitPerfect,
                        capabilities: Self.capabilities(for: candidate.capabilities),
                        source: candidate.source)
      }
  }

  static func capabilities(for caps: TransportCapabilities) -> [Capability] {
    [("seek", caps.contains(.seek)), ("gapless", caps.contains(.gapless)),
     ("rate match", caps.contains(.rateMatch)), ("volumen de app", caps.contains(.appVolume)),
     ("EQ / crossfade", caps.contains(.equalizer)), ("cola propia", caps.contains(.hostQueue))]
      .map { Capability(id: $0.0, name: $0.0, enabled: $0.1) }
  }

  var nowTitle: String {
    guard let item = controller.currentItem else { return "—" }
    return "\(item.identity.title) — \(item.identity.artistCredit)"
  }

  var badgeLabel: String { controller.current?.source.tier.label ?? "—" }

  var subtitle: String {
    guard let candidate = controller.current else { return "sin reproducción" }
    let route = controller.isBitPerfect ? "bit-perfect" : (dspEnabled ? "procesado" : "sin hog mode")
    return "\(candidate.source.tier.label) · Local · \(route)"
  }

  // MARK: - acciones

  func play(_ index: Int) async {
    guard items.indices.contains(index) else { return }
    do {
      _ = try await controller.start(items[index])
      isPlaying = true
      errorMessage = nil
    } catch {
      errorMessage = (error as? TransportError).map(String.init(describing:)) ?? "\(error)"
      isPlaying = false
    }
  }

  func togglePlay() async {
    if isPlaying {
      await controller.pause()
      isPlaying = false
    } else if controller.currentItem == nil {
      await play(controller.cursorIndex)
    } else {
      try? await controller.resume()
      isPlaying = true
    }
  }

  func next() async {
    do {
      _ = try await controller.next()
      isPlaying = controller.current != nil
    } catch {
      errorMessage = "\(error)"
      isPlaying = false
    }
  }

  func previous() async {
    _ = try? await controller.previous()
  }

  func openInspector(_ index: Int) {
    inspected = index
    selectedProviderId = items.indices.contains(index) ? candidate(items[index])?.source.providerId : nil
    inspectorOpen = true
  }

  func closeInspector() { inspectorOpen = false }

  func pin() {
    guard let index = inspected, items.indices.contains(index),
          let source = selectedSource else { return }
    let override = Override(id: UUID(), identityId: items[index].identity.id,
                            preferredProviderId: source.providerId,
                            preferredSourceRef: source.source.providerRef,
                            createdAt: Date(), deletedAt: nil)
    overridesBox.value.removeAll { $0.identityId == override.identityId }
    overridesBox.value.append(override)
    controller.overrides = overridesBox.value
  }

  var selectedSource: InspectorSource? {
    guard let index = inspected, items.indices.contains(index) else { return nil }
    let sources = inspectorSources(for: items[index])
    return sources.first { $0.providerId == selectedProviderId } ?? sources.first
  }
}

/// Caja de referencia para mutar overrides desde `@Observable` sin exponer storage.
final class Box {
  var value: [Override] = []
}
```

- [ ] **Step 2: Carga de la biblioteca**

`App/Sources/AppModel+Library.swift`:

```swift
import Foundation
import Core
import Providers

extension AppModel {
  static var defaultLibrary: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Music/blob-music", isDirectory: true)
  }

  func bootstrap() async {
    libraryPath = Self.defaultLibrary
    do {
      try FileManager.default.createDirectory(at: Self.defaultLibrary,
                                              withIntermediateDirectories: true)
      let scan = try await Task.detached(priority: .userInitiated) {
        try LocalScanner(reader: AVFileTagReader()).scan([Self.defaultLibrary])
      }.value
      items = scan.files.enumerated().map { index, file in
        let identity = TrackIdentity(id: UUID(), title: file.tags.title,
                                     baseTitle: EditionParser.parse(file.tags.title).baseTitle,
                                     edition: EditionParser.parse(file.tags.title).edition,
                                     artistCredit: file.tags.artist,
                                     artistKey: ArtistKey.normalize(file.tags.artist),
                                     durationMs: file.tags.durationMs,
                                     isrc: nil, mbid: nil,
                                     confidence: 0.5)
        let source = Source(providerId: "local", providerRef: file.url.path,
                            tier: file.tier, method: .localFile, health: .ok,
                            isMeasured: file.isMeasured, lastVerifiedAt: Date())
        _ = index
        return QueueItem(identity: identity, sources: [source])
      }
      controller.replaceQueue(items, startAt: 0)
      errorMessage = items.isEmpty ? "Carpeta vacía: copia audio en ~/Music/blob-music" : nil
    } catch {
      errorMessage = "No se pudo escanear: \(error)"
    }
  }
}
```

`file.isMeasured` lo añade el Plan 1 al `ScannedFile`: `true` cuando el reader leyó el ASBD real del archivo.

- [ ] **Step 3: Verificar compilación del modelo**

```bash
cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`. Si falla en `Box`, es que `@Observable` no admite `let` de tipo clase: convertir `overridesBox` en `var` (no pasó en Swift 6.x).

- [ ] **Step 4: Commit**

```bash
git add App && git commit -m "feat(app): app model backed by scanner, resolver and controller"
```

### Task 7: Vistas

**Files:**
- Create: `App/Sources/Shell/RootView.swift`
- Create: `App/Sources/Shell/TopBar.swift`
- Create: `App/Sources/Shell/TransportBar.swift`
- Create: `App/Sources/Album/QualitySpine.swift`
- Create: `App/Sources/Shell/CommandPalette.swift`
- Create: `App/Sources/Album/AlbumPage.swift`
- Create: `App/Sources/Album/TrackRow.swift`
- Create: `App/Sources/Inspector/SourceInspector.swift`
- Create: `App/Sources/Library/LibraryPage.swift`
- Create: `App/Sources/Queue/QueueView.swift`
- Create: `App/Sources/Shell/EmptyState.swift`
- Modify: `App/Sources/BlobMusicApp.swift`

Referencia visual: `docs/mockups/ui-v2.html` (dirección **instrumento**, ADR 0007). Medidas: sidebar 236, inspector 380, artwork 288, fila 30, micro-etiqueta 9 pt / 0.16 em. Materiales: vibrancy en macOS 14–15, `glassEffect` en 26+; el transporte nunca queda debajo del inspector.

- [ ] **Step 1: App y shell**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI
import Playback

@main
struct BlobMusicApp: App {
  @State private var model: AppModel

  init() {
    let controller = PlaybackController(
      transportFactory: { backend in
        backend == .bitPerfect ? HALOutput() : EngineOutput()
      },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    _model = State(initialValue: AppModel(controller: controller))
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(model)
        .frame(minWidth: 1_100, minHeight: 700)
        .task { await model.bootstrap() }
    }
    .windowStyle(.hiddenTitleBar)
  }
}
```

`App/Sources/Shell/RootView.swift`:

```swift
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    GeometryReader { geometry in
      let pushes = geometry.size.width >= 1_180
      VStack(spacing: 0) {
        TopBar()
        Divider()
        HStack(spacing: 0) {
          content.frame(maxWidth: .infinity, maxHeight: .infinity)
          if model.inspectorOpen && pushes {
            Divider()
            SourceInspector().frame(width: 352)
          }
        }
        Divider()
        TransportBar()
      }
      .overlay(alignment: .trailing) {
        if model.inspectorOpen && !pushes {
          ZStack(alignment: .trailing) {
            Color.black.opacity(0.32).ignoresSafeArea()
              .onTapGesture { model.closeInspector() }
            SourceInspector().frame(width: 352).background(.background)
          }
        }
      }
      .animation(.easeOut(duration: 0.18), value: model.inspectorOpen)
    }
    .onExitCommand { model.closeInspector() }
  }

  @ViewBuilder private var content: some View {
    switch model.section {
    case .album: AlbumPage()
    case .library: LibraryPage()
    case .queue: QueueView()
    }
  }
}
```

`App/Sources/Shell/TopBar.swift`:

```swift
import SwiftUI

struct TopBar: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 26) {
      (Text("blob").bold() + Text("·").foregroundStyle(.tint) + Text("music").bold())
        .font(.system(size: 14.5))
      ForEach(AppModel.NavSection.allCases, id: \.self) { section in
        Button(section.rawValue) {
          model.section = section
          if section != .album { model.closeInspector() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12.5))
        .foregroundStyle(model.section == section ? .primary : .secondary)
      }
      Spacer()
      TextField("Buscar…", text: Binding(get: { model.searchText },
                                         set: { model.searchText = $0 }))
        .textFieldStyle(.roundedBorder)
        .frame(width: 260)
      Toggle("DSP", isOn: Binding(get: { model.dspEnabled },
                                  set: { model.dspEnabled = $0 }))
        .toggleStyle(.switch)
        .font(.system(size: 11))
      Button { model.inspectorOpen.toggle() } label: {
        Image(systemName: "sidebar.trailing")
      }
      .buttonStyle(.plain)
      .keyboardShortcut("i", modifiers: .command)
    }
    .padding(.horizontal, 24)
    .frame(height: 56)
  }
}
```

- [ ] **Step 2: Barra inferior**

`App/Sources/Shell/TransportBar.swift`:

```swift
import SwiftUI

struct TransportBar: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 20) {
      HStack(spacing: 12) {
        RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
          .frame(width: 42, height: 42)
        VStack(alignment: .leading, spacing: 2) {
          Text(model.nowTitle).font(.system(size: 12.5)).lineLimit(1)
          Text(model.subtitle).font(.system(size: 10.5))
            .foregroundStyle(.secondary).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 14) {
        Button { Task { await model.previous() } } label: {
          Image(systemName: "backward.end.fill")
        }
        .keyboardShortcut(.leftArrow, modifiers: .command)

        Button { Task { await model.togglePlay() } } label: {
          Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
        }
        .keyboardShortcut(.space, modifiers: [])

        Button { Task { await model.next() } } label: {
          Image(systemName: "forward.end.fill")
        }
        .keyboardShortcut(.rightArrow, modifiers: .command)

        Text(model.errorMessage ?? "")
          .font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
      }
      .buttonStyle(.plain)
      .frame(width: 360)

      VStack(alignment: .trailing, spacing: 4) {
        Text(model.badgeLabel)
          .font(.system(size: 10))
          .padding(.horizontal, 9).padding(.vertical, 3)
          .overlay(Capsule().strokeBorder(.tint))
          .foregroundStyle(.tint)
        Text(model.controller.isBitPerfect ? "bit-perfect" : "procesado")
          .font(.system(size: 9.5)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(.horizontal, 24)
    .frame(height: 76)
    .background(.bar)
  }
}
```

- [ ] **Step 3: Álbum**

`App/Sources/Album/AlbumPage.swift`:

```swift
import SwiftUI

struct AlbumPage: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        header
        if model.items.isEmpty {
          EmptyState(text: model.errorMessage ?? "Copia audio en ~/Music/blob-music")
        } else {
          rows
        }
      }
      .padding(32)
    }
  }

  private var header: some View {
    HStack(alignment: .bottom, spacing: 36) {
      RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
        .frame(width: 264, height: 264)
      VStack(alignment: .leading, spacing: 8) {
        Text("CARPETA").font(.system(size: 9.5)).tracking(1.4)
          .foregroundStyle(.secondary)
        Text(model.libraryPath?.lastPathComponent ?? "blob-music")
          .font(.system(size: 40, design: .serif))
        Text("\(model.items.count) pistas").font(.system(size: 12.5))
          .foregroundStyle(.secondary)
        HStack(spacing: 10) {
          Button("Reproducir") { Task { await model.play(model.controller.cursorIndex) } }
            .buttonStyle(.borderedProminent)
          Button("Siguiente") { Task { await model.next() } }.buttonStyle(.bordered)
          Button("Fuentes") { model.openInspector(model.controller.cursorIndex) }
            .buttonStyle(.bordered)
        }
        .padding(.top, 8)
      }
    }
  }

  private var rows: some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Text("#").frame(width: 32, alignment: .leading)
        Text("TÍTULO").frame(maxWidth: .infinity, alignment: .leading)
        Text("CALIDAD").frame(width: 118, alignment: .trailing)
        Text("DUR.").frame(width: 56, alignment: .trailing)
      }
      .font(.system(size: 9.5)).tracking(1.3).foregroundStyle(.secondary)
      .padding(.bottom, 8)
      Divider()
      ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
        TrackRow(index: index, item: item)
      }
    }
    .font(.system(size: 12.5))
  }
}
```

`App/Sources/Album/QualitySpine.swift`:

```swift
import SwiftUI
import Core

/// Dos barras: altura = bit depth, color = sample rate. Lee la calidad
/// de un álbum entero sin leer un solo número.
struct QualitySpine: View {
  let tier: QualityTier?

  var body: some View {
    HStack(alignment: .bottom, spacing: 2) {
      Capsule()
        .fill(.secondary.opacity(tier == nil ? 0.2 : 0.45))
        .frame(width: 4, height: bitHeight)
      Capsule()
        .fill(rateColor)
        .frame(width: 4, height: rateHeight)
    }
    .frame(maxHeight: .infinity, alignment: .bottom)
    .help(tier?.label ?? "sin fuente")
  }

  private var bitHeight: CGFloat {
    switch tier?.bitDepth ?? 0 {
    case 24...: 15
    case 16: 9
    default: 5
    }
  }

  private var rateHeight: CGFloat {
    switch tier?.sampleRateHz ?? 0 {
    case 88_000...: 15
    case 44_100...: 9
    default: 5
    }
  }

  private var rateColor: Color {
    guard let tier else { return .secondary.opacity(0.2) }
    return tier.sampleRateHz >= 88_000 ? .green : .secondary.opacity(0.45)
  }
}
```

`App/Sources/Album/TrackRow.swift`:

```swift
import SwiftUI

struct TrackRow: View {
  @Environment(AppModel.self) private var model
  let index: Int
  let item: QueueItem

  private var candidate: Candidate? { model.candidate(item) }

  var body: some View {
    HStack(spacing: 16) {
      QualitySpine(tier: candidate?.source.tier)
        .frame(width: 12, height: 18)
      Text("\(index + 1)").frame(width: 22, alignment: .leading)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
      HStack(spacing: 9) {
        Text(item.identity.title).lineLimit(1)
        Text(item.identity.artistCredit).font(.system(size: 10.5))
          .foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: 0)
      }
      Button { model.openInspector(index) } label: {
        Text(model.label(item))
          .font(.system(size: 10)).tracking(0.4)
          .padding(.horizontal, 9).padding(.vertical, 3)
          .overlay(Capsule().strokeBorder(chipColor))
          .foregroundStyle(chipColor)
      }
      .buttonStyle(.plain)
      .frame(width: 118, alignment: .trailing)
      Text(durationLabel).frame(width: 56, alignment: .trailing)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
    }
    .padding(.vertical, 7)
    .padding(.horizontal, 8)
    .contentShape(Rectangle())
    .onTapGesture { Task { await model.play(index) } }
  }

  private var durationLabel: String {
    let total = item.identity.durationMs / 1000
    return String(format: "%d:%02d", total / 60, total % 60)
  }

  private var chipColor: Color {
    guard let tier = candidate?.source.tier else { return .secondary }
    if !tier.isLossless { return .orange }
    return tier.bitDepth >= 24 ? .primary : .green
  }
}
```

- [ ] **Step 4: Inspector**

`App/Sources/Inspector/SourceInspector.swift`:

```swift
import SwiftUI

struct SourceInspector: View {
  @Environment(AppModel.self) private var model

  private var item: QueueItem? {
    guard let index = model.inspected, model.items.indices.contains(index) else { return nil }
    return model.items[index]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("FUENTES").font(.system(size: 9)).tracking(1.4).foregroundStyle(.secondary)
        Text(item?.identity.title ?? "—").font(.system(size: 14, weight: .semibold))
      }
      .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          Text("ORDENADAS POR QUALITY LADDER")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          if let item {
            HStack(spacing: 6) {
              Text("FUENTE").frame(maxWidth: .infinity, alignment: .leading)
              Text("TIER").frame(width: 62, alignment: .trailing)
              Text("SEEK").frame(width: 26)
              Text("EQ").frame(width: 26)
              Text("GAPL").frame(width: 26)
              Text("BP").frame(width: 22)
            }
            .font(.system(size: 8.5)).tracking(1.1).foregroundStyle(.secondary)

            ForEach(model.inspectorSources(for: item)) { source in
              matrixRow(source)
            }
          }
          Divider().padding(.vertical, 6)
          Text("TRANSPORT CAPABILITIES")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          ForEach(activeCapabilities) { capability in
            HStack {
              Text(capability.name).font(.system(size: 11.5))
              Spacer()
              Text(capability.enabled ? "✓" : "✕")
                .foregroundStyle(capability.enabled ? .green : .orange)
            }
          }
        }
        .padding(22)
      }

      Divider()
      Button("Fijar esta fuente para la pista") { model.pin() }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
        .padding(16)
    }
    .background(.background.secondary)
  }

  private var activeCapabilities: [AppModel.Capability] {
    let playing = model.inspected == model.controller.cursorIndex && model.controller.current != nil
    let caps = playing ? model.controller.activeCapabilities
                       : (model.selectedSource.map { _ in AppModel.capabilities(for: candidateCaps) })
                           ?? []
    return model.selectedSource.map { _ in AppModel.capabilities(for: candidateCaps) }
      ?? AppModel.capabilities(for: caps)
  }

  private var candidateCaps: TransportCapabilities {
    guard let index = model.inspected, model.items.indices.contains(index),
          let candidate = model.candidate(model.items[index]) else { return [] }
    return candidate.capabilities
  }

  private static let matrixKeys = ["seek", "EQ / crossfade", "gapless"]

  private func matrixRow(_ source: AppModel.InspectorSource) -> some View {
    let selected = source.providerId == model.selectedProviderId
    return Button { model.selectedProviderId = source.providerId } label: {
      HStack(spacing: 6) {
        Text(source.providerName)
          .font(.system(size: 11.5)).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(source.tierLabel)
          .font(.system(size: 10.5, design: .monospaced))
          .foregroundStyle(.secondary)
          .frame(width: 62, alignment: .trailing)
        ForEach(Self.matrixKeys, id: \.self) { key in
          let on = source.capabilities.first { $0.name == key }?.enabled == true
          Text(on ? "✓" : "—")
            .font(.system(size: 10))
            .foregroundStyle(on ? .green : .secondary)
            .frame(width: 26)
        }
        Text(source.isBitPerfect ? "✓" : "—")
          .font(.system(size: 10))
          .foregroundStyle(source.isBitPerfect ? .green : .secondary)
          .frame(width: 22)
      }
      .padding(.vertical, 7)
      .padding(.horizontal, 6)
      .contentShape(Rectangle())
      .background(
        RoundedRectangle(cornerRadius: 8)
          .fill(selected ? Color.accentColor.opacity(0.12) : .clear)
          .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(selected ? Color.accentColor.opacity(0.5) : .clear))
      )
    }
    .buttonStyle(.plain)
  }
}
```

- [ ] **Step 5: Biblioteca, cola y estado vacío**

`App/Sources/Library/LibraryPage.swift`:

```swift
import SwiftUI
import Playback

struct LibraryPage: View {
  @Environment(AppModel.self) private var model

  private var groups: [(String, [QueueItem])] {
    Dictionary(grouping: model.items) { $0.identity.artistCredit }
      .map { ($0.key, $0.value) }
      .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text("Artistas").font(.system(size: 22, design: .serif))
        if model.items.isEmpty {
          EmptyState(text: "Sin archivos en ~/Music/blob-music")
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 20)], spacing: 26) {
            ForEach(groups, id: \.0) { artist, items in
              VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
                  .frame(height: 158)
                Text(artist).font(.system(size: 12.5)).lineLimit(1)
                Text("\(items.count) pistas").font(.system(size: 11))
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      .padding(32)
    }
  }
}
```

`App/Sources/Queue/QueueView.swift`:

```swift
import SwiftUI

struct QueueView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text("Cola").font(.system(size: 22, design: .serif))
        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
          HStack {
            Text("\(index + 1)").foregroundStyle(.secondary)
              .frame(width: 24, alignment: .leading)
            Text(item.identity.title)
            if index == model.controller.cursorIndex {
              Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
            }
            Spacer()
            Text(model.label(item)).font(.system(size: 10))
              .foregroundStyle(.secondary)
          }
          .padding(.vertical, 5)
          Divider()
        }
      }
      .padding(32)
      .font(.system(size: 12.5))
    }
  }
}
```

`App/Sources/Shell/EmptyState.swift`:

```swift
import SwiftUI

struct EmptyState: View {
  let text: String

  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: "waveform").font(.system(size: 28)).foregroundStyle(.secondary)
      Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, minHeight: 200)
  }
}
```

- [ ] **Step 6: Build y smoke**

```bash
cd App && xcodegen generate
xcodebuild -scheme BlobMusic -destination 'platform=macOS' build 2>&1 | grep -E "error:|BUILD" | head -20
open "$(xcodebuild -scheme BlobMusic -destination 'platform=macOS' -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR/{print $3; exit}')/BlobMusic.app"
```

Expected, verificable a ojo contra la maqueta:
1. Con dos FLAC en `~/Music/blob-music`, el tracklist los lista con su `label` real (`FLAC 24/96`).
2. Clic en una fila reproduce; `Space` pausa; `⌘→` avanza.
3. Clic en el chip abre el inspector; a ≥1180 pt empuja, por debajo se superpone y `Esc` cierra.
4. Cambiar `DSP` en la top bar recarga la pista y las capacidades del inspector cambian (aparece `volumen de app` y `EQ / crossfade`).
5. `Fijar` guarda el `Override` y el chip de esa fila pasa a ese provider.
6. Con la carpeta vacía, aparece el estado vacío y la app no crashea.

- [ ] **Step 7: Commit**

```bash
git add App && git commit -m "feat(app): editorial UI wired to controller, resolver and scanner"
```

---

## Chunk 6: Gate M2

### Task 8: Audio real

- [ ] **Step 1: Suites**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: `Version` 1, `Quality` 4, `EditionParser` 3 funciones (12 casos), `IdentityResolver` 6, `Resolver` 10, `Store` 1, `Mapper` 4, `Providers` 1, `LocalScanner` 4, `Transport` 2, `EngineOutput` 4, `AudioDevice` 4, `PCMRing` 3, `PlaybackController` 5.

Si una suite no aparece, el filtro o el target no están declarados; no "ajustes" el conteo.

- [ ] **Step 2: Bit-perfect**

1. `ffmpeg -f lavfi -i "sine=frequency=440:duration=30" -ar 96000 -sample_fmt s32 -c:a flac ~/Music/blob-music/test96.flac`
2. Anotar el rate del dispositivo en `Audio MIDI Setup`.
3. Reproducir desde la app; anotar el rate y el texto de la barra inferior.

Expected: el dispositivo pasa a 96000 Hz y la barra dice `bit-perfect`. Si el dispositivo no acepta 96 kHz, dice `procesado` y la app sigue sonando: también es PASS, siempre que el texto diga la verdad.

- [ ] **Step 3: Fallback**

Con la app abierta, renombrar el archivo en reproducción y pulsar `⌘→`.

Expected: la app no crashea, `errorMessage` muestra el fallo si no queda otra fuente, y la siguiente pista suena.

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "chore: M2 verification gate"
```

---

## Siguientes planes

| Hito | Contenido | Prerequisito |
|---|---|---|
| M4 (spec) | `MusicKitTransport`, Apple Library Sync, spike de tier | Apple Developer Program |
| M5 (spec) | `RealDebridProvider`, `CacheTeeServer`, `StreamDecoder`, `TorrentJob` | Plan 2 en verde |
| M6 (spec) | Manifiestos declarativos, `ScriptHost`, permisos | Plan 2 en verde |
| M7 (spec) | CloudKit, outbox, `PlaylistLocal`, target iOS | Plan 2 en verde |

**Diferido explícitamente:** gapless, crossfade real, cambio de fuente en caliente sin cortar (hoy recarga y hace seek) y `directURL` (llega con M5).
