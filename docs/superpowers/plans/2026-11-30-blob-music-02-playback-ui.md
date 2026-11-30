# blob-music — Plan 2: playback y UI

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** una app macOS que reproduce audio local por HAL directo o por AVAudioEngine, mantiene una cola con fallback entre fuentes, y expone la UI editorial con el inspector de fuentes.

**Architecture:** `Playback` añade el protocolo `Transport`, dos implementaciones (`HALOutput` bit-perfect, `EngineOutput` procesado) y `PlaybackController`, que es el único que decide backend, fallback y avance de cola. `App` es SwiftUI puro y solo consume `Candidate`s ya resueltos por `Core`.

**Tech Stack:** Swift 6.0, macOS 14+, SwiftUI, AudioToolbox/CoreAudio, AVFoundation, Swift Testing, XcodeGen.

**Contrato heredado del Plan 1:** `Candidate(source:capabilities:isBitPerfect:)`, `TransportCapabilities`, `Resolver.resolve(identityId:sources:ladder:overrides:env:)`, `QualityLadder.position(of:)`.

## Prerrequisitos

- Xcode 16+ instalado y seleccionado (`sudo xcode-select -s /Applications/Xcode.app`). Sin Xcode no existen SwiftUI, Swift Testing ni el macro `@Model`.
- Plan 1 completado: `swift test --package-path Packages/BlobMusicKit` en verde.
- Para el gate final: un dispositivo de salida real y un FLAC 24/96.

---

## Chunk 1: Targets

### Task 1: Target `Playback` y app

**Files:**
- Modify: `Packages/BlobMusicKit/Package.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/Transport.swift`
- Create: `Packages/BlobMusicKit/Tests/PlaybackTests/TransportTests.swift`
- Create: `App/project.yml`
- Create: `App/Sources/BlobMusicApp.swift`

- [ ] **Step 1: Añadir `Playback` al manifiesto**

En `Package.swift`, dentro de `products` y `targets`:

```swift
    .library(name: "Playback", targets: ["Playback"]),
```

```swift
    .target(name: "Playback", dependencies: ["Core"]),
    .testTarget(name: "PlaybackTests", dependencies: ["Playback", "Core"]),
```

`PlaybackTests` declara `Core` porque los tests construyen `Candidate`s.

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

- [ ] **Step 3: Test que falla**

`Tests/PlaybackTests/TransportTests.swift`:

```swift
import Testing
import Core
@testable import Playback

@Suite("Transport")
struct TransportTests {
  @Test func fakeRejectsUndeclaredOperations() async {
    let transport = FakeTransport(capabilities: [.hostQueue])
    await #expect(throws: TransportError.unsupported(.seek)) { try await transport.seek(to: 1) }
    await #expect(throws: TransportError.unsupported(.setVolume)) {
      try await transport.setVolume(0.5)
    }
  }
}
```

- [ ] **Step 4: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter Transport`
Expected: error `cannot find 'FakeTransport' in scope`

- [ ] **Step 5: Implementar el doble de prueba**

`Sources/Playback/FakeTransport.swift`:

```swift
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

  public func play() async throws { continuation.yield(.position(ms: position)) }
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

Run: `swift test --package-path Packages/BlobMusicKit --filter Transport`
Expected: `✔ Test run with 1 test passed`

- [ ] **Step 7: Proyecto de la app**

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
      - package: BlobMusicKit
        product: Core
      - package: BlobMusicKit
        product: Playback
      - package: BlobMusicKit
        product: Store
      - package: BlobMusicKit
        product: Providers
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

`CODE_SIGN_IDENTITY: "-"` evita el "requires a development team" sin Apple Developer Program. Para MusicKit (M4) habrá que firmar de verdad.

- [ ] **Step 8: App mínima que arranca**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI

@main
struct BlobMusicApp: App {
  var body: some Scene {
    WindowGroup {
      Text("blob-music")
        .frame(minWidth: 1_100, minHeight: 700)
    }
  }
}
```

- [ ] **Step 9: Verificar build**

```bash
brew install xcodegen
cd App && xcodegen generate
xcodebuild -project BlobMusic.xcodeproj -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`. Si dice `does not contain a scheme named BlobMusic`, el bloque `schemes:` no se copió.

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

- [ ] **Step 1: Test con un WAV generado**

```swift
import Testing
import AVFoundation
import Core
@testable import Playback

@Suite("EngineOutput")
struct EngineOutputTests {
  private func makeWav(seconds: Double) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID()).caf")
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
    let url = try makeWav(seconds: 2)
    let engine = EngineOutput()
    try await engine.load(candidate(url.path), startAt: 0)
    try await engine.seek(to: 500)
    #expect(await engine.positionMs >= 400)
    await engine.stop()
  }

  @Test func seekBeforeLoadThrows() async {
    let engine = EngineOutput()
    await #expect(throws: TransportError.playbackFailed("nada cargado")) {
      try await engine.seek(to: 100)
    }
  }

  @Test func stopEmitsStoppedNotEnded() async throws {
    let url = try makeWav(seconds: 1)
    let engine = EngineOutput()
    try await engine.load(candidate(url.path), startAt: 0)
    await engine.stop()
    var seen: [TransportEvent] = []
    for await event in engine.events {
      seen.append(event)
      if event == .stopped { break }
    }
    #expect(seen.contains(.stopped))
    #expect(!seen.contains(.ended))
  }

  @Test func missingFileIsRejected() async {
    let engine = EngineOutput()
    await #expect(throws: TransportError.fileMissing("/no/existe.flac")) {
      try await engine.load(candidate("/no/existe.flac"), startAt: 0)
    }
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter EngineOutput`
Expected: error `cannot find 'EngineOutput' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/EngineOutput.swift`:

```swift
import AVFoundation
import Core

