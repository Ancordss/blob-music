# blob-music — Plan 1: dominio, identidad y biblioteca local

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** un paquete Swift que escanea una carpeta de música, deduplica por contenido, unifica la identidad de cada pista y produce, por pista, la lista ordenada de fuentes reproducibles.

**Architecture:** `Core` es puro (modelos de valor, `EditionParser`, `ArtistKey`, `IdentityResolver`, `TransportCapabilities`, `Resolver`). `Store` mapea a SwiftData. `Providers` escanea y lee tags con un lector inyectable. Un ejecutable `blobmusic-cli` hace de smoke real: carpeta → identidades → candidatos.

**Tech Stack:** Swift 6.0, macOS 14+, Swift Testing, SwiftData, CryptoKit (SHA-256), AVFoundation (solo lectura de tags), SPM.

## Prerrequisitos (bloqueante)

Este entorno tiene solo Command Line Tools, y eso **no** basta:

| Comando | Con CLT | Necesita |
|---|---|---|
| `swift test` (Swift Testing) | ✗ `plugin for module 'TestingMacros' not found` | Xcode 16+ |
| `@Model` de SwiftData | ✗ `plugin for module 'SwiftDataMacros' not found` | Xcode 16+ |
| SwiftUI / `xcodebuild` | ✗ | Xcode 16+ |

- [ ] **Paso 0: instalar Xcode y apuntar el toolchain**

```bash
xcodebuild -version          # debe imprimir Xcode 16.x o superior
sudo xcode-select -s /Applications/Xcode.app
swift --version              # debe decir Apple Swift version 6.x
```

Expected: `xcodebuild -version` imprime `Xcode 16.` o mayor. Si imprime `requires Xcode`, el resto del plan no puede ejecutarse.

---

## Chunk 1: Paquete

### Task 1: Esqueleto con tres targets reales

**Files:**
- Create: `Packages/BlobMusicKit/Package.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Version.swift`
- Create: `Packages/BlobMusicKit/Sources/Store/Placeholder.swift`
- Create: `Packages/BlobMusicKit/Sources/Providers/Placeholder.swift`
- Create: `Packages/BlobMusicKit/Sources/CLI/main.swift`
- Create: `Packages/BlobMusicKit/Tests/CoreTests/VersionTests.swift`
- Create: `Packages/BlobMusicKit/Tests/StoreTests/StoreTests.swift`
- Create: `Packages/BlobMusicKit/Tests/ProvidersTests/ProvidersTests.swift`
- Create: `.gitignore`
- Create: `Makefile`

- [ ] **Step 1: Crear la estructura sin archivos plantilla**

```bash
mkdir -p Packages/BlobMusicKit/{Sources/{Core,Store,Providers},Tests/{CoreTests,StoreTests,ProvidersTests}}
touch Packages/BlobMusicKit/Sources/{Core,Store,Providers}/.gitkeep
```

No se usa `swift package init`: deja `Sources/BlobMusicKit` y `Tests/BlobMusicKitTests` que el manifiesto no declara y SPM warn-ea en cada build.

- [ ] **Step 2: Manifiesto**

`Packages/BlobMusicKit/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "BlobMusicKit",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "Core", targets: ["Core"]),
    .library(name: "Store", targets: ["Store"]),
    .library(name: "Providers", targets: ["Providers"]),
    .executable(name: "blobmusic-cli", targets: ["CLI"]),
  ],
  targets: [
    .target(name: "Core"),
    .target(name: "Store", dependencies: ["Core"]),
    .target(name: "Providers", dependencies: ["Core"]),
    .executableTarget(name: "CLI", dependencies: ["Core", "Store", "Providers"],
                      path: "Sources/CLI"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
    .testTarget(name: "StoreTests", dependencies: ["Store", "Core"]),
    .testTarget(name: "ProvidersTests", dependencies: ["Providers", "Core"]),
  ]
)
```

- [ ] **Step 3: Archivos mínimos por target**

`Sources/Core/Version.swift`:

```swift
public enum BlobMusic {
  public static let version = "0.1.0"
}
```

`Sources/Store/Placeholder.swift`:

```swift
import Core

public enum StoreModule {
  public static let schemaVersion = 1
}
```

`Sources/Providers/Placeholder.swift`:

```swift
import Core

public enum ProvidersModule {
  public static let supportedExtensions: Set<String> = ["flac", "m4a", "alac", "wav", "aiff", "mp3"]
}
```

`Sources/CLI/main.swift`:

```swift
import Core

print("blob-music \(BlobMusic.version)")
```

- [ ] **Step 4: Tests que fallan**

`Tests/CoreTests/VersionTests.swift`:

```swift
import Testing
@testable import Core

@Suite("Version")
struct VersionTests {
  @Test func versionIsExposed() {
    #expect(BlobMusic.version == "0.1.0")
  }
}
```

`Tests/StoreTests/StoreTests.swift`:

```swift
import Testing
import SwiftData
@testable import Store

@Suite("Store")
struct StoreTests {
  @Test func schemaVersionIsExposed() {
    #expect(StoreModule.schemaVersion == 1)
  }
}
```

`Tests/ProvidersTests/ProvidersTests.swift`:

```swift
import Testing
@testable import Providers

@Suite("Providers")
struct ProvidersTests {
  @Test func flacIsSupported() {
    #expect(ProvidersModule.supportedExtensions.contains("flac"))
  }
}
```

- [ ] **Step 5: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "VersionTests/"`
Expected: `✔ Test run with 1 test passed` y `Version/versionIsExposed()`

Un filtro sin coincidencias sale con código 0 y sin tests: si no aparece el conteo, el filtro está mal, no el código.

- [ ] **Step 6: Makefile**

```make
PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit
ARGS := $(filter-out test build cli app clean,$(MAKECMDGOALS))

.PHONY: test build cli app
test:
	swift test --package-path $(PKG) -Xswiftc -plugin-path -Xswiftc $(PLUGINS)
build:
	swift build --package-path $(PKG)
cli:
	swift run --package-path $(PKG) blobmusic-cli $(ARGS)
app:
	swift run --package-path $(PKG) BlobMusic

# metas posicionales: `make cli /ruta` en vez de `make cli -- /ruta`
$(ARGS):
	@:
