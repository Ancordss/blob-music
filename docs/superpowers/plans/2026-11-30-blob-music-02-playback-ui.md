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
import SwiftUI
import Core
import Playback

@MainActor
@Observable
final class AppModel {
  enum NavSection: String, CaseIterable { case player, library, queue, sources }
  enum PlayerMode: String, CaseIterable { case art = "Portada", lyrics = "Letra", queue = "Cola" }

  struct SheetSource: Identifiable, Hashable {
    let id: UUID
    let providerId: String
    let providerName: String
    let badge: String
    let tierLabel: String
    let methodLabel: String
    let isBitPerfect: Bool
    let source: Source
  }

  var nav: NavSection = .player
  var mode: PlayerMode = .art
  var sheetOpen = false
  var inspected: Int?
  var selectedProviderId: String?
  var lyrics: [LyricLine] = []
  var positionMs = 0
  var durationMs = 0
  var isPlaying = false
  var dspEnabled = false {
    didSet { Task { try? await controller.setDSPEnabled(dspEnabled) } }
  }

  private(set) var items: [QueueItem] = []
  private(set) var libraryPath: URL?
  private(set) var errorMessage: String?
  let controller: PlaybackController
  private let overrideBox = OverrideBox()

  init(controller: PlaybackController) { self.controller = controller }

  // MARK: - derivados

  var currentItem: QueueItem? { controller.currentItem }

  var currentTint: Color {
    guard let title = currentItem?.identity.title else { return .teal }
    let hash = abs(title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) })
    return Color(hue: Double(hash % 360) / 360, saturation: 0.45, brightness: 0.42)
  }

  var nowTitle: String { currentItem?.identity.title ?? "Sin reproducción" }
  var subtitle: String { currentItem?.identity.artistCredit ?? "blob-music" }
  var qualityPillLabel: String { controller.current?.source.tier.label ?? "—" }

  var nextTitle: String {
    let next = controller.cursorIndex + 1
    return items.indices.contains(next) ? items[next].identity.title : ""
  }

  var nextTint: Color {
    let next = controller.cursorIndex + 1
    guard items.indices.contains(next) else { return .black }
    let hash = abs(items[next].identity.title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) })
    return Color(hue: Double(hash % 360) / 360, saturation: 0.4, brightness: 0.35)
  }

  var inspectedTitle: String {
    guard let index = inspected, items.indices.contains(index) else { return nowTitle }
    return items[index].identity.title
  }

  var selectedProviderName: String {
    sheetSources.first { $0.providerId == selectedProviderId }?.providerName ?? "Local"
  }

  var sheetSources: [SheetSource] {
    guard let index = inspected ?? Optional(controller.cursorIndex),
          items.indices.contains(index) else { return [] }
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: dspEnabled ? .processed : .bitPerfect,
                                    isOffline: false)
    return Resolver.resolve(identityId: items[index].identity.id, sources: items[index].sources,
                            ladder: .standard, overrides: overrideBox.value, env: env)
      .map { candidate in
        SheetSource(id: UUID(),
                    providerId: candidate.source.providerId,
                    providerName: candidate.source.providerId == "local" ? "Local" : candidate.source.providerId.capitalized,
                    badge: String(candidate.source.providerId.prefix(2)).capitalized,
                    tierLabel: candidate.source.tier.label,
                    methodLabel: dspEnabled ? "AVAudioEngine · procesado" : "HAL · bit-perfect",
                    isBitPerfect: candidate.isBitPerfect,
                    source: candidate.source)
      }
  }

  // MARK: - acciones

  func bootstrap() async {
    libraryPath = Self.defaultLibrary
    do {
      try FileManager.default.createDirectory(at: Self.defaultLibrary, withIntermediateDirectories: true)
      let scan = try await Task.detached(priority: .userInitiated) {
        try LocalScanner(reader: AVFileTagReader()).scan([Self.defaultLibrary])
      }.value
      items = scan.files.map { file in
        let parsed = EditionParser.parse(file.tags.title)
        let identity = TrackIdentity(id: UUID(), title: file.tags.title,
                                     baseTitle: parsed.baseTitle, edition: parsed.edition,
                                     artistCredit: file.tags.artist,
                                     artistKey: ArtistKey.normalize(file.tags.artist),
                                     durationMs: file.tags.durationMs, isrc: nil, mbid: nil,
                                     confidence: 0.5)
        let source = Source(providerId: "local", providerRef: file.url.path, tier: file.tier,
                            method: .localFile, health: .ok, isMeasured: file.isMeasured,
                            lastVerifiedAt: Date())
        return QueueItem(identity: identity, sources: [source])
      }
      controller.replaceQueue(items, startAt: 0)
      errorMessage = items.isEmpty ? "Copia audio en ~/Music/blob-music" : nil
      inspected = items.isEmpty ? nil : 0
    } catch {
      errorMessage = "No se pudo escanear: \(error)"
    }
  }

  func play(_ index: Int) async {
    guard items.indices.contains(index) else { return }
    do {
      _ = try await controller.start(items[index])
      isPlaying = true
      errorMessage = nil
      loadLyrics()
      await refreshDuration()
    } catch {
      errorMessage = "\(error)"
      isPlaying = false
    }
  }

  func togglePlay() async {
    if isPlaying {
      await controller.pause(); isPlaying = false
    } else if controller.currentItem == nil {
      await play(controller.cursorIndex)
    } else {
      try? await controller.resume(); isPlaying = true
    }
  }

  func next() async {
    _ = try? await controller.next()
    isPlaying = controller.current != nil
    loadLyrics(); await refreshDuration()
  }

  func previous() async {
    _ = try? await controller.previous()
    loadLyrics(); await refreshDuration()
  }

  func tick() async {
    positionMs = await controller.positionMs()
    if durationMs == 0 { await refreshDuration() }
  }

  func refreshDuration() async {
    durationMs = currentItem?.identity.durationMs ?? 0
  }

  func loadLyrics() {
    guard let path = currentItem?.sources.first(where: { $0.method == .localFile })?.providerRef,
          let url = LyricsParser.lrcURL(beside: URL(fileURLWithPath: path)),
          let raw = try? String(contentsOf: url, encoding: .utf8) else {
      lyrics = []; return
    }
    lyrics = LyricsParser.parse(raw)
  }

  func openSheet(_ index: Int? = nil) {
    inspected = index ?? controller.cursorIndex
    selectedProviderId = sheetSources.first?.providerId
    sheetOpen = true
  }

  func pin() {
    guard let index = inspected, items.indices.contains(index),
          let source = sheetSources.first(where: { $0.providerId == selectedProviderId }) else { return }
    let override = Override(id: UUID(), identityId: items[index].identity.id,
                            preferredProviderId: source.providerId,
                            preferredSourceRef: source.source.providerRef,
                            createdAt: Date(), deletedAt: nil)
    overrideBox.value.removeAll { $0.identityId == override.identityId }
    overrideBox.value.append(override)
    controller.overrides = overrideBox.value
  }
}