public final class EngineOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities =
    [.seek, .gapless, .appVolume, .equalizer, .crossfade, .hostQueue]
  public var isBitPerfect: Bool { false }

  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let equalizer = AVAudioUnitEQ(numberOfBands: 6)
  private var file: AVAudioFile?
  private var segmentStartMs = 0
  private let chunkFrames: AVAudioFrameCount = 44_100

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
    engine.stop()

    let format = opened.processingFormat
    engine.connect(player, to: equalizer, format: format)
    engine.connect(equalizer, to: engine.mainMixerNode, format: format)
    try engine.start()

    file = opened
    try schedule(from: ms)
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
    try schedule(from: max(0, ms))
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
    player.stop()
    engine.stop()
    file = nil
    continuation.yield(.stopped)
  }

  // MARK: - private

  private func schedule(from ms: Int) throws {
    guard let file else { return }
    let rate = file.processingFormat.sampleRate
    file.framePosition = AVAudioFramePosition(Double(ms) / 1000 * rate)
    segmentStartMs = max(0, ms)

    let remaining = file.length - file.framePosition
    guard remaining > 0 else {
      continuation.yield(.ended)
      return
    }

    var framesLeft = AVAudioFrameCount(min(Int64(chunkFrames), remaining))
    while framesLeft > 0 {
      guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                         frameCapacity: framesLeft) else { break }
      try file.read(into: buffer, frameCount: framesLeft)
      guard buffer.frameLength > 0 else { break }

      let isLast = file.framePosition >= file.length
      let signal = continuation
      player.scheduleBuffer(buffer) {
        if isLast { signal.yield(.ended) }
      }
      framesLeft = AVAudioFrameCount(min(Int64(chunkFrames),
                                         max(0, file.length - file.framePosition)))
    }
  }
}
```

Se programan bloques de ~1 s en vez de un buffer de todo el archivo: un FLAC de 5 min a 24/96 en un solo `AVAudioPCMBuffer` son ~230 MB.

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter EngineOutput`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): chunked AVAudioEngine transport"
```

---

## Chunk 3: Backend bit-perfect

### Task 3: `AudioDevice` (hog mode y rate)

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/AudioDevice.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/AudioDeviceTests.swift`

- [ ] **Step 1: Test de la lógica pura**

```swift
import Testing
import Foundation
@testable import Playback

@Suite("AudioDevice")
struct AudioDeviceTests {
  @Test func nearestRatePicksClosest() {
    let rates: [Double] = [44_100, 48_000, 96_000]
    #expect(AudioDevice.nearestRate(target: 88_200, among: rates) == 96_000)
    #expect(AudioDevice.nearestRate(target: 44_100, among: rates) == 44_100)
  }

  @Test func nearestRateWithEmptyListReturnsTarget() {
    #expect(AudioDevice.nearestRate(target: 48_000, among: []) == 48_000)
  }

  @Test func nearestRateBreaksTiesDeterministically() {
    let rates: [Double] = [48_000, 96_000]
    #expect(AudioDevice.nearestRate(target: 72_000, among: rates) == 48_000)
  }

  @Test func bitPerfectRequiresExactRateAndFormat() {
    let file = Bits(bitDepth: 24, sampleRateHz: 96_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: file) == .bitPerfect)
    let resampled = Bits(bitDepth: 24, sampleRateHz: 48_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: resampled) == .resampled(from: 96_000, to: 48_000))
    let float = Bits(bitDepth: 32, sampleRateHz: 96_000, isFloat: true, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: float) == .converted)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter AudioDevice`
Expected: error `cannot find 'AudioDevice' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/AudioDevice.swift`:

```swift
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

Run: `swift test --package-path Packages/BlobMusicKit --filter AudioDevice`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Spike de hardware (obligatorio antes de `HALOutput`)**

Crear `App/Sources/Spikes/HogModeSpike.swift` temporalmente y ejecutarlo desde la app:

```swift
import CoreAudio
import Playback

enum HogModeSpike {
  static func run() {
    guard let device = AudioDevice.defaultOutputDevice() else { print("sin dispositivo"); return }
    print("rate antes:", AudioDevice.nominalSampleRate(device) ?? -1)
    print("hog:", AudioDevice.takeHogMode(device))
    print("rates:", AudioDevice.availableRates(device))
    print("set 96k:", AudioDevice.setNominalSampleRate(device, 96_000))
    print("rate después:", AudioDevice.nominalSampleRate(device) ?? -1)
    print("release:", AudioDevice.releaseHogMode(device))
  }
}
```

Expected: `hog: true`, `set 96k: true`, `rate después: 96000.0`. Si `hog: false`, otro proceso tiene el dispositivo: cerrar apps de audio y repetir. **Si este spike falla, el bit-perfect no es alcanzable en este Mac y `HALOutput` se declara `isBitPerfect = false` siempre.**

Documentar el resultado en `docs/spikes/hog-mode.md`:

```md
# Hog mode en <modelo de Mac>, macOS <versión>
hog: true/false · set 96k: true/false · rate después: <valor>
Conclusión: bit-perfect alcanzable / no alcanzable
```

- [ ] **Step 6: Commit**

```bash
git add Packages docs/spikes && git commit -m "feat(playback): audio device layer and hardware spike"
```

### Task 4: `HALOutput`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/PCMRing.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/HALOutput.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/PCMRingTests.swift`