```

El `-plugin-path` es obligatorio en esta máquina (solo Command Line Tools): sin él, Swift Testing no encuentra su macro plugin.

`.gitignore`:

```
.build/
.swiftpm/
DerivedData/
.DS_Store
```

- [ ] **Step 7: Commit**

```bash
git add Packages Makefile .gitignore
git commit -m "chore(core): scaffold BlobMusicKit with Core, Store, Providers and CLI"
```

---

## Chunk 2: Calidad

### Task 2: `QualityTier` y `QualityLadder`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/QualityTier.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/QualityLadder.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/QualityTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
@testable import Core

@Suite("Quality")
struct QualityTests {
  private func t(_ c: QualityTier.Codec, _ d: Int, _ r: Int, _ b: Int = 0) -> QualityTier {
    QualityTier(codec: c, bitDepth: d, sampleRateHz: r, bitrateKbps: b)
  }

  @Test func losslessBeatsLossy() {
    #expect(t(.flac, 16, 44_100) > t(.aac, 0, 44_100, 320))
    #expect(t(.flac, 16, 44_100).isLossless)
    #expect(!t(.aac, 0, 44_100, 256).isLossless)
  }

  @Test func bitDepthBreaksTies() {
    #expect(t(.flac, 24, 96_000) > t(.flac, 16, 44_100))
  }

  @Test func unknownTierFallsBetweenKnownOnes() {
    let ladder = QualityLadder.standard
    let unknown = t(.flac, 20, 48_000)
    #expect(ladder.position(of: unknown) > ladder.position(of: t(.flac, 24, 96_000)))
    #expect(ladder.position(of: unknown) < ladder.position(of: t(.aac, 0, 44_100, 256)))
  }

  @Test func aac256IsLastInStandardLadder() {
    let ladder = QualityLadder.standard
    #expect(ladder.position(of: t(.aac, 0, 44_100, 256)) == ladder.tiers.count - 1)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "QualityTests/"`
Expected: error de compilación `cannot find 'QualityTier' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/QualityTier.swift`:

```swift
public struct QualityTier: Hashable, Codable, Sendable, Comparable {
  public enum Codec: String, Codable, Sendable {
    case flac, alac, wav, aiff, aac, mp3, opus, vorbis
    public var isLossless: Bool {
      switch self {
      case .flac, .alac, .wav, .aiff: true
      case .aac, .mp3, .opus, .vorbis: false
      }
    }
  }

  public let codec: Codec
  public let bitDepth: Int        // 0 en lossy
  public let sampleRateHz: Int
  public let bitrateKbps: Int     // 0 en lossless

  public init(codec: Codec, bitDepth: Int, sampleRateHz: Int, bitrateKbps: Int) {
    self.codec = codec
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.bitrateKbps = bitrateKbps
  }

  public var isLossless: Bool { codec.isLossless }

  public var rank: Int {
    (isLossless ? 1_000_000 : 0) + bitDepth * 1_000 + sampleRateHz / 100 + bitrateKbps / 32
  }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

  public var label: String {
    isLossless ? "\(codec.rawValue.uppercased()) \(bitDepth)/\(sampleRateHz / 1000)"
               : "\(codec.rawValue.uppercased()) \(bitrateKbps)"
  }
}
```

`Sources/Core/QualityLadder.swift`:

```swift
public struct QualityLadder: Codable, Sendable, Equatable {
  public var tiers: [QualityTier]

  public init(tiers: [QualityTier]) { self.tiers = tiers }

  public static let standard = QualityLadder(tiers: [
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 192_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0),
    .init(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    .init(codec: .alac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    .init(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320),
    .init(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256),
  ])

  /// 0 = mejor. Un tier desconocido se ubica contando cuántos tiers lo superan,
  /// así nunca cae al final por no estar en la lista.
  public func position(of tier: QualityTier) -> Int {
    if let index = tiers.firstIndex(of: tier) { return index }
    return tiers.filter { $0 > tier }.count
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "QualityTests/"`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): quality tier and ladder with unknown-tier fallback"
```

---

## Chunk 3: Edición

### Task 3: `EditionParser`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/EditionParser.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/EditionParserTests.swift`

- [ ] **Step 1: Test con los casos que rompen el matching**

```swift
import Testing
@testable import Core

@Suite("EditionParser")
struct EditionParserTests {
  @Test(arguments: [
    ("Bohemian Rhapsody - Remastered 2011", "bohemian rhapsody", "remastered-2011"),
    ("Bohemian Rhapsody (Live Aid)", "bohemian rhapsody", "live"),
    ("Nights", "nights", ""),
    ("Song (feat. SZA)", "song", ""),
    ("Song (Official Video)", "song", ""),
    ("Song (Deluxe Edition)", "song", ""),
    ("Song (Acoustic)", "song", "alt-version"),
    ("Song - 2019 Remaster", "song", "remastered-2019"),
    ("Live Forever", "live forever", ""),
    ("Seaside Rendezvous", "seaside rendezvous", ""),
  ])
  func parsesEditions(raw: String, base: String, edition: String) {
    let parsed = EditionParser.parse(raw)
    #expect(parsed.baseTitle == base)
    #expect(parsed.edition == edition)
  }

  @Test func featMovesToFeaturedArtist() {
    #expect(EditionParser.parse("Kill Bill (feat. SZA)").featuredArtist == "SZA")
  }

  @Test func liveInsideWordIsNotAnEdition() {
    #expect(EditionParser.parse("Live Forever").edition == "")
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "EditionParserTests/"`
Expected: error `cannot find 'EditionParser' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/EditionParser.swift`:

```swift
import Foundation

public struct ParsedTitle: Hashable, Sendable {
  public let baseTitle: String
  public let edition: String        // "", "live", "alt-version", "remastered-2011"
  public let featuredArtist: String?
}

public enum EditionParser {
  private static let bracket = try! NSRegularExpression(pattern: #"[\(\[]([^\)\]]*)[\)\]]"#)
  private static let featPrefix = try! NSRegularExpression(
    pattern: #"^(feat\.?|ft\.?|featuring|with)\s+"#, options: [.caseInsensitive])

  public static func parse(_ raw: String) -> ParsedTitle {
    var head = raw
    var decorations: [String] = []

    // Separadores " - Algo" al final, solo si Algo es una decoración conocida.
    while let sep = head.range(of: " - ", options: .backwards) {
      let tail = String(head[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
      guard isDecoration(tail) else { break }
      decorations.insert(tail, at: 0)
      head = String(head[..<sep.lowerBound])
    }

    // Grupos entre paréntesis o corchetes, en cualquier posición.
    let ns = head as NSString
    for match in bracket.matches(in: head, range: NSRange(location: 0, length: ns.length)).reversed() {
      decorations.insert(ns.substring(with: match.range(at: 1)), at: 0)
      head = (head as NSString).replacingCharacters(in: match.range, with: "")
    }

    var edition = ""
    var featured: String?
    for decoration in decorations {
      let result = classify(decoration)
      if featured == nil, let f = result.featured { featured = f }
      if edition.isEmpty, let e = result.edition { edition = e }
    }

    let base = normalize(head)
    return ParsedTitle(baseTitle: base.isEmpty ? normalize(raw) : base,
                       edition: edition, featuredArtist: featured)
  }

  private static func isDecoration(_ text: String) -> Bool {
    let result = classify(text)
    return result.edition != nil || result.featured != nil || isNoise(text)
  }

  private static func isNoise(_ text: String) -> Bool {
    let n = normalize(text)
    return ["official", "lyric", "audio", "deluxe", "bonus", "explicit", "video", "edition"]
      .contains { n.contains($0) }
  }

  private static func classify(_ raw: String) -> (edition: String?, featured: String?) {
    let n = normalize(raw)
    if let match = featPrefix.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
       let range = Range(match.range, in: raw) {
      return (nil, String(raw[range.upperBound...]).trimmingCharacters(in: .whitespaces))
    }
    if n.contains("remaster") {
      let year = raw.components(separatedBy: CharacterSet.decimalDigits.inverted)
        .first { $0.count == 4 }
      return (year.map { "remastered-\($0)" } ?? "remastered", nil)
    }
    if n.hasPrefix("live") { return ("live", nil) }
    if ["acoustic", "unplugged", "demo", "instrumental", "a cappella", "acapella"]
        .contains(where: { n.contains($0) }) { return ("alt-version", nil) }
    return (nil, nil)
  }

  static func normalize(_ text: String) -> String {
    let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                              locale: Locale(identifier: "en_US_POSIX"))
    let cleaned = folded.replacingOccurrences(of: #"[\p{P}\p{S}]+"#, with: " ",
                                              options: .regularExpression)
    return cleaned.split(separator: " ").joined(separator: " ")
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "EditionParserTests/"`
Expected: `✔ Test run with 3 tests passed` y `parsesEditions(...) with 10 test cases passed` (Swift Testing cuenta funciones, no casos).

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): edition parser driven by decorations, not word hits"
```

---

## Chunk 4: Identidad

### Task 4: `ArtistKey`, `TrackIdentity` y `IdentityResolver`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/ArtistKey.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/TrackIdentity.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/IdentityResolver.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/IdentityResolverTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
import Foundation
@testable import Core

@Suite("IdentityResolver")
struct IdentityResolverTests {
  private func candidate(_ title: String, _ artist: String, _ ms: Int,
                         isrc: String? = nil, mbid: String? = nil) -> TrackCandidate {
    TrackCandidate(title: title, artist: artist, durationMs: ms, isrc: isrc, mbid: mbid)
  }

  private func identity(from c: TrackCandidate) -> TrackIdentity {
    TrackIdentity(id: UUID(), title: c.title, baseTitle: c.parsed.baseTitle,
                  edition: c.parsed.edition, artistCredit: c.artist,
                  artistKey: c.artistKey, durationMs: c.durationMs,
                  isrc: c.isrc, mbid: c.mbid, confidence: 0)
  }

  @Test func isrcMatchWinsEvenAcrossEditions() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000, isrc: "USUM71703861"))
    let incoming = candidate("Nights (Remastered 2020)", "Frank Ocean", 303_000, isrc: "USUM71703861")
    guard case .same(let hit) = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .same"); return
    }
    #expect(hit.id == existing.id)
  }

  @Test func sameArtistTitleAndCloseDurationIsSame() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    let incoming = candidate("Nights", "Frank Ocean", 304_800)
    guard case .same = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .same"); return
    }
  }

  @Test func durationBetweenTwoAndFiveSecondsNeedsConfirmation() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    let incoming = candidate("Nights", "Frank Ocean", 306_500)
    guard case .propose(_, let confidence) = IdentityResolver.decide(incoming, among: [existing]) else {
      Issue.record("esperaba .propose"); return
    }
    #expect(abs(confidence - 0.4) < 0.0001)
  }

  @Test func durationBeyondFiveSecondsIsNew() {
    let existing = identity(from: candidate("Nights", "Frank Ocean", 303_000))
    #expect(IdentityResolver.decide(candidate("Nights", "Frank Ocean", 312_000),
                                    among: [existing]) == .new)
  }

  @Test func differentEditionIsNew() {
    let existing = identity(from: candidate("Bohemian Rhapsody", "Queen", 354_000))
    #expect(IdentityResolver.decide(candidate("Bohemian Rhapsody (Live Aid)", "Queen", 354_000),
                                    among: [existing]) == .new)
  }

  @Test func artistKeyCollapsesArticlesAndAccents() {
    #expect(ArtistKey.normalize("The Beatles") == ArtistKey.normalize("Beatles"))
    #expect(ArtistKey.normalize("Björk") == ArtistKey.normalize("Bjork"))
    #expect(ArtistKey.normalize("Simon & Garfunkel") == "simon and garfunkel")
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "IdentityResolverTests/"`
Expected: error `cannot find 'TrackCandidate' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/ArtistKey.swift`:

```swift
import Foundation

public enum ArtistKey {
  public static func normalize(_ raw: String) -> String {
    // "&" se expande ANTES de normalizar: `EditionParser.normalize` convierte la
    // puntuación en espacio y "Simon & Garfunkel" se perdería.
    var prepared = raw.replacingOccurrences(of: "&", with: " and ")
    if let bracket = prepared.range(of: " (") {
      prepared = String(prepared[..<bracket.lowerBound])
    }
    var n = EditionParser.normalize(prepared)
    if n.hasPrefix("the ") { n.removeFirst(4) }
    for stop in [" feat ", " ft ", " featuring "] {
      if let range = n.range(of: stop) { n = String(n[..<range.lowerBound]) }
    }
    return n.trimmingCharacters(in: .whitespaces)
  }
}
```

`Sources/Core/TrackIdentity.swift`:

```swift
import Foundation

public struct TrackCandidate: Hashable, Sendable {
  public let title: String
  public let artist: String
  public let durationMs: Int
  public let isrc: String?
  public let mbid: String?

  public init(title: String, artist: String, durationMs: Int,
              isrc: String? = nil, mbid: String? = nil) {
    self.title = title
    self.artist = artist
    self.durationMs = durationMs
    self.isrc = isrc
    self.mbid = mbid
  }

  public var parsed: ParsedTitle { EditionParser.parse(title) }
  public var artistKey: String { ArtistKey.normalize(artist) }
}

public struct TrackIdentity: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let title: String
  public let baseTitle: String
  public let edition: String
  public let artistCredit: String
  public let artistKey: String
  public let durationMs: Int
  public let isrc: String?
  public let mbid: String?
  public let confidence: Double
  public let releaseGroupMbid: String?

  public init(id: UUID, title: String, baseTitle: String, edition: String,
              artistCredit: String, artistKey: String, durationMs: Int,
              isrc: String?, mbid: String?, confidence: Double,
              releaseGroupMbid: String? = nil) {
    self.id = id
    self.title = title
    self.baseTitle = baseTitle
    self.edition = edition
    self.artistCredit = artistCredit
    self.artistKey = artistKey
    self.durationMs = durationMs
    self.isrc = isrc
    self.mbid = mbid
    self.confidence = confidence
    self.releaseGroupMbid = releaseGroupMbid
  }
}
```

`Sources/Core/IdentityResolver.swift`:

```swift
public enum IdentityDecision: Hashable, Sendable {
  case same(TrackIdentity)
  case propose(TrackIdentity, confidence: Double)
  case new
}

public enum IdentityResolver {
  public static let autoLinkGapMs = 2_000
  public static let proposalGapMs = 5_000

  public static func decide(_ candidate: TrackCandidate,
                            among existing: [TrackIdentity]) -> IdentityDecision {
    if let isrc = candidate.isrc,
       let hit = existing.first(where: { $0.isrc == isrc }) {
      return .same(hit)
    }
    if let mbid = candidate.mbid,
       let hit = existing.first(where: { $0.mbid == mbid }) {
      return .same(hit)
    }

    let parsed = candidate.parsed
    let key = candidate.artistKey

    var proposal: (TrackIdentity, Double)?
    for identity in existing {
      guard identity.baseTitle == parsed.baseTitle,
            identity.edition == parsed.edition,
            identity.artistKey == key else { continue }
      let gap = abs(identity.durationMs - candidate.durationMs)
      if gap <= autoLinkGapMs { return .same(identity) }
      if gap <= proposalGapMs, proposal == nil { proposal = (identity, 0.4) }
    }

    if let (identity, confidence) = proposal {
      return .propose(identity, confidence: confidence)
    }
    return .new
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "IdentityResolverTests/"`
Expected: `✔ Test run with 6 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): identity resolver with duration bands and artist key"
```

---

## Chunk 5: Resolución

### Task 5: `Source`, `Candidate` y `Resolver`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/TransportCapabilities.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Source.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/ResolutionEnvironment.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Override.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Resolver.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/ResolverTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
import Foundation
@testable import Core

@Suite("Resolver")
struct ResolverTests {
  private func tier(_ c: QualityTier.Codec, _ d: Int, _ r: Int, _ b: Int = 0) -> QualityTier {
    QualityTier(codec: c, bitDepth: d, sampleRateHz: r, bitrateKbps: b)
  }
  private let flac24 = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  private let flac16 = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
  private let alac24 = QualityTier(codec: .alac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0)

  private func source(_ provider: String, _ tier: QualityTier,
                      method: SourceMethod = .localFile,
                      health: SourceHealth = .ok) -> Source {
    Source(providerId: provider, providerRef: "\(provider)-1", tier: tier,
           method: method, health: health)
  }

  private func env(providers: Set<String> = ["local", "rd", "apple"],
                   authorized: Set<String> = ["apple"],
                   backend: ResolutionEnvironment.NativeBackend = .bitPerfect,
                   offline: Bool = false) -> ResolutionEnvironment {
    ResolutionEnvironment(availableProviders: providers, authorizedProviders: authorized,
                          nativeBackend: backend, isOffline: offline)
  }

  private let id = UUID()

  @Test func ladderOrderPutsBestFirst() {
    let sources = [source("apple", alac24), source("local", flac24), source("rd", flac16)]
    let out = Resolver.resolve(identityId: id, sources: sources, ladder: .standard,
                               overrides: [], env: env())
    #expect(out.map(\.source.providerId) == ["local", "apple", "rd"])
  }

  @Test func candidatesCarryRealCapabilities() {
    let bitPerfect = Resolver.resolve(identityId: id, sources: [source("local", flac24)],
                                      ladder: .standard, overrides: [], env: env())
    #expect(bitPerfect.first?.isBitPerfect == true)
    #expect(bitPerfect.first?.capabilities.contains(.rateMatch) == true)

    let processed = Resolver.resolve(identityId: id, sources: [source("local", flac24)],
                                     ladder: .standard, overrides: [],
                                     env: env(backend: .processed))
    #expect(processed.first?.isBitPerfect == false)
    #expect(processed.first?.capabilities.contains(.appVolume) == true)
  }

  @Test func bridgedCandidateCanSeekButNotReshapeAudio() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [], env: env())
    #expect(out.first?.capabilities.contains(.seek) == true)
    #expect(out.first?.capabilities.contains(.rateMatch) == false)
    #expect(out.first?.isBitPerfect == false)
  }

  @Test func missingAndDuplicateSourcesAreExcluded() {
    let sources = [source("local", flac24, health: .missing),
                   source("rd", flac16, health: .duplicate),
                   source("apple", alac24)]
    let out = Resolver.resolve(identityId: id, sources: sources, ladder: .standard,
                               overrides: [], env: env())
    #expect(out.map(\.source.providerId) == ["apple"])
  }

  @Test func unavailableProviderIsExcluded() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24), source("local", flac24)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["local"], authorized: []))
    #expect(out.map(\.source.providerId) == ["local"])
  }

  @Test func bridgedNeedsAuthorization() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["apple"], authorized: []))
    #expect(out.isEmpty)
  }

  @Test func userOverrideBeatsTheLadder() {
    let override = Override(id: UUID(), identityId: id, preferredProviderId: "apple",
                            preferredSourceRef: nil, createdAt: .now, deletedAt: nil)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24),
                                         source("apple", alac24, method: .bridgedSession)],
                               ladder: .standard, overrides: [override], env: env())
    #expect(out.first?.source.providerId == "apple")
  }

  @Test func overrideForAnotherIdentityIsIgnored() {
    let other = Override(id: UUID(), identityId: UUID(), preferredProviderId: "apple",
                         preferredSourceRef: nil, createdAt: .now, deletedAt: nil)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24), source("apple", alac24)],
                               ladder: .standard, overrides: [other], env: env())
    #expect(out.first?.source.providerId == "local")
  }

  @Test func deletedOverrideIsIgnored() {
    let dead = Override(id: UUID(), identityId: id, preferredProviderId: "apple",
                        preferredSourceRef: nil, createdAt: .now, deletedAt: .now)
    let out = Resolver.resolve(identityId: id,
                               sources: [source("local", flac24), source("apple", alac24)],
                               ladder: .standard, overrides: [dead], env: env())
    #expect(out.first?.source.providerId == "local")
  }

  @Test func offlineDropsDirectURL() {
    let out = Resolver.resolve(identityId: id,
                               sources: [source("rd", flac16, method: .directURL),
                                         source("local", flac24)],
                               ladder: .standard, overrides: [],
                               env: env(providers: ["rd", "local"], authorized: [], offline: true))
    #expect(out.map(\.source.providerId) == ["local"])
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "^ResolverTests/"`
Expected: error `cannot find 'Source' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/TransportCapabilities.swift`:

```swift
public struct TransportCapabilities: OptionSet, Codable, Sendable, Hashable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }

  public static let seek           = TransportCapabilities(rawValue: 1 << 0)
  public static let gapless        = TransportCapabilities(rawValue: 1 << 1)
  public static let rateMatch      = TransportCapabilities(rawValue: 1 << 2)
  public static let appVolume      = TransportCapabilities(rawValue: 1 << 3)
  public static let equalizer      = TransportCapabilities(rawValue: 1 << 4)
  public static let crossfade      = TransportCapabilities(rawValue: 1 << 5)
  public static let qualityControl = TransportCapabilities(rawValue: 1 << 6)
  public static let hostQueue      = TransportCapabilities(rawValue: 1 << 7)
}
```

`Sources/Core/Source.swift`:

```swift
import Foundation