final class OverrideBox {
  var value: [Override] = []
}
```

- [ ] **Step 2: Carga de la biblioteca**

`App/Sources/AppModel+Library.swift`:

```swift
import Foundation

extension AppModel {
  static var defaultLibrary: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Music/blob-music", isDirectory: true)
  }
}
```

El escaneo vive en `bootstrap()` (Task 6) para que el modelo tenga una sola responsabilidad sobre su estado.

- [ ] **Step 3: Verificar compilación del modelo**

```bash
cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
```

Expected: `BUILD SUCCEEDED`. Si falla en `Box`, es que `@Observable` no admite `let` de tipo clase: convertir `overridesBox` en `var` (no pasó en Swift 6.x).

- [ ] **Step 4: Commit**

```bash
git add App && git commit -m "feat(app): app model backed by scanner, resolver and controller"
```

### Task 7: Vistas inmersivas

**Files:**
- Create: `App/Sources/Player/PlayerView.swift`
- Create: `App/Sources/Player/ArtworkBackdrop.swift`
- Create: `App/Sources/Player/CoverStage.swift`
- Create: `App/Sources/Player/WaveformScrubber.swift`
- Create: `App/Sources/Player/LyricsView.swift`
- Create: `App/Sources/Player/TransportControls.swift`
- Create: `App/Sources/Player/TransportDock.swift`
- Create: `App/Sources/Player/SourceSheet.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Lyrics.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/LyricsTests.swift`
- Modify: `App/Sources/BlobMusicApp.swift`
- Modify: `App/Sources/AppModel.swift`

Referencia visual: `docs/mockups/ui-v3.html` (dirección **inmersiva con vidrio**, ADR 0007). Medidas: rail 64, portada `min(46vh, 430)`, waveform 560 × 96 barras, dock 760, hoja de fuentes 720. Blur 38 px con `saturate(1.6)`.

- [ ] **Step 1: Test del parser de letras**

`Tests/CoreTests/LyricsTests.swift`:

```swift
import Testing
import Foundation
@testable import Core