- [ ] **Step 1: Test del ring buffer**

```swift
import Testing
@testable import Playback

@Suite("PCMRing")
struct PCMRingTests {
  @Test func writeThenReadPreservesSamples() {
    let ring = PCMRing(capacity: 8)
    #expect(ring.write([1, 2, 3, 4]) == 4)
    #expect(ring.read(count: 4) == [1, 2, 3, 4])
    #expect(ring.read(count: 4).isEmpty)
  }

  @Test func writeWrapsWithoutOverwritingUnreadSamples() {
    let ring = PCMRing(capacity: 4)
    _ = ring.write([1, 2, 3])
    _ = ring.read(count: 2)
    #expect(ring.write([4, 5, 6]) == 3)
    #expect(ring.read(count: 5) == [3, 4, 5, 6])
  }

  @Test func availableReflectsPendingSamples() {
    let ring = PCMRing(capacity: 8)
    _ = ring.write([1, 2, 3])
    #expect(ring.available == 3)
    _ = ring.read(count: 1)
    #expect(ring.available == 2)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter PCMRing`
Expected: error `cannot find 'PCMRing' in scope`

- [ ] **Step 3: Implementar el ring**

`Sources/Playback/PCMRing.swift`:

```swift
import Foundation

/// Buffer circular de floats intercalados, protegido por lock.
/// El callback de render lee; un hilo productor escribe.
public final class PCMRing: @unchecked Sendable {
  private var storage: [Float]
  private var readIndex = 0
  private var writeIndex = 0
  private var count = 0
  private let lock = NSLock()

  public init(capacity: Int) {
    storage = [Float](repeating: 0, count: max(1, capacity))
  }

  public var capacity: Int { storage.count }

  public var available: Int {
    lock.lock(); defer { lock.unlock() }
    return count
  }

  /// Devuelve cuántos samples se escribieron realmente.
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

  /// Devuelve hasta `count` samples; menos si no hay suficientes.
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

Run: `swift test --package-path Packages/BlobMusicKit --filter PCMRing`
Expected: `✔ Test run with 3 tests passed`

- [ ] **Step 5: Implementar `HALOutput`**

`Sources/Playback/HALOutput.swift`:

```swift
import AVFoundation
import AudioToolbox
import CoreAudio
import Core

public final class HALOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities = [.seek, .gapless, .rateMatch, .hostQueue]
  public private(set) var isBitPerfect = false

  private var unit: AudioUnit?
  private var device: AudioDeviceID = 0
  private var file: AVAudioFile?
  private var ring: PCMRing?
  private var producer: Task<Void, Never>?
  private var segmentStartMs = 0
  private var channels = 2
  private var sampleRate: Double = 44_100

  private let continuation: AsyncStream<TransportEvent>.Continuation
  public let events: AsyncStream<TransportEvent>

  public init() {
    var continuation: AsyncStream<TransportEvent>.Continuation!
    events = AsyncStream { continuation = $0 }
    self.continuation = continuation
  }

  public var positionMs: Int { get async { segmentStartMs } }
```

El `positionMs` se actualiza desde el productor, que conoce los frames escritos:

```swift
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
    let actualRate = AudioDevice.nominalSampleRate(output) ?? sampleRate
    let fileBits = Bits(bitDepth: 32, sampleRateHz: Int(sampleRate), isFloat: true, channels: channels)
    let deviceBits = Bits(bitDepth: 32, sampleRateHz: Int(actualRate), isFloat: true, channels: channels)
    isBitPerfect = gotHog && rateOK && AudioDevice.verdict(file: fileBits, device: deviceBits) == .bitPerfect

    try makeUnit()
    try startProducer(from: max(0, ms))
    try startUnit()
  }