public enum SourceMethod: String, Codable, Sendable {
  case localFile, directURL, bridgedSession
}

public enum SourceHealth: String, Codable, Sendable {
  case ok, stale, missing, duplicate
}

public struct Source: Hashable, Sendable {
  public let providerId: String
  public let providerRef: String
  public let tier: QualityTier
  public let method: SourceMethod
  public let health: SourceHealth
  public let isMeasured: Bool
  public let lastVerifiedAt: Date?

  public init(providerId: String, providerRef: String, tier: QualityTier,
              method: SourceMethod, health: SourceHealth = .ok,
              isMeasured: Bool = false, lastVerifiedAt: Date? = nil) {
    self.providerId = providerId
    self.providerRef = providerRef
    self.tier = tier
    self.method = method
    self.health = health
    self.isMeasured = isMeasured
    self.lastVerifiedAt = lastVerifiedAt
  }

  public var key: String { "\(providerId):\(providerRef)" }
}
```

`Sources/Core/ResolutionEnvironment.swift`:

```swift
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
```

`Sources/Core/Override.swift`:

```swift
import Foundation

public struct Override: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let identityId: UUID
  public let preferredProviderId: String
  public let preferredSourceRef: String?
  public let createdAt: Date
  public let deletedAt: Date?

  public init(id: UUID, identityId: UUID, preferredProviderId: String,
              preferredSourceRef: String?, createdAt: Date, deletedAt: Date?) {
    self.id = id
    self.identityId = identityId
    self.preferredProviderId = preferredProviderId
    self.preferredSourceRef = preferredSourceRef
    self.createdAt = createdAt
    self.deletedAt = deletedAt
  }
}
```

`Sources/Core/Resolver.swift`:

```swift
import Foundation

public struct Candidate: Hashable, Sendable {
  public let source: Source
  public let capabilities: TransportCapabilities
  public let isBitPerfect: Bool

  public init(source: Source, capabilities: TransportCapabilities, isBitPerfect: Bool) {
    self.source = source
    self.capabilities = capabilities
    self.isBitPerfect = isBitPerfect
  }
}

public enum Resolver {
  public static func capabilities(for method: SourceMethod,
                                  backend: ResolutionEnvironment.NativeBackend)
    -> (TransportCapabilities, Bool) {
    switch method {
    case .bridgedSession:
      return ([.seek, .hostQueue], false)
    case .localFile, .directURL:
      switch backend {
      case .bitPerfect:
        return ([.seek, .gapless, .rateMatch, .hostQueue], true)
      case .processed:
        return ([.seek, .gapless, .appVolume, .equalizer, .crossfade, .hostQueue], false)
      }
    }
  }