@Suite("LyricsTests")
struct LyricsTests {
  private let lrc = """
  [00:12.00]Baby, stay with me instead
  [00:18.50]I know ya sayin' that you're tired
  [00:26.10]There's a little dance in ya left
  """

  @Test func parsesTimedLines() {
    let lines = LyricsParser.parse(lrc)
    #expect(lines.count == 3)
    #expect(lines[1].ms == 18_500)
    #expect(lines[1].text == "I know ya sayin' that you're tired")
  }

  @Test func ignoresMetadataTags() {
    #expect(LyricsParser.parse("[ar:ODESZA]\n[ti:Across the Room]\n[00:01.00]Hola").count == 1)
  }

  @Test func currentLineFollowsPosition() {
    let lines = LyricsParser.parse(lrc)
    #expect(LyricsParser.index(atMs: 20_000, in: lines) == 1)
    #expect(LyricsParser.index(atMs: 0, in: lines) == 0)
    #expect(LyricsParser.index(atMs: 99_000, in: lines) == 2)
  }

  @Test func fileNextToAudioIsFound() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let audio = dir.appendingPathComponent("Song.flac")
    try Data().write(to: audio)
    try lrc.write(to: dir.appendingPathComponent("Song.lrc"), atomically: true, encoding: .utf8)
    #expect(LyricsParser.lrcURL(beside: audio)?.lastPathComponent == "Song.lrc")
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "LyricsTests/"`
Expected: error `cannot find 'LyricsParser' in scope`

- [ ] **Step 3: Implementar el parser**

`Sources/Core/Lyrics.swift`:

```swift
import Foundation

public struct LyricLine: Hashable, Sendable {
  public let ms: Int
  public let text: String
  public init(ms: Int, text: String) { self.ms = ms; self.text = text }
}

public enum LyricsParser {
  public static func lrcURL(beside audio: URL) -> URL? {
    let candidate = audio.deletingPathExtension().appendingPathExtension("lrc")
    return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
  }

  public static func parse(_ raw: String) -> [LyricLine] {
    var lines: [LyricLine] = []
    for line in raw.split(separator: "\n") {
      guard line.hasPrefix("["),
            let close = line.firstIndex(of: "]") else { continue }
      let stamp = line[line.index(after: line.startIndex)..<close]
      let text = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
      guard text.isEmpty == false, let ms = milliseconds(stamp) else { continue }
      lines.append(LyricLine(ms: ms, text: text))
    }
    return lines.sorted { $0.ms < $1.ms }
  }

  public static func index(atMs ms: Int, in lines: [LyricLine]) -> Int? {
    guard !lines.isEmpty else { return nil }
    var result = 0
    for (index, line) in lines.enumerated() where line.ms <= ms { result = index }
    return ms < lines[0].ms ? 0 : result
  }