```

Nota honesta: `AVAudioFile` entrega PCM float32; el `AudioConverter` interno convierte al formato entero del dispositivo. Por eso `isBitPerfect` solo es `true` cuando el rate coincide exactamente y el dispositivo aceptó el hog mode; si el dispositivo no acepta el formato, el flag queda `false` y la UI lo dice.

```swift
  public func play() async throws {
    guard let unit else { throw TransportError.playbackFailed("nada cargado") }
    AudioOutputUnitStart(unit)
  }

  public func pause() async {
    if let unit { AudioOutputUnitStop(unit) }
  }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard let file else { throw TransportError.playbackFailed("nada cargado") }
    await pause()
    producer?.cancel()
    ring = nil
    file.framePosition = AVAudioFramePosition(Double(ms) / 1000 * file.processingFormat.sampleRate)
    try startProducer(from: ms)
    try await play()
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
                               kAudioUnitScope_Global, 0,
                               &deviceID, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else {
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
      inputProc: { refCon, _, _, _, frames, ioData in
        guard let refCon, let ioData else { return noErr }
        let output = Unmanaged<HALOutput>.fromOpaque(refCon).takeUnretainedValue()
        return output.render(frames: frames, ioData: ioData)
      },
      inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
    AudioUnitSetProperty(created, kAudioUnitProperty_SetRenderCallback,
                         kAudioUnitScope_Input, 0, &callback,
                         UInt32(MemoryLayout<AURenderCallbackStruct>.size))
  }

  private func startUnit() throws {
    guard let unit else { return }
    guard AudioUnitInitialize(unit) == noErr else {
      throw TransportError.deviceRejected("no se pudo inicializar")
    }
    guard AudioOutputUnitStart(unit) == noErr else {
      throw TransportError.playbackFailed("no arrancó")
    }
  }

  private func startProducer(from ms: Int) throws {
    guard let file else { return }
    segmentStartMs = ms
    let ring = PCMRing(capacity: Int(sampleRate) * channels * 4)
    self.ring = ring
    file.framePosition = AVAudioFramePosition(Double(ms) / 1000 * sampleRate)

    let signal = continuation
    producer = Task.detached(priority: .userInitiated) {
      while !Task.isCancelled, file.framePosition < file.length {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: 4096) else { break }
        guard (try? file.read(into: buffer, frameCount: 4096)) != nil else { break }
        guard buffer.frameLength > 0 else { break }
        if let channelData = buffer.floatChannelData {
          let n = Int(buffer.frameLength)
          var interleaved = [Float](repeating: 0, count: n * Int(buffer.format.channelCount))
          for frame in 0..<n {
            for channel in 0..<Int(buffer.format.channelCount) {
              interleaved[frame * Int(buffer.format.channelCount) + channel] =
                channelData[channel][frame]
            }
          }
          while ring.write(interleaved) == 0 && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000)
          }
        }
      }
      if !Task.isCancelled { signal.yield(.ended) }
    }
  }

  fileprivate func render(frames: AVAudioFrameCount,
                          ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
    guard let ring else { return noErr }
    let buffers = UnsafeMutableAudioBufferListPointer(ioData)
    let needed = Int(frames) * channels
    let samples = ring.read(count: needed)
    guard !samples.isEmpty, let first = buffers.first,
          let target = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
    for i in 0..<samples.count { target[i] = samples[i] }
    segmentStartMs += Int(Double(samples.count / max(1, channels)) / sampleRate * 1000)
    return noErr
  }
}
```

- [ ] **Step 6: Compilar y correr el smoke de hardware**

```bash
swift build --package-path Packages/BlobMusicKit
cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`. Después, con un FLAC 24/96:
1. Reproducir; en `Audio MIDI Setup` el dispositivo de salida debe mostrar 96000 Hz.
2. `isBitPerfect` debe ser `true` solo si el rate cambió de verdad.
3. Si el rate no se puede fijar, el evento `.resampled` debe aparecer y el badge debe decir `procesado`.

- [ ] **Step 7: Commit**

```bash
git add Packages && git commit -m "feat(playback): HAL output with hog mode, rate matching and ring buffer"
```

---

## Chunk 4: Controlador

### Task 5: `PlaybackController`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/PlaybackController.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/PlaybackControllerTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
import Core
@testable import Playback

@Suite("PlaybackController")
struct PlaybackControllerTests {
  private let flac = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  private let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256)

  private func item(_ id: UUID, _ sources: [Source]) -> QueueItem {
    QueueItem(identity: TrackIdentity(id: id, title: "T", baseTitle: "t", edition: "",
                                      artistCredit: "A", artistKey: "a", durationMs: 1000,
                                      isrc: nil, mbid: nil, confidence: 0),
              sources: sources)
  }

  private func source(_ provider: String, _ ref: String, _ tier: QualityTier,
                      health: SourceHealth = .ok) -> Source {
    Source(providerId: provider, providerRef: ref, tier: tier,
           method: .localFile, health: health)
  }

  @Test func fallsBackToNextCandidateOnFailure() async throws {
    let failing = source("local", "/no/existe.flac", flac, health: .missing)
    let ok = source("apple", "/tmp/ok.caf", aac)
    let controller = PlaybackController(
      transportFactory: { _ in FakeTransport(capabilities: [.seek, .hostQueue]) },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local", "apple"], authorizedProviders: ["apple"],
                              nativeBackend: backend, isOffline: false)
      })
    let chosen = try await controller.start(item(UUID(), [failing, ok]))
    #expect(chosen.source.providerId == "apple")
  }

  @Test func allCandidatesFailingMarksItemFailed() async {
    let controller = PlaybackController(
      transportFactory: { _ in FakeTransport(capabilities: [.hostQueue]) },
      environment: { backend in
        ResolutionEnvironment(availableProviders: [], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    await #expect(throws: TransportError.self) {
      try await controller.start(item(UUID(), [source("local", "/x", flac)]))
    }
  }

  @Test func nextAdvancesTheQueue() async throws {
    let first = UUID(), second = UUID()
    let controller = PlaybackController(
      transportFactory: { _ in FakeTransport(capabilities: [.seek, .hostQueue]) },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    try await controller.start(item(first, [source("local", "/a", flac)]))
    try await controller.enqueue(item(second, [source("local", "/b", flac)]))
    let chosen = try await controller.next()
    #expect(chosen?.source.providerRef == "/b")
  }

  @Test func dspToggleSwitchesBackend() async throws {
    let controller = PlaybackController(
      transportFactory: { backend in
        backend == .bitPerfect ? FakeTransport(capabilities: [.rateMatch, .seek])
                               : FakeTransport(capabilities: [.equalizer, .seek])
      },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    try await controller.start(item(UUID(), [source("local", "/a", flac)]))
    #expect(controller.activeCapabilities.contains(.rateMatch))
    controller.setDSPEnabled(true)
    #expect(controller.activeCapabilities.contains(.equalizer))
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter PlaybackController`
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
  private var overrides: [Override]

  private var queue: [QueueItem] = []
  private var cursor = 0
  private var transport: Transport?

  public private(set) var current: Candidate?
  public private(set) var currentItem: QueueItem?
  public private(set) var lastError: TransportError?
  public private(set) var mode: Mode = .bitPerfect

  public init(transportFactory: @escaping (ResolutionEnvironment.NativeBackend) -> Transport,
              environment: @escaping (ResolutionEnvironment.NativeBackend) -> ResolutionEnvironment,
              ladder: QualityLadder = .standard,
              overrides: [Override] = []) {
    self.transportFactory = transportFactory
    self.environment = environment
    self.ladder = ladder
    self.overrides = overrides
  }

  public var activeCapabilities: TransportCapabilities {
    transport?.capabilities ?? []
  }

  public var queueSnapshot: [QueueItem] { queue }
  public var cursorIndex: Int { cursor }

  public func setDSPEnabled(_ enabled: Bool) {
    mode = enabled ? .processed : .bitPerfect
  }

  public func enqueue(_ item: QueueItem) {
    queue.append(item)
  }

  public func replaceQueue(_ items: [QueueItem], startAt index: Int = 0) {
    queue = items
    cursor = min(max(0, index), max(0, items.count - 1))
  }

  @discardableResult
  public func start(_ item: QueueItem, at ms: Int = 0) async throws -> Candidate {
    if queue.isEmpty || currentItem?.id != item.id { queue.append(item) }
    cursor = queue.firstIndex(of: item) ?? 0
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

  public func seek(to ms: Int) async throws {
    try await transport?.seek(to: ms)
  }

  public func stop() async {
    await transport?.stop()
    transport = nil
    current = nil
    currentItem = nil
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
        continue
      }
    }

    lastError = lastFailure ?? .playbackFailed("todas las fuentes fallaron")
    throw lastError!
  }

  private func observe(_ transport: Transport) {
    Task { [weak self] in
      for await event in transport.events {
        guard let self else { return }
        if case .ended = event, self.transport === transport {
          _ = try? await self.next()
        }
      }
    }
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter PlaybackController`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): controller with fallback, queue and backend switching"
```

---

## Chunk 5: UI

### Task 6: Shell, álbum, inspector

**Files:**
- Create: `App/Sources/AppModel.swift`
- Create: `App/Sources/Shell/RootView.swift`
- Create: `App/Sources/Shell/TopBar.swift`
- Create: `App/Sources/Album/AlbumPage.swift`
- Create: `App/Sources/Album/TrackRow.swift`
- Create: `App/Sources/Inspector/SourceInspector.swift`
- Create: `App/Sources/Shell/NowPlayingBar.swift`
- Create: `App/Sources/Library/LibraryPage.swift`
- Create: `App/Sources/Queue/QueueView.swift`
- Create: `App/Sources/Fixtures/DemoAlbum.swift`
- Modify: `App/Sources/BlobMusicApp.swift`

Referencia visual: `docs/mockups/album-inspector.html` (medidas: inspector 352, artwork 264, fila 28, chip cápsula 10 pt).

- [ ] **Step 1: Modelo de app**

`App/Sources/Fixtures/DemoAlbum.swift`:

```swift
import Core

struct DemoTrack: Identifiable, Hashable {
  let id = UUID()
  let title: String
  let durationLabel: String
  let sources: [DemoSource]

  var best: DemoSource { sources.first! }
}

struct DemoSource: Identifiable, Hashable {
  let id = UUID()
  let providerId: String
  let providerName: String
  let tierLabel: String
  let methodLabel: String
  let isHighRes: Bool
  let isLossy: Bool
  let capabilities: [(String, Bool)]

  static let flac24 = DemoSource(
    providerId: "local", providerName: "Local", tierLabel: "FLAC 24/96",
    methodLabel: "HAL · bit-perfect · gapless", isHighRes: true, isLossy: false,
    capabilities: [("seek", true), ("gapless", true), ("rate match", true),
                   ("volumen de app", false), ("EQ / crossfade", false),
                   ("control de calidad", true)])

  static let flac16 = DemoSource(
    providerId: "local", providerName: "Local", tierLabel: "FLAC 16/44",
    methodLabel: "HAL · bit-perfect · gapless", isHighRes: false, isLossy: false,
    capabilities: [("seek", true), ("gapless", true), ("rate match", true),
                   ("volumen de app", false), ("EQ / crossfade", false),
                   ("control de calidad", true)])

  static let alac24 = DemoSource(
    providerId: "apple", providerName: "Apple Music", tierLabel: "ALAC 24/48",
    methodLabel: "MusicKit · ApplicationMusicPlayer", isHighRes: true, isLossy: false,
    capabilities: [("seek", true), ("gapless", false), ("rate match", false),
                   ("volumen de app", false), ("EQ / crossfade", false),
                   ("control de calidad", false)])

  static let aac256 = DemoSource(
    providerId: "apple", providerName: "Apple Music", tierLabel: "AAC 256*",
    methodLabel: "MusicKit · ApplicationMusicPlayer", isHighRes: false, isLossy: true,
    capabilities: [("seek", true), ("gapless", false), ("rate match", false),
                   ("volumen de app", false), ("EQ / crossfade", false),
                   ("control de calidad", false)])
}

enum DemoAlbum {
  static let tracks: [DemoTrack] = [
    DemoTrack(title: "Death on Two Legs", durationLabel: "3:43", sources: [.flac24, .alac24]),
    DemoTrack(title: "Lazing on a Sunday Afternoon", durationLabel: "1:08", sources: [.flac24, .alac24]),
    DemoTrack(title: "I'm in Love with My Car", durationLabel: "3:05", sources: [.alac24, .flac16]),
    DemoTrack(title: "You're My Best Friend", durationLabel: "2:50", sources: [.flac24, .alac24]),
    DemoTrack(title: "Sweet Lady", durationLabel: "4:03", sources: [.flac16]),
    DemoTrack(title: "Seaside Rendezvous", durationLabel: "2:15", sources: [.alac24]),
    DemoTrack(title: "Good Company", durationLabel: "3:23", sources: [.aac256]),
    DemoTrack(title: "Bohemian Rhapsody", durationLabel: "5:54", sources: [.flac24, .alac24]),
  ]
}
```

Las fuentes ya vienen ordenadas por `QualityLadder` (24/96, 24/48, 16/44, AAC), que es la regla del resolver.

- [ ] **Step 2: `AppModel`**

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

  var section: NavSection = .album
  var inspectorOpen = false
  var inspected: DemoTrack?
  var selectedProviderId: String?
  var isPlaying = false
  var nowTitle = "Bohemian Rhapsody — Queen"
  var nowSubtitle = "FLAC 24/96 · Local · bit-perfect"
  var badgeLabel = "FLAC 24/96"
  var searchText = ""

  let tracks = DemoAlbum.tracks
  private(set) var pinned: [UUID: String] = [:]

  func source(for track: DemoTrack) -> DemoSource {
    if let id = pinned[track.id], let hit = track.sources.first(where: { $0.providerId == id }) {
      return hit
    }
    return track.best
  }

  func openInspector(_ track: DemoTrack) {
    inspected = track
    selectedProviderId = source(for: track).providerId
    inspectorOpen = true
  }

  func closeInspector() {
    inspectorOpen = false
  }

  func selectSource(_ source: DemoSource) {
    selectedProviderId = source.providerId
  }

  var selectedDemoSource: DemoSource? {
    guard let inspected else { return nil }
    return inspected.sources.first { $0.providerId == selectedProviderId } ?? inspected.best
  }

  func pinSelectedSource() {
    guard let track = inspected, let source = selectedDemoSource else { return }
    pinned[track.id] = source.providerId
    nowTitle = "\(track.title) — Queen"
    nowSubtitle = "\(source.tierLabel) · \(source.providerName) · \(source.methodLabel)"
    badgeLabel = source.tierLabel
  }

  func togglePlay() { isPlaying.toggle() }
}
```

- [ ] **Step 3: Shell**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI

@main
struct BlobMusicApp: App {
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(model)
        .frame(minWidth: 1_100, minHeight: 700)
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
          content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          if model.inspectorOpen && pushes {
            Divider()
            SourceInspector().frame(width: 352)
          }
        }
        Divider()
        NowPlayingBar()
      }
      .overlay(alignment: .trailing) {
        if model.inspectorOpen && !pushes {
          ZStack(alignment: .trailing) {
            Color.black.opacity(0.32).ignoresSafeArea()
              .onTapGesture { model.closeInspector() }
            SourceInspector()
              .frame(width: 352)
              .background(.background)
          }
          .transition(.move(edge: .trailing))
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

- [ ] **Step 4: Top bar y barra inferior**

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
      TextField("Buscar en 4 fuentes…", text: Bindable(model).searchText)
        .textFieldStyle(.roundedBorder)
        .frame(width: 260)
      Button {
        model.inspectorOpen.toggle()
      } label: {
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

`App/Sources/Shell/NowPlayingBar.swift`:

```swift
import SwiftUI