  public static func resolve(identityId: UUID, sources: [Source], ladder: QualityLadder,
                             overrides: [Override],
                             env: ResolutionEnvironment) -> [Candidate] {
    let override = overrides.first { $0.identityId == identityId && $0.deletedAt == nil }

    return sources
      .filter { $0.health != .missing && $0.health != .duplicate }
      .filter { env.availableProviders.contains($0.providerId) }
      .filter { !(env.isOffline && $0.method == .directURL) }
      .filter { $0.method != .bridgedSession || env.authorizedProviders.contains($0.providerId) }
      .map { source in
        let (capabilities, bitPerfect) = capabilities(for: source.method, backend: env.nativeBackend)
        return Candidate(source: source, capabilities: capabilities, isBitPerfect: bitPerfect)
      }
      .sorted { a, b in
        if let o = override {
          let aPinned = o.preferredSourceRef != nil && a.source.providerRef == o.preferredSourceRef
          let bPinned = o.preferredSourceRef != nil && b.source.providerRef == o.preferredSourceRef
          if aPinned != bPinned { return aPinned }
          let aHit = a.source.providerId == o.preferredProviderId
          let bHit = b.source.providerId == o.preferredProviderId
          if aHit != bHit { return aHit }
        }
        let pa = ladder.position(of: a.source.tier)
        let pb = ladder.position(of: b.source.tier)
        if pa != pb { return pa < pb }
        if a.source.health != b.source.health { return a.source.health == .ok }
        let da = a.source.lastVerifiedAt ?? .distantPast
        let db = b.source.lastVerifiedAt ?? .distantPast
        if da != db { return da > db }
        return a.source.providerId < b.source.providerId
      }
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "^ResolverTests/"`
Expected: `✔ Test run with 10 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): pure resolver with capabilities, overrides and offline rules"
```

---

## Chunk 6: Persistencia

### Task 6: Modelos SwiftData y mapeo

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Store/Records.swift`
- Create: `Packages/BlobMusicKit/Sources/Store/StoreContainer.swift`
- Create: `Packages/BlobMusicKit/Sources/Store/Mapper.swift`
- Test: `Packages/BlobMusicKit/Tests/StoreTests/MapperTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
import Foundation
import SwiftData
@testable import Store
@testable import Core

@Suite("Mapper")
struct MapperTests {
  private func identity() -> TrackIdentity {
    TrackIdentity(id: UUID(), title: "Nights", baseTitle: "nights", edition: "",
                  artistCredit: "Frank Ocean", artistKey: "frank ocean",
                  durationMs: 303_000, isrc: nil, mbid: nil, confidence: 0.9)
  }

  @Test func identityRoundTrips() {
    let record = TrackIdentityRecord(identity())
    #expect(record.baseTitle == "nights")
    #expect(record.durationMs == 303_000)
    #expect(record.identity.id == record.id)
  }

  @Test func sourceRoundTrips() {
    let id = UUID()
    let source = Source(providerId: "local", providerRef: "/x/a.flac",
                        tier: QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
                        method: .localFile, health: .ok, isMeasured: true)
    let record = SourceRecord(identityId: id, source: source)
    #expect(record.providerId == "local")
    #expect(record.tier.codec == .flac)
    #expect(record.source?.health == .ok)
  }

  @Test func containerOpensInMemory() throws {
    let container = try StoreContainer.inMemory()
    let context = ModelContext(container)
    let record = TrackIdentityRecord(identity())
    context.insert(record)
    try context.save()
    #expect(try context.fetch(FetchDescriptor<TrackIdentityRecord>()).count == 1)
  }

  @Test func deletedOverrideIsNotReturnedAsActive() {
    let override = OverrideRecord(Override(id: UUID(), identityId: UUID(),
                                           preferredProviderId: "apple",
                                           preferredSourceRef: nil,
                                           createdAt: .now, deletedAt: nil))
    #expect(override.isActive)
    override.deletedAt = .now
    #expect(!override.isActive)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "MapperTests/"`
Expected: error `cannot find 'TrackIdentityRecord' in scope`

- [ ] **Step 3: Implementar**

`Sources/Store/Records.swift`:

```swift
import Foundation
import SwiftData
import Core

// SwiftData + CloudKit: sin @Attribute(.unique), todo opcional o con default.

@Model public final class TrackIdentityRecord {
  public var id: UUID = UUID()
  public var title: String = ""
  public var baseTitle: String = ""
  public var edition: String = ""
  public var artistCredit: String = ""
  public var artistKey: String = ""
  public var durationMs: Int = 0
  public var isrc: String?
  public var mbid: String?
  public var releaseGroupMbid: String?
  public var confidence: Double = 0
  public var createdAt: Date = Date()
  public var modifiedAt: Date = Date()

  public init(_ identity: TrackIdentity) {
    id = identity.id
    title = identity.title
    baseTitle = identity.baseTitle
    edition = identity.edition
    artistCredit = identity.artistCredit
    artistKey = identity.artistKey
    durationMs = identity.durationMs
    isrc = identity.isrc
    mbid = identity.mbid
    confidence = identity.confidence
  }

  public var identity: TrackIdentity {
    TrackIdentity(id: id, title: title, baseTitle: baseTitle, edition: edition,
                  artistCredit: artistCredit, artistKey: artistKey,
                  durationMs: durationMs, isrc: isrc, mbid: mbid, confidence: confidence)
  }
}

@Model public final class SourceRecord {
  public var id: UUID = UUID()
  public var identityId: UUID = UUID()
  public var providerId: String = ""
  public var providerRef: String = ""
  public var codec: String = ""
  public var bitDepth: Int = 0
  public var sampleRateHz: Int = 0
  public var bitrateKbps: Int = 0
  public var isMeasured: Bool = false
  public var methodRaw: String = SourceMethod.localFile.rawValue
  public var healthRaw: String = SourceHealth.ok.rawValue
  public var lastVerifiedAt: Date?
  public var modifiedAt: Date = Date()

  public init(identityId: UUID, source: Source) {
    self.identityId = identityId
    providerId = source.providerId
    providerRef = source.providerRef
    codec = source.tier.codec.rawValue
    bitDepth = source.tier.bitDepth
    sampleRateHz = source.tier.sampleRateHz
    bitrateKbps = source.tier.bitrateKbps
    isMeasured = source.isMeasured
    methodRaw = source.method.rawValue
    healthRaw = source.health.rawValue
    lastVerifiedAt = source.lastVerifiedAt
  }

  public var tier: QualityTier {
    QualityTier(codec: QualityTier.Codec(rawValue: codec) ?? .aac,
                bitDepth: bitDepth, sampleRateHz: sampleRateHz, bitrateKbps: bitrateKbps)
  }

  public var source: Source? {
    guard let method = SourceMethod(rawValue: methodRaw),
          let health = SourceHealth(rawValue: healthRaw) else { return nil }
    return Source(providerId: providerId, providerRef: providerRef, tier: tier,
                  method: method, health: health, isMeasured: isMeasured,
                  lastVerifiedAt: lastVerifiedAt)
  }
}

@Model public final class OverrideRecord {
  public var id: UUID = UUID()
  public var identityId: UUID = UUID()
  public var preferredProviderId: String = ""
  public var preferredSourceRef: String?
  public var createdAt: Date = Date()
  public var deletedAt: Date?
  public var modifiedAt: Date = Date()

  public init(_ override: Override) {
    id = override.id
    identityId = override.identityId
    preferredProviderId = override.preferredProviderId
    preferredSourceRef = override.preferredSourceRef
    createdAt = override.createdAt
    deletedAt = override.deletedAt
  }

  public var isActive: Bool { deletedAt == nil }

  public var override: Override {
    Override(id: id, identityId: identityId, preferredProviderId: preferredProviderId,
             preferredSourceRef: preferredSourceRef, createdAt: createdAt, deletedAt: deletedAt)
  }
}

@Model public final class IdentityLinkRecord {
  public var id: UUID = UUID()
  public var fromIdentityId: UUID = UUID()
  public var toIdentityId: UUID = UUID()
  public var origin: String = "user"
  public var createdAt: Date = Date()
  public var deletedAt: Date?
  public var modifiedAt: Date = Date()
}

@Model public final class QualityLadderRecord {
  public var id: UUID = UUID()
  public var tiersJSON: Data = Data()
  public var modifiedAt: Date = Date()

  public init(ladder: QualityLadder) {
    tiersJSON = (try? JSONEncoder().encode(ladder)) ?? Data()
  }

  public var ladder: QualityLadder {
    (try? JSONDecoder().decode(QualityLadder.self, from: tiersJSON)) ?? .standard
  }
}
```

`Sources/Store/StoreContainer.swift`:

```swift
import Foundation
import SwiftData

public enum StoreContainer {
  public static let schema = Schema([
    TrackIdentityRecord.self,
    SourceRecord.self,
    OverrideRecord.self,
    IdentityLinkRecord.self,
    QualityLadderRecord.self,
  ])

  public static func inMemory() throws -> ModelContainer {
    try ModelContainer(for: schema,
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
  }

  public static func onDisk(at url: URL) throws -> ModelContainer {
    try ModelContainer(for: schema,
                       configurations: ModelConfiguration(url: url))
  }
}
```

Borrar el placeholder y su test, ya reemplazados:

```bash
rm Packages/BlobMusicKit/Sources/Store/Placeholder.swift \
   Packages/BlobMusicKit/Tests/StoreTests/StoreTests.swift
```

`Sources/Store/Mapper.swift`:

```swift
import Foundation
import Core

public enum Mapper {
  public static func sources(for identityId: UUID,
                             records: [SourceRecord]) -> [Source] {
    records.filter { $0.identityId == identityId }.compactMap(\.source)
  }

  public static func activeOverrides(_ records: [OverrideRecord]) -> [Override] {
    records.filter(\.isActive).map(\.override)
  }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "MapperTests/"`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(store): SwiftData records and mapping to domain types"
```

---

## Chunk 7: Escaneo

### Task 7: `LocalScanner` con deduplicación por contenido

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Providers/FileTags.swift`
- Create: `Packages/BlobMusicKit/Sources/Providers/LocalScanner.swift`
- Create: `Packages/BlobMusicKit/Sources/Providers/AVFileTagReader.swift`
- Test: `Packages/BlobMusicKit/Tests/ProvidersTests/LocalScannerTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
import Foundation
@testable import Providers
@testable import Core

@Suite("LocalScanner")
struct LocalScannerTests {
  private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("blobmusic-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func write(_ dir: URL, _ name: String, _ bytes: Data) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try bytes.write(to: url)
    return url
  }

  private struct FakeReader: FileTagReader {
    var tags: [String: FileTags]
    func read(_ url: URL) throws -> FileTags {
      tags[url.lastPathComponent] ?? FileTags(title: url.deletingPathExtension().lastPathComponent,
                                              artist: "Unknown", album: nil, durationMs: 0,
                                              codec: "flac", bitDepth: 24,
                                              sampleRateHz: 96_000, bitrateKbps: 0)
    }
  }

  @Test func scansSupportedExtensionsOnly() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 1, count: 64))
    _ = try write(dir, "b.txt", Data(repeating: 2, count: 64))
    let scanner = LocalScanner(reader: FakeReader(tags: [:]))
    let files = try scanner.scan([dir])
    #expect(files.count == 1)
    #expect(files.first?.url.lastPathComponent == "a.flac")
  }

  @Test func identicalContentIsDeduplicatedKeepingBestTier() throws {
    let dir = try tempDir()
    let bytes = Data(repeating: 7, count: 128)
    _ = try write(dir, "a.mp3", bytes)
    _ = try write(dir, "b.flac", bytes)
    let reader = FakeReader(tags: [
      "a.mp3": FileTags(title: "Song", artist: "A", album: nil, durationMs: 1000,
                        codec: "mp3", bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320),
      "b.flac": FileTags(title: "Song", artist: "A", album: nil, durationMs: 1000,
                         codec: "flac", bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    ])
    let files = try LocalScanner(reader: reader).scan([dir])
    #expect(files.count == 1)
    #expect(files.first?.tags.codec == "flac")
  }

  @Test func differentContentSurvivesDedupe() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 1, count: 64))
    _ = try write(dir, "b.flac", Data(repeating: 2, count: 64))
    let files = try LocalScanner(reader: FakeReader(tags: [:])).scan([dir])
    #expect(files.count == 2)
  }

  @Test func hashIsStableAcrossScans() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 9, count: 512))
    let scanner = LocalScanner(reader: FakeReader(tags: [:]))
    let first = try scanner.scan([dir]).first?.contentHash
    let second = try scanner.scan([dir]).first?.contentHash
    #expect(first != nil && first == second)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "LocalScannerTests/"`
Expected: error `cannot find 'LocalScanner' in scope`

- [ ] **Step 3: Implementar**

`Sources/Providers/FileTags.swift`:

```swift
import Foundation

public struct FileTags: Hashable, Sendable {
  public let title: String
  public let artist: String
  public let album: String?
  public let durationMs: Int
  public let codec: String
  public let bitDepth: Int
  public let sampleRateHz: Int
  public let bitrateKbps: Int

  public init(title: String, artist: String, album: String?, durationMs: Int,
              codec: String, bitDepth: Int, sampleRateHz: Int, bitrateKbps: Int) {
    self.title = title
    self.artist = artist
    self.album = album
    self.durationMs = durationMs
    self.codec = codec
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.bitrateKbps = bitrateKbps
  }
}

public protocol FileTagReader: Sendable {
  func read(_ url: URL) throws -> FileTags
}
```

`Sources/Providers/LocalScanner.swift`:

```swift
import Foundation
import CryptoKit
import Core

public struct ScannedFile: Hashable, Sendable {
  public let url: URL
  public let size: Int64
  public let contentHash: String
  public let modifiedAt: Date
  public let tags: FileTags
  /// `true` porque `AVFileTagReader` lee el ASBD real del archivo con
  /// `CMAudioFormatDescriptionGetStreamBasicDescription`, no la extensión.
  public let isMeasured: Bool = true

  public var tier: QualityTier {
    QualityTier(codec: QualityTier.Codec(rawValue: tags.codec) ?? .aac,
                bitDepth: tags.bitDepth,
                sampleRateHz: tags.sampleRateHz,
                bitrateKbps: tags.bitrateKbps)
  }
}

public struct LocalScanner: Sendable {
  public static let extensions: Set<String> =
    ["flac", "alac", "m4a", "wav", "aiff", "aif", "mp3"]

  private let reader: any FileTagReader
  public init(reader: any FileTagReader) { self.reader = reader }

  public func scan(_ roots: [URL]) throws -> [ScannedFile] {
    var found: [ScannedFile] = []
    let fm = FileManager.default

    for root in roots {
      guard let enumerator = fm.enumerator(at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
      else { continue }
      for case let url as URL in enumerator {
        guard Self.extensions.contains(url.pathExtension.lowercased()) else { continue }
        let values = try url.resourceValues(forKeys: [.fileSizeKey,
                                                      .contentModificationDateKey,
                                                      .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize else { continue }
        let tags = try reader.read(url)
        found.append(ScannedFile(url: url, size: Int64(size),
                                 contentHash: try contentHash(url: url, size: Int64(size)),
                                 modifiedAt: values.contentModificationDate ?? .distantPast,
                                 tags: tags))
      }
    }
    return Self.deduplicate(found)
  }

  /// SHA-256 de los primeros 1 MiB + el tamaño. Barato y suficiente para
  /// detectar el mismo archivo copiado en dos carpetas.
  func contentHash(url: URL, size: Int64) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let head = try handle.read(upToCount: 1 << 20) ?? Data()
    var hasher = SHA256()
    hasher.update(data: head)
    hasher.update(data: withUnsafeBytes(of: size.bigEndian) { Data($0) })
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  /// Mismo contenido → se queda el de mayor tier; empate → ruta alfabética.
  static func deduplicate(_ files: [ScannedFile]) -> [ScannedFile] {
    var best: [String: ScannedFile] = [:]
    for file in files {
      guard let current = best[file.contentHash] else { best[file.contentHash] = file; continue }
      if file.tier > current.tier
          || (file.tier == current.tier && file.url.path < current.url.path) {
        best[file.contentHash] = file
      }
    }
    return best.values.sorted { $0.url.path < $1.url.path }
  }
}
```

Borrar el placeholder y su test, ya reemplazados:

```bash
rm Packages/BlobMusicKit/Sources/Providers/Placeholder.swift \
   Packages/BlobMusicKit/Tests/ProvidersTests/ProvidersTests.swift
```

`Sources/Providers/AVFileTagReader.swift`:

```swift
import Foundation
import AVFoundation
import CoreMedia

public struct AVFileTagReader: FileTagReader {
  public init() {}

  public func read(_ url: URL) throws -> FileTags {
    let asset = AVURLAsset(url: url)
    let audio = asset.tracks(withMediaType: .audio).first

    var asbd: AudioStreamBasicDescription?
    if let raw = audio?.formatDescriptions.first {
      // Swift 6 marca como error el downcast condicional a un tipo CoreFoundation
      // que siempre tiene éxito; el cast forzado es el idiom aquí.
      let description = raw as! CMAudioFormatDescription
      if let pointer = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
        asbd = pointer.pointee
      }
    }

    let metadata = asset.commonMetadata
    func value(_ key: AVMetadataKey) -> String? {
      AVMetadataItem.metadataItems(from: metadata, withKey: key, keySpace: .common)
        .first?.stringValue
    }

    let seconds = CMTimeGetSeconds(asset.duration)
    let codec = Self.codecName(asbd?.mFormatID, fallback: url.pathExtension.lowercased())
    let lossy = !["flac", "alac", "wav", "aiff"].contains(codec)

    return FileTags(
      title: value(.commonKeyTitle) ?? url.deletingPathExtension().lastPathComponent,
      artist: value(.commonKeyArtist) ?? "Unknown",
      album: value(.commonKeyAlbumName),
      durationMs: seconds.isFinite ? Int(seconds * 1000) : 0,
      codec: codec,
      bitDepth: lossy ? 0 : Int(asbd?.mBitsPerChannel ?? 16),
      sampleRateHz: Int(asbd?.mSampleRate ?? 44_100),
      bitrateKbps: lossy ? Int((audio?.estimatedDataRate ?? 0) / 1000) : 0)
  }

  static func codecName(_ formatID: AudioFormatID?, fallback: String) -> String {
    switch formatID {
    case kAudioFormatFLAC?: return "flac"
    case kAudioFormatAppleLossless?: return "alac"
    case kAudioFormatLinearPCM?: return fallback == "aif" || fallback == "aiff" ? "aiff" : "wav"
    case kAudioFormatMPEG4AAC?, kAudioFormatMPEGLayer3?: return "aac"
    default: return fallback
    }
  }
}
```

`bitDepth` y `sampleRateHz` salen del ASBD real, no de la extensión: un WAV 16/44 no puede declararse 24/96. `tracks(withMediaType:)` y `duration` están deprecados desde macOS 13 pero siguen funcionando en macOS 14+ y evitan volver `async` todo el escaneo; se migran a `loadTracks`/`load(.duration)` cuando el scanner pase a asíncrono (M4).

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "LocalScannerTests/"`
Expected: `✔ Test run with 4 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(providers): local scanner with content-hash dedupe"
```

---

## Chunk 8: Gate M1

### Task 8: CLI de humo

**Files:**
- Modify: `Packages/BlobMusicKit/Sources/CLI/main.swift`
- Create: `Packages/BlobMusicKit/Sources/CLI/Report.swift`

- [ ] **Step 1: Implementar el CLI**

`Sources/CLI/main.swift`:

```swift
import Foundation
import Core
import Providers

let args = CommandLine.arguments.dropFirst()
guard let raw = args.first else {
  print("uso: blobmusic-cli <carpeta>")
  exit(64)
}

let root = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
let scanned = try LocalScanner(reader: AVFileTagReader()).scan([root])
let tracks = LibraryAssembler.assemble(scanned)
print(Report.render(tracks, fileCount: scanned.count))
```

`Sources/CLI/Report.swift`:

```swift
import Foundation
import Core
import Providers

public struct AssembledTrack {
  public let identity: TrackIdentity
  public let sources: [Source]
}

public enum LibraryAssembler {
  public static func assemble(_ files: [ScannedFile]) -> [AssembledTrack] {
    var identities: [TrackIdentity] = []
    var hashToIdentity: [String: UUID] = [:]
    var sourcesByHash: [String: [Source]] = [:]

    for file in files {
      let candidate = TrackCandidate(title: file.tags.title, artist: file.tags.artist,
                                     durationMs: file.tags.durationMs)
      if hashToIdentity[file.contentHash] == nil {
        switch IdentityResolver.decide(candidate, among: identities) {
        case .same(let hit):
          hashToIdentity[file.contentHash] = hit.id
        case .propose(_, _), .new:
          let fresh = TrackIdentity(id: UUID(), title: file.tags.title,
                                    baseTitle: candidate.parsed.baseTitle,
                                    edition: candidate.parsed.edition,
                                    artistCredit: file.tags.artist,
                                    artistKey: candidate.artistKey,
                                    durationMs: file.tags.durationMs,
                                    isrc: nil, mbid: nil, confidence: 0.5)
          identities.append(fresh)
          hashToIdentity[file.contentHash] = fresh.id
        }
      }
      sourcesByHash[file.contentHash, default: []].append(
        Source(providerId: "local", providerRef: file.url.path, tier: file.tier,
               method: .localFile, health: .ok, isMeasured: file.isMeasured,
               lastVerifiedAt: file.modifiedAt))
    }

    return identities.map { identity in
      let sources = hashToIdentity.filter { $0.value == identity.id }
        .flatMap { sourcesByHash[$0.key] ?? [] }
      return AssembledTrack(identity: identity, sources: sources)
    }
  }
}

public enum Report {
  public static func render(_ tracks: [AssembledTrack], fileCount: Int) -> String {
    var lines: [String] = []
    lines.append("archivos: \(fileCount) · identidades: \(tracks.count)")
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: .bitPerfect, isOffline: false)