  private static func milliseconds(_ stamp: Substring) -> Int? {
    let parts = stamp.split(separator: ":")
    guard parts.count == 2,
          let minutes = Int(parts[0]) else { return nil }
    let seconds = parts[1].split(separator: ".")
    guard let whole = Int(seconds[0]) else { return nil }
    let fraction = seconds.count > 1 ? Int(seconds[1].padding(toLength: 3, withPad: "0", startingAt: 0).prefix(3)) ?? 0 : 0
    return (minutes * 60 + whole) * 1000 + fraction
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "LyricsTests/"`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Estado de vista en `AppModel`**

Añadir a `AppModel`:

```swift
  enum PlayerMode: String, CaseIterable { case art = "Portada", lyrics = "Letra", queue = "Cola" }

  var mode: PlayerMode = .art
  var sheetOpen = false
  var lyrics: [LyricLine] = []
  var positionMs = 0
  var durationMs = 0
  var currentTint: Color = .teal   // se deriva del artwork; sin artwork, del hash del título
  var nextTitle: String = ""

  func loadLyrics() {
    guard let item = controller.currentItem,
          let path = item.sources.first(where: { $0.method == .localFile })?.providerRef,
          let url = LyricsParser.lrcURL(beside: URL(fileURLWithPath: path)),
          let raw = try? String(contentsOf: url, encoding: .utf8) else {
      lyrics = []
      return
    }
    lyrics = LyricsParser.parse(raw)
  }

  func openSheet(_ index: Int) {
    inspected = index
    sheetOpen = true
  }
```

`currentTint` se calcula en `play(_:)` a partir de las portadas embebidas (`AVAsset.load(.metadata)`); sin portada, un derivado estable del hash del título, para que dos pistas distintas no compartan fondo.

- [ ] **Step 6: App raíz y reloj de reproducción**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI
import Playback

@main
struct BlobMusicApp: App {
  @State private var model: AppModel

  init() {
    let controller = PlaybackController(
      transportFactory: { backend in backend == .bitPerfect ? HALOutput() : EngineOutput() },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    _model = State(initialValue: AppModel(controller: controller))
  }

  var body: some Scene {
    WindowGroup {
      PlayerView()
        .environment(model)
        .frame(minWidth: 900, minHeight: 620)
        .task { await model.bootstrap() }
        .task {
          while !Task.isCancelled {
            await model.tick()
            try? await Task.sleep(nanoseconds: 250_000_000)
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
  }
}
```

- [ ] **Step 7: Raíz**

`App/Sources/Player/PlayerView.swift`:

```swift
import SwiftUI

struct PlayerView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ZStack {
      ArtworkBackdrop(tint: model.currentTint)
      HStack(spacing: 0) {
        Rail()
        VStack(spacing: 0) {
          topBar
          stage
          WaveformScrubber()
          TransportControls()
          TransportDock()
        }
      }
    }
    .sheet(isPresented: Binding(get: { model.sheetOpen }, set: { model.sheetOpen = $0 })) {
      SourceSheet()
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
    }
    .onExitCommand { model.sheetOpen = false }
  }

  private var topBar: some View {
    HStack {
      Spacer()
      HStack(spacing: 2) {
        ForEach(AppModel.PlayerMode.allCases, id: \.self) { mode in
          Button(mode.rawValue) { model.mode = mode }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(model.mode == mode ? Color.white.opacity(0.16) : .clear, in: Capsule())
            .foregroundStyle(model.mode == mode ? .primary : .secondary)
        }
      }
      .padding(3)
      .background(.white.opacity(0.07), in: Capsule())
      Spacer()
    }
    .padding(.top, 18).padding(.horizontal, 24)
  }

  @ViewBuilder private var stage: some View {
    switch model.mode {
    case .art: CoverStage()
    case .lyrics: LyricsView()
    case .queue: QueueList()
    }
  }
}

private struct Rail: View {
  @Environment(AppModel.self) private var model
  @State private var section = 0

  var body: some View {
    VStack(spacing: 6) {
      ForEach(0..<4, id: \.self) { index in
        Button { section = index } label: {
          Image(systemName: ["play.circle", "square.grid.2x2", "list.bullet", "globe"][index])
            .font(.system(size: 15))
            .frame(width: 38, height: 38)
            .background(section == index ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 11))
            .foregroundStyle(section == index ? .primary : .secondary)
        }
        .buttonStyle(.plain)
      }
      Spacer()
      Button { model.sheetOpen = true } label: {
        Image(systemName: "slider.horizontal.3").font(.system(size: 15))
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .padding(.bottom, 8)
    }
    .padding(.top, 56)
    .frame(width: 64)
    .background(.ultraThinMaterial)
    .overlay(alignment: .trailing) { Divider() }
  }
}
```

- [ ] **Step 8: Fondo, portada y waveform**

`App/Sources/Player/ArtworkBackdrop.swift`:

```swift
import SwiftUI

struct ArtworkBackdrop: View {
  let tint: Color

  var body: some View {
    ZStack {
      LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.18), .black],
                     startPoint: .top, endPoint: .bottom)
        .blur(radius: 90)
        .scaleEffect(1.3)
      RadialGradient(colors: [tint.opacity(0.35), .clear],
                     center: .init(x: 0.5, y: 0.28), startRadius: 40, endRadius: 720)
      LinearGradient(colors: [.black.opacity(0.30), .clear, .black.opacity(0.88)],
                     startPoint: .top, endPoint: .bottom)
    }
    .ignoresSafeArea()
  }
}
```

`App/Sources/Player/CoverStage.swift`:

```swift
import SwiftUI

struct CoverStage: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      RoundedRectangle(cornerRadius: 22)
        .fill(LinearGradient(colors: [model.currentTint, .black.opacity(0.85)],
                             startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottomLeading) {
          Text("BLOB-MUSIC").font(.system(size: 9)).tracking(2.2)
            .foregroundStyle(.white.opacity(0.55)).padding(16)
        }
        .frame(width: 430, height: 430)
        .shadow(color: .black.opacity(0.85), radius: 60, y: 40)
        .shadow(color: model.currentTint.opacity(0.25), radius: 90)
      Text(model.nowTitle)
        .font(.system(size: 22, weight: .semibold)).padding(.top, 26)
      Text(model.subtitle)
        .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 5)
      Spacer(minLength: 0)
    }
    .frame(maxHeight: .infinity)
  }
}
```

`App/Sources/Player/WaveformScrubber.swift`:

```swift
import SwiftUI

struct WaveformScrubber: View {
  @Environment(AppModel.self) private var model

  private let bars = 96

  var body: some View {
    VStack(spacing: 4) {
      GeometryReader { geometry in
        HStack(alignment: .center, spacing: 2) {
          ForEach(0..<bars, id: \.self) { index in
            let played = Double(index) / Double(bars) <= progress
            Capsule()
              .fill(.white.opacity(played ? 0.92 : 0.20))
              .frame(width: max(1, geometry.size.width / CGFloat(bars) - 2), height: height(index))
          }
        }
        .frame(height: 46)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in
          let ratio = min(max(value.location.x / geometry.size.width, 0), 1)
          Task { try? await model.controller.seek(to: Int(Double(model.durationMs) * ratio)) }
        })
      }
      .frame(height: 46)
      .frame(maxWidth: 560)

      HStack {
        Text(time(model.positionMs))
        Spacer()
        Text("-" + time(max(0, model.durationMs - model.positionMs)))
      }
      .font(.system(size: 11).monospacedDigit())
      .foregroundStyle(.tertiary)
      .frame(maxWidth: 560)
    }
    .padding(.horizontal, 24)
  }

  private var progress: Double {
    model.durationMs > 0 ? Double(model.positionMs) / Double(model.durationMs) : 0
  }

  private func height(_ index: Int) -> CGFloat {
    let t = Double(index) / Double(bars)
    return CGFloat(8 + abs(sin(t * 11)) * 22 + (index % 5 == 0 ? 10 : 0))
  }

  private func time(_ ms: Int) -> String {
    String(format: "%d:%02d", ms / 60_000, (ms / 1000) % 60)
  }
}
```

- [ ] **Step 9: Letra, transporte y dock**

`App/Sources/Player/LyricsView.swift`:

```swift
import SwiftUI
import Core

struct LyricsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      if model.lyrics.isEmpty {
        Text("Sin letra. Coloca un archivo .lrc junto al audio.")
          .font(.system(size: 13)).foregroundStyle(.secondary)
      } else {
        let current = LyricsParser.index(atMs: model.positionMs, in: model.lyrics) ?? 0
        VStack(alignment: .leading, spacing: 18) {
          ForEach(Array(model.lyrics.enumerated()), id: \.offset) { index, line in
            Text(line.text)
              .font(.system(size: 27, weight: .semibold))
              .foregroundStyle(index == current ? .primary
                               : (abs(index - current) == 1 ? .secondary : .quaternary))
          }
        }
      }
    }
    .frame(maxWidth: 560, alignment: .leading)
    .frame(maxHeight: .infinity)
  }
}
```

`App/Sources/Player/TransportControls.swift`:

```swift
import SwiftUI

struct TransportControls: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 44) {
      Button { Task { await model.previous() } } label: {
        Image(systemName: "backward.fill").font(.system(size: 24))
      }
      Button { Task { await model.togglePlay() } } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 32))
          .contentTransition(.symbolEffect(.replace))
      }
      Button { Task { await model.next() } } label: {
        Image(systemName: "forward.fill").font(.system(size: 24))
      }
    }
    .buttonStyle(.plain)
    .padding(.top, 8)
  }
}
```

`App/Sources/Player/TransportDock.swift`:

```swift
import SwiftUI

struct TransportDock: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 12) {
      Button { } label: { Image(systemName: "speaker.fill").font(.system(size: 13)) }
        .buttonStyle(.plain)
        .frame(width: 44, height: 46)
        .background(.white, in: RoundedRectangle(cornerRadius: 13))
        .foregroundStyle(.black)

      Button { model.sheetOpen = true } label: {
        HStack(spacing: 8) {
          Circle().fill(model.controller.isBitPerfect ? .green : .orange).frame(width: 6, height: 6)
          Text(model.qualityPillLabel)
        }
      }
      .buttonStyle(.plain)
      .dockPill()

      Text(model.controller.isBitPerfect ? "bit-perfect" : "procesado")
        .dockPill()

      Spacer()

      if !model.nextTitle.isEmpty {
        HStack(spacing: 10) {
          RoundedRectangle(cornerRadius: 5).fill(model.nextTint).frame(width: 28, height: 28)
          VStack(alignment: .leading, spacing: 1) {
            Text("SIGUIENTE").font(.system(size: 8.5)).tracking(1.4).foregroundStyle(.tertiary)
            Text(model.nextTitle).font(.system(size: 11.5)).lineLimit(1)
          }
        }
        .dockPill()
      }
    }
    .padding(10)
    .frame(maxWidth: 760)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.14)))
    .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
    .padding(.bottom, 22).padding(.horizontal, 24)
  }
}

private extension View {
  func dockPill() -> some View {
    padding(.horizontal, 14).frame(height: 46)
      .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
  }
}
```

- [ ] **Step 10: Hoja de fuentes**

`App/Sources/Player/SourceSheet.swift`:

```swift
import SwiftUI

struct SourceSheet: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Capsule().fill(.secondary.opacity(0.4)).frame(width: 38, height: 4)
        .frame(maxWidth: .infinity)
      HStack(alignment: .firstTextBaseline) {
        Text("Fuentes · \(model.inspectedTitle)")
          .font(.system(size: 14, weight: .semibold))
        Spacer()
        Text("LADDER").font(.system(size: 9)).tracking(1.6).foregroundStyle(.tertiary)
      }
      ForEach(model.sheetSources) { source in
        Button { model.selectedProviderId = source.providerId } label: {
          HStack(spacing: 12) {
            Text(source.badge)
              .font(.system(size: 9))
              .frame(width: 22, height: 22)
              .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            Text(source.providerName).font(.system(size: 12.5))
            Spacer()
            Text(source.tierLabel).font(.system(size: 11.5).monospacedDigit())
            Text(source.methodLabel).font(.system(size: 10)).foregroundStyle(.tertiary)
              .frame(width: 150, alignment: .trailing)
            Image(systemName: source.providerId == model.selectedProviderId ? "checkmark" : "minus")
              .font(.system(size: 11))
              .foregroundStyle(source.providerId == model.selectedProviderId ? .green : .tertiary)
          }
          .padding(12)
          .background(
            RoundedRectangle(cornerRadius: 13)
              .fill(source.providerId == model.selectedProviderId
                    ? Color.green.opacity(0.10) : Color.white.opacity(0.05))
          )
          .overlay(
            RoundedRectangle(cornerRadius: 13)
              .strokeBorder(source.providerId == model.selectedProviderId
                            ? Color.green.opacity(0.4) : Color.white.opacity(0.08))
          )
        }
        .buttonStyle(.plain)
      }
      HStack(spacing: 10) {
        Button("Fijar \(model.selectedProviderName) para esta pista") { model.pin() }
          .buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
        Button("Ver capacidades") { }
          .buttonStyle(.bordered)
      }
      .padding(.top, 4)
    }
    .padding(18)
    .frame(maxWidth: 720)
  }
}
```

- [ ] **Step 11: Compilar y smoke**

```bash
cd App && xcodegen generate
xcodebuild -scheme BlobMusic -destination 'platform=macOS' build 2>&1 | grep -E "error:|BUILD" | head
open "$(xcodebuild -scheme BlobMusic -destination 'platform=macOS' -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR/{print $3; exit}')/BlobMusic.app"
```

Expected, contra `ui-v3.html`:
1. La ventana abre en el reproductor con el fondo del artwork difuminado.
2. `Portada / Letra / Cola` cambia de modo sin recargar la reproducción.
3. El waveform hace seek al pincharlo.
4. El chip de calidad abre la hoja con las fuentes y el tier medido.
5. `Space` pausa; `⌘→` avanza; la barra del minuto avanza sola.

- [ ] **Step 12: Commit**

```bash
git add App Packages && git commit -m "feat(app): immersive player with glass chrome, waveform and source sheet"
```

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