struct NowPlayingBar: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 20) {
      HStack(spacing: 12) {
        RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
          .frame(width: 42, height: 42)
        VStack(alignment: .leading, spacing: 2) {
          Text(model.nowTitle).font(.system(size: 12.5)).lineLimit(1)
          Text(model.nowSubtitle).font(.system(size: 10.5))
            .foregroundStyle(.secondary).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 14) {
        Button { } label: { Image(systemName: "backward.end.fill") }
          .keyboardShortcut(.leftArrow, modifiers: .command)
        Button { model.togglePlay() } label: {
          Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
        }
        .keyboardShortcut(.space, modifiers: [])
        Button { } label: { Image(systemName: "forward.end.fill") }
          .keyboardShortcut(.rightArrow, modifiers: .command)
        Slider(value: .constant(0.29)).frame(width: 220)
      }
      .buttonStyle(.plain)
      .frame(width: 360)

      VStack(alignment: .trailing, spacing: 4) {
        Text(model.badgeLabel)
          .font(.system(size: 10))
          .padding(.horizontal, 9).padding(.vertical, 3)
          .overlay(Capsule().strokeBorder(.tint))
          .foregroundStyle(.tint)
        Text(model.nowSubtitle).font(.system(size: 9.5)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(.horizontal, 24)
    .frame(height: 76)
    .background(.bar)
  }
}
```

- [ ] **Step 5: Álbum y filas**

`App/Sources/Album/AlbumPage.swift`:

```swift
import SwiftUI

struct AlbumPage: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        header
        rows
        Text("* el tier real no coincide con el pedido: lo decide el sistema, no la app.")
          .font(.system(size: 10.5)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 32)
    }
  }

  private var header: some View {
    HStack(alignment: .bottom, spacing: 36) {
      RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
        .frame(width: 264, height: 264)
      VStack(alignment: .leading, spacing: 8) {
        Text("ÁLBUM · 1975").font(.system(size: 9.5)).tracking(1.4)
          .foregroundStyle(.secondary)
        Text("A Night at the Opera").font(.system(size: 40, design: .serif))
        Text("Queen · 12 pistas · 43 min").font(.system(size: 12.5))
          .foregroundStyle(.secondary)
        HStack(spacing: 10) {
          Text("Mejor disponible").font(.system(size: 11.5)).foregroundStyle(.secondary)
          Text("FLAC 24/96").font(.system(size: 10))
            .padding(.horizontal, 9).padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(.tint)).foregroundStyle(.tint)
        }
        .padding(.top, 8)
        HStack(spacing: 10) {
          Button("Reproducir") { model.togglePlay() }.buttonStyle(.borderedProminent)
          Button("Aleatorio") { }.buttonStyle(.bordered)
          Button("Fuentes") { model.inspectorOpen = true }.buttonStyle(.bordered)
        }
        .padding(.top, 6)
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
      ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
        TrackRow(index: index, track: track)
      }
    }
    .font(.system(size: 12.5))
  }
}
```

`App/Sources/Album/TrackRow.swift`:

```swift
import SwiftUI