    for track in tracks {
      lines.append("\(track.identity.title) — \(track.identity.artistCredit)")
      let candidates = Resolver.resolve(identityId: track.identity.id, sources: track.sources,
                                        ladder: .standard, overrides: [], env: env)
      if candidates.isEmpty {
        lines.append("   (sin fuentes disponibles)")
      }
      for candidate in candidates {
        let flags = [candidate.source.tier.label,
                     candidate.isBitPerfect ? "bit-perfect" : "conversión",
                     candidate.source.isMeasured ? "medido" : "declarado"]
        lines.append("   \(flags.joined(separator: " · "))")
        lines.append("   \(candidate.source.providerRef)")
      }
    }
    return lines.joined(separator: "\n")
  }
}
```

- [ ] **Step 2: Smoke real con una carpeta**

```bash
mkdir -p /tmp/blobmusic-smoke && cp "$(find ~/Music -name '*.flac' | head -1)" /tmp/blobmusic-smoke/ 2>/dev/null || echo "sin FLAC en ~/Music"
swift run --package-path Packages/BlobMusicKit blobmusic-cli /tmp/blobmusic-smoke
```

Expected: imprime `archivos: 1 · identidades: 1` y, por cada pista, su `label`, `bit-perfect` y la ruta. Si no hay FLAC, crear uno:

```bash
ffmpeg -f lavfi -i "sine=frequency=440:duration=3" -c:a flac /tmp/blobmusic-smoke/test.flac
```

- [ ] **Step 3: Gate completo**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: **28 funciones** de test en verde, 6 suites:
`Version` 1, `Quality` 4, `EditionParser` 3 (10 casos), `IdentityResolver` 6, `Resolver` 10, `LocalScanner` 4.

Sin Xcode no hay SwiftData: el target `Store`, el Task 6 y la suite `Mapper` no existen en esta fase. La suite `Providers` del andamiaje se borra en Task 7 junto con su placeholder, así que no aparece aquí.

Si una suite no aparece, el target o el filtro están mal declarados: revisa el conteo por suite, no "ajustes" el test.

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat(cli): scan report as M1 smoke gate"
```

---

## Siguiente plan

M2 (`Transport`, `EngineOutput`, `HALOutput`, `PlaybackController`, UI SwiftUI) toca otro subsistema y depende de Xcode para compilar: va en `docs/superpowers/plans/2026-11-30-blob-music-02-playback-ui.md`, con las interfaces de este plan como contrato (`Candidate`, `TransportCapabilities`, `Resolver.resolve`, `ScannedFile.tier`).

MusicBrainz (enriquecimiento con ISRC/MBID, rate limit 1 req/s, cache 30 días) es M1.5 con su propio plan: no bloquea la identidad local de este plan.