struct TrackRow: View {
  @Environment(AppModel.self) private var model
  let index: Int
  let track: DemoTrack

  private var shown: DemoSource { model.source(for: track) }

  var body: some View {
    HStack(spacing: 16) {
      Text("\(index + 1)").frame(width: 32, alignment: .leading)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
      HStack(spacing: 9) {
        Text(track.title).lineLimit(1)
        Text(shown.providerName).font(.system(size: 10.5)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
      }
      Button { model.openInspector(track) } label: {
        Text(shown.tierLabel)
          .font(.system(size: 10)).tracking(0.4)
          .padding(.horizontal, 9).padding(.vertical, 3)
          .overlay(Capsule().strokeBorder(chipColor))
          .foregroundStyle(chipColor)
      }
      .buttonStyle(.plain)
      .frame(width: 118, alignment: .trailing)
      Text(track.durationLabel).frame(width: 56, alignment: .trailing)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
    }
    .padding(.vertical, 7)
    .padding(.horizontal, 8)
  }

  private var chipColor: Color {
    if shown.isLossy { return .orange }
    return shown.isHighRes ? .primary : .green
  }
}
```

- [ ] **Step 6: Inspector**

`App/Sources/Inspector/SourceInspector.swift`:

```swift
import SwiftUI

struct SourceInspector: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("FUENTES").font(.system(size: 9)).tracking(1.4).foregroundStyle(.secondary)
        Text(model.inspected?.title ?? "—")
          .font(.system(size: 14, weight: .semibold))
      }
      .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          Text("ORDENADAS POR QUALITY LADDER")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          ForEach(model.inspected?.sources ?? []) { source in
            card(source)
          }
          Divider().padding(.vertical, 6)
          Text("TRANSPORT CAPABILITIES")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          ForEach(model.selectedDemoSource?.capabilities ?? [], id: \.0) { name, enabled in
            HStack {
              Text(name).font(.system(size: 11.5))
              Spacer()
              Text(enabled ? "✓" : "✕").foregroundStyle(enabled ? .green : .orange)
            }
          }
        }
        .padding(22)
      }

      Divider()
      Button("Fijar esta fuente para la pista") { model.pinSelectedSource() }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
        .padding(16)
    }
    .background(.background.secondary)
  }

  private func card(_ source: DemoSource) -> some View {
    let selected = source.providerId == model.selectedProviderId
    return Button { model.selectSource(source) } label: {
      VStack(alignment: .leading, spacing: 3) {
        HStack {
          Text("\(source.providerName) · \(source.tierLabel)")
            .font(.system(size: 12))
          Spacer()
          if selected { Text("✓") }
        }
        Text(source.methodLabel).font(.system(size: 10.5)).foregroundStyle(.secondary)
      }
      .padding(11)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 6)
          .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3))
      )
    }
    .buttonStyle(.plain)
  }
}
```

- [ ] **Step 7: Biblioteca y cola**

`App/Sources/Library/LibraryPage.swift`:

```swift
import SwiftUI

struct LibraryPage: View {
  private let albums: [(String, String, String)] = [
    ("A Night at the Opera", "Queen", "FLAC 24/96"),
    ("Blonde", "Frank Ocean", "ALAC 16/44"),
    ("In Rainbows", "Radiohead", "FLAC 24/88"),
    ("To Pimp a Butterfly", "Kendrick Lamar", "ALAC 24/48"),
    ("Punisher", "Phoebe Bridgers", "AAC 256*"),
    ("Vespertine", "Björk", "FLAC 24/96"),
  ]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text("Recién agregado").font(.system(size: 22, design: .serif))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 20)], spacing: 26) {
          ForEach(albums, id: \.0) { name, artist, tier in
            VStack(alignment: .leading, spacing: 6) {
              RoundedRectangle(cornerRadius: 3).strokeBorder(.quaternary)
                .frame(height: 158)
              Text(name).font(.system(size: 12.5)).lineLimit(1)
              HStack {
                Text(artist).font(.system(size: 11)).foregroundStyle(.secondary)
                  .lineLimit(1)
                Spacer()
                Text(tier).font(.system(size: 10))
                  .foregroundStyle(tier.contains("*") ? .orange : .green)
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
        ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
          HStack {
            Text("\(index + 1)").foregroundStyle(.secondary)
              .frame(width: 24, alignment: .leading)
            Text(track.title)
            Spacer()
            Text(model.source(for: track).tierLabel)
              .font(.system(size: 10)).foregroundStyle(.secondary)
            Text(track.durationLabel).foregroundStyle(.secondary)
              .frame(width: 48, alignment: .trailing)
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

- [ ] **Step 8: Build y smoke**

```bash
cd App && xcodegen generate
xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
open "$(xcodebuild -scheme BlobMusic -destination 'platform=macOS' -showBuildSettings | awk '/BUILT_PRODUCTS_DIR/{print $3; exit}')/BlobMusic.app"
```

Expected, verificable a ojo contra la maqueta:
1. Fila 3 muestra `ALAC 24/48` (Apple gana al FLAC 16/44 por ladder).
2. Fila 7 muestra `AAC 256*` en naranja.
3. Clic en cualquier chip abre el inspector a la derecha; a ≥1180 pt empuja, por debajo se superpone con scrim y `Esc` lo cierra.
4. Clic en otra tarjeta cambia las capacidades listadas (Apple pierde `gapless` y `rate match`).
5. `Fijar` cambia el chip de la fila, el nombre del provider y el badge de la barra inferior.
6. `Space` alterna play/pause; `⌘I` abre/cierra el inspector.

- [ ] **Step 9: Commit**

```bash
git add App && git commit -m "feat(app): editorial album page, inspector, library and queue"
```

---

## Chunk 6: Gate M2

### Task 7: Verificación con audio real

- [ ] **Step 1: Suite completa**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: todas las suites en verde: `Version` 1, `Quality` 4, `EditionParser` 12, `IdentityResolver` 6, `Resolver` 10, `Mapper` 4, `LocalScanner` 4, `Transport` 1, `EngineOutput` 4, `AudioDevice` 4, `PCMRing` 3, `PlaybackController` 4.

- [ ] **Step 2: Build de la app**

```bash
cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build 2>&1 | tail -3
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 3: Reproducción bit-perfect**

1. `ffmpeg -f lavfi -i "sine=frequency=440:duration=30" -ar 96000 -sample_fmt s32 -c:a flac ~/Music/blob-music/test96.flac`
2. Abrir `Audio MIDI Setup`, seleccionar el dispositivo de salida y anotar su rate.
3. Reproducir el archivo desde la app y anotar el rate durante la reproducción.
4. Verificar `isBitPerfect` en el badge de la barra inferior.

Expected: el rate del dispositivo cambia a 96000 Hz y el badge dice `bit-perfect`. Si el dispositivo no acepta 96 kHz, el badge dice `procesado` y la app sigue sonando — eso también es PASS, siempre que el badge diga la verdad.

- [ ] **Step 4: Gapless**

Reproducir dos pistas consecutivas de un álbum sin silencio entre ellas; comparar con la reproducción de los mismos dos archivos en QuickTime.

Expected: en la app no hay gap audible; el paso a la siguiente pista ocurre por `events.ended` sin intervención.

- [ ] **Step 5: Fallback**

Renombrar el archivo de la primera fuente mientras suena la segunda y llamar `next()`.

Expected: la pista que perdió su archivo salta a la siguiente fuente, sin crash, y `lastError` queda registrado.

- [ ] **Step 6: Commit del gate**

```bash
git add -A && git commit -m "chore: M2 verification gate"
```

---

## Siguientes planes

| Hito | Contenido | Prerequisito |
|---|---|---|
| M4 (spec) | `MusicKitTransport`, Apple Library Sync, spike de tier | Apple Developer Program |
| M5 (spec) | `RealDebridProvider`, `CacheTeeServer`, `StreamDecoder`, `TorrentJob` | Plan 2 completo |
| M6 (spec) | Manifiestos declarativos, `ScriptHost`, permisos | Plan 2 completo |
| M7 (spec) | CloudKit, outbox, `PlaylistLocal`, target iOS | Plan 2 completo |
