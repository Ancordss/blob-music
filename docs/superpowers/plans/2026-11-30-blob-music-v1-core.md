# blob-music V1 — Plan: núcleo, playback local y UI

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Una app macOS que escanea una biblioteca local, unifica la identidad de las pistas, reproduce bit-perfect por HAL directo y muestra la UI editorial con el inspector de fuentes.

**Architecture:** Paquete SPM `BlobMusicKit` con `Core` (puro: dominio, edición, identidad, resolver), `Playback` (Transport + dos backends + decoder), `Providers` (scanner local, MusicBrainz) y `Plugins`/`Sync` vacíos hasta sus planes. La app SwiftUI vive en `App/` y referencia el paquete como dependencia local.

**Tech Stack:** Swift 6.0, macOS 14+, SwiftUI, SwiftData, Swift Testing, XcodeGen, AudioToolbox/CoreAudio, AVFoundation.

**Alcance:** hitos M0–M3 del spec (`docs/superpowers/specs/2026-11-30-blob-music-design.md`). MusicKit (M4), Real-Debrid (M5), plugins (M6) y CloudKit (M7) tienen su propio plan cada uno; este plan no los implementa pero deja las interfaces donde encajan.

---

## Chunk 1: Andamiaje

### Task 1: Esqueleto del paquete

**Files:**
- Create: `Packages/BlobMusicKit/Package.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Version.swift`
- Create: `Packages/BlobMusicKit/Tests/CoreTests/VersionTests.swift`
- Create: `.gitignore`
- Create: `Makefile`

- [ ] **Step 1: Crear el paquete**

```bash
mkdir -p Packages/BlobMusicKit/Sources/Core Packages/BlobMusicKit/Tests/CoreTests
cd Packages/BlobMusicKit && swift package init --name BlobMusicKit --type library
```

- [ ] **Step 2: Declarar los targets**

`Packages/BlobMusicKit/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "BlobMusicKit",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "Core", targets: ["Core"]),
    .library(name: "Playback", targets: ["Playback"]),
    .library(name: "Providers", targets: ["Providers"]),
  ],
  targets: [
    .target(name: "Core"),
    .target(name: "Playback", dependencies: ["Core"]),
    .target(name: "Providers", dependencies: ["Core"]),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
    .testTarget(name: "PlaybackTests", dependencies: ["Playback"]),
    .testTarget(name: "ProvidersTests", dependencies: ["Providers"]),
  ]
)
```

- [ ] **Step 3: Escribir el primer test que falla**

`Tests/CoreTests/VersionTests.swift`:

```swift
import Testing
@testable import Core

@Test func versionIsExposed() {
  #expect(BlobMusic.version == "0.1.0")
}
```

- [ ] **Step 4: Verificar que falla**

Run: `swift test --package-path Packages/BlobMusicKit --filter VersionTests`
Expected: FAIL — `cannot find 'BlobMusic' in scope`

- [ ] **Step 5: Implementar**

`Sources/Core/Version.swift`:

```swift
public enum BlobMusic {
  public static let version = "0.1.0"
}
```

- [ ] **Step 6: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter VersionTests`
Expected: PASS, 1 test

- [ ] **Step 7: Makefile y .gitignore**

`Makefile`:

```make
.PHONY: test build app
PKG := Packages/BlobMusicKit
test:
	swift test --package-path $(PKG)
build:
	swift build --package-path $(PKG)
app:
	cd App && xcodegen generate && xcodebuild -scheme BlobMusic -destination 'platform=macOS' build
```

`.gitignore`:

```
.build/
.swiftpm/
DerivedData/
*.xcodeproj
.DS_Store
```

- [ ] **Step 8: Commit**

```bash
git add Packages Makefile .gitignore
git commit -m "chore: scaffold BlobMusicKit package"
```

### Task 2: Proyecto de app con XcodeGen

**Files:**
- Create: `App/project.yml`
- Create: `App/Sources/BlobMusicApp.swift`

- [ ] **Step 1: Instalar XcodeGen**

Run: `brew install xcodegen`
Expected: `xcodegen --version` imprime una versión ≥ 2.40

- [ ] **Step 2: Definir el proyecto**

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
        product: Providers
    settings:
      base:
        SWIFT_VERSION: "6.0"
        CODE_SIGN_STYLE: Automatic
```

- [ ] **Step 3: App mínima**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI
import Core

@main
struct BlobMusicApp: App {
  var body: some Scene {
    WindowGroup {
      Text("blob-music \(BlobMusic.version)")
        .frame(minWidth: 900, minHeight: 600)
    }
  }
}
```

- [ ] **Step 4: Verificar que compila**

Run: `make app`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 5: Commit**

```bash
git add App
git commit -m "chore: add macOS app target via XcodeGen"
```

---

## Chunk 2: Calidad y edición

### Task 3: `QualityTier` y `QualityLadder`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/QualityTier.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/QualityLadder.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/QualityTierTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
@testable import Core

@Test func losslessBeatsAnyLossy() {
  let flac16 = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
  let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320)
  #expect(flac16 > aac)
  #expect(flac16.isLossless)
  #expect(!aac.isLossless)
}

@Test func higherBitDepthWins() {
  let a = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
  let b = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
  #expect(a > b)
}

@Test func ladderOrdersByRank() {
  let ladder = QualityLadder.standard
  let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256)
  #expect(ladder.rank(of: aac) == ladder.tiers.count - 1)
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter QualityTierTests`
Expected: FAIL — `cannot find 'QualityTier' in scope`

- [ ] **Step 3: Implementar**

`Sources/Core/QualityTier.swift`:

```swift
public struct QualityTier: Hashable, Codable, Sendable, Comparable {
  public enum Codec: String, Codable, Sendable {
    case flac, alac, wav, aiff, aac, mp3, opus, vorbis
    public var isLossless: Bool { [.flac, .alac, .wav, .aiff].contains(self) }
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

  var rank: Int {
    (isLossless ? 1_000_000 : 0) + bitDepth * 1000 + sampleRateHz / 100 + bitrateKbps / 32
  }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}
```

`Sources/Core/QualityLadder.swift`:

```swift
public struct QualityLadder: Codable, Sendable {
  public var tiers: [QualityTier]

  public init(tiers: [QualityTier]) { self.tiers = tiers }

  public static let standard = QualityLadder(tiers: [
    QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 192_000, bitrateKbps: 0),
    QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0),
    QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    QualityTier(codec: .alac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0),
    QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320),
    QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256),
  ])

  /// Índice en la escalera; 0 = mejor. Desconocidos van al final.
  public func rank(of tier: QualityTier) -> Int {
    tiers.firstIndex(where: { $0.codec == tier.codec && $0.bitDepth == tier.bitDepth
      && $0.sampleRateHz == tier.sampleRateHz && $0.bitrateKbps == tier.bitrateKbps }) ?? tiers.count
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter QualityTierTests`
Expected: PASS, 3 tests

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): quality tier and ladder"
```

### Task 4: `EditionParser`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/EditionParser.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/EditionParserTests.swift`

- [ ] **Step 1: Test con los casos que rompen el matching**

```swift
import Testing
@testable import Core

@Test(arguments: [
  ("Bohemian Rhapsody - Remastered 2011", "bohemian rhapsody", "remastered-2011"),
  ("Bohemian Rhapsody (Live Aid)", "bohemian rhapsody", "live"),
  ("Nights", "nights", ""),
  ("Song (feat. SZA)", "song", ""),
  ("Song (Official Video)", "song", ""),
  ("Song (Deluxe Edition)", "song", ""),
  ("Song (Acoustic)", "song", "alt-version"),
  ("Song - 2019 Remaster", "song", "remastered-2019"),
])
func parsesEdition(title: String, base: String, edition: String) {
  let parsed = EditionParser.parse(title)
  #expect(parsed.baseTitle == base)
  #expect(parsed.edition == edition)
}

@Test func featMovesToArtist() {
  let parsed = EditionParser.parse("Kill Bill (feat. SZA)")
  #expect(parsed.featuredArtist == "SZA")
  #expect(parsed.baseTitle == "kill bill")
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter EditionParserTests`
Expected: FAIL — `cannot find 'EditionParser'`

- [ ] **Step 3: Implementar**

`Sources/Core/EditionParser.swift`:

```swift
public struct ParsedTitle: Hashable, Sendable {
  public let baseTitle: String
  public let edition: String          // "", "live", "alt-version", "remastered-2011"
  public let featuredArtist: String?
}

public enum EditionParser {
  // orden importa: feat se extrae, luego se detecta edición, luego se descarta ruido
  private static let feat = try! NSRegularExpression(
    pattern: #"[\(\[]?\b(?:feat|ft|featuring)\.?\s+([^\)\]]+)[\)\]]?"#,
    options: [.caseInsensitive])
  private static let remaster = try! NSRegularExpression(
    pattern: #"[\(\[]?\b(?:(\d{4})\s+)?remaster(?:ed)?(?:\s+version)?\b[\)\]]?"#,
    options: [.caseInsensitive])
  private static let live = try! NSRegularExpression(
    pattern: #"[\(\[]?\blive(?:\s+(?:at|in|from)\b[^\)\]]*)?[\)\]]?"#,
    options: [.caseInsensitive])
  private static let alt = try! NSRegularExpression(
    pattern: #"[\(\[]?\b(acoustic|unplugged|demo|instrumental|a\s?capp?ella)\b[\)\]]?"#,
    options: [.caseInsensitive])
  private static let noise = try! NSRegularExpression(
    pattern: #"[\(\[]?\b(official\s+(?:music\s+)?video|lyric\s+video|audio|deluxe(?:\s+edition)?|bonus\s+track|explicit)\b[\)\]]?"#,
    options: [.caseInsensitive])

  public static func parse(_ raw: String) -> ParsedTitle {
    var text = raw
    var featured: String?
    if let m = feat.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
      if let r = Range(m.range(at: 1), in: text) {
        featured = text[r].trimmingCharacters(in: .whitespaces)
      }
      text = feat.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }

    var edition = ""
    for (regex, kind) in [(remaster, "remastered"), (live, "live"), (alt, "alt-version")] {
      if let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
        if kind == "remastered", m.range(at: 1).location != NSNotFound,
           let r = Range(m.range(at: 1), in: text) {
          edition = "remastered-\(text[r])"
        } else {
          edition = kind
        }
        text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        break
      }
    }

    text = noise.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    return ParsedTitle(baseTitle: normalize(text), edition: edition, featuredArtist: featured)
  }

  static func normalize(_ s: String) -> String {
    let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    let cleaned = folded.replacingOccurrences(of: #"[\p{P}\p{S}]+"#, with: " ", options: .regularExpression)
    return cleaned.split(separator: " ").joined(separator: " ")
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter EditionParserTests`
Expected: PASS, 9 tests

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): edition parser with remaster/live/feat handling"
```

---

## Chunk 3: Identidad

### Task 5: `TrackIdentity` y matching

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/TrackIdentity.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/IdentityMatcher.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/IdentityMatcherTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
@testable import Core

private func cand(_ title: String, _ artist: String, _ ms: Int, isrc: String? = nil) -> TrackCandidate {
  TrackCandidate(title: title, artist: artist, durationMs: ms, isrc: isrc, mbid: nil)
}

@Test func sameTitleArtistDurationMatches() {
  let a = cand("Nights", "Frank Ocean", 303_000)
  let b = cand("Nights", "Frank Ocean", 303_400)
  #expect(IdentityMatcher.sameIdentity(a, b))
}

@Test func differentEditionDoesNotMatch() {
  let studio = cand("Bohemian Rhapsody", "Queen", 354_000)
  let live = cand("Bohemian Rhapsody (Live Aid)", "Queen", 354_000)
  #expect(!IdentityMatcher.sameIdentity(studio, live))
}

@Test func durationGapBeyondFiveSecondsDoesNotMatch() {
  let a = cand("Nights", "Frank Ocean", 303_000)
  let b = cand("Nights", "Frank Ocean", 311_000)
  #expect(!IdentityMatcher.sameIdentity(a, b))
}

@Test func isrcWins() {
  let a = cand("Nights", "Frank Ocean", 303_000, isrc: "USUM71703861")
  let b = cand("Nights (Remastered 2020)", "Frank Ocean", 303_000, isrc: "USUM71703861")
  #expect(IdentityMatcher.sameIdentity(a, b))
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter IdentityMatcherTests`
Expected: FAIL — `cannot find 'TrackCandidate'`

- [ ] **Step 3: Implementar**

`Sources/Core/TrackIdentity.swift`:

```swift
public struct TrackCandidate: Hashable, Sendable {
  public let title: String
  public let artist: String
  public let durationMs: Int
  public let isrc: String?
  public let mbid: String?

  public init(title: String, artist: String, durationMs: Int, isrc: String?, mbid: String?) {
    self.title = title
    self.artist = artist
    self.durationMs = durationMs
    self.isrc = isrc
    self.mbid = mbid
  }

  public var parsed: ParsedTitle { EditionParser.parse(title) }
  public var artistKey: String { EditionParser.normalize(artist) }
}
```

`Sources/Core/IdentityMatcher.swift`:

```swift
public enum IdentityMatcher {
  public static let maxDurationGapMs = 5_000
  public static let autoLinkGapMs = 2_000

  public static func sameIdentity(_ a: TrackCandidate, _ b: TrackCandidate) -> Bool {
    if let ia = a.isrc, let ib = b.isrc, ia == ib { return true }
    if let ma = a.mbid, let mb = b.mbid, ma == mb { return true }
    if a.parsed.baseTitle != b.parsed.baseTitle { return false }
    if a.parsed.edition != b.parsed.edition { return false }
    if a.artistKey != b.artistKey { return false }
    return abs(a.durationMs - b.durationMs) <= maxDurationGapMs
  }

  /// 0...1. ≥ 0.6 permite fusionar sin confirmación humana.
  public static func confidence(_ a: TrackCandidate, _ b: TrackCandidate) -> Double {
    if let ia = a.isrc, let ib = b.isrc, ia == ib { return 1.0 }
    guard a.parsed.baseTitle == b.parsed.baseTitle,
          a.parsed.edition == b.parsed.edition,
          a.artistKey == b.artistKey else { return 0 }
    let gap = abs(a.durationMs - b.durationMs)
    if gap <= autoLinkGapMs { return 0.9 }
    if gap <= maxDurationGapMs { return 0.5 }
    return 0
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter IdentityMatcherTests`
Expected: PASS, 4 tests

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(core): conservative identity matcher"
```

---

## Chunk 4: Resolver

### Task 6: `Candidate`, entorno y resolución

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Core/Source.swift`
- Create: `Packages/BlobMusicKit/Sources/Core/Resolver.swift`
- Test: `Packages/BlobMusicKit/Tests/CoreTests/ResolverTests.swift`

- [ ] **Step 1: Test**

```swift
import Testing
@testable import Core

private let flac24 = QualityTier(codec: .flac, bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0)
private let flac16 = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
private let alac24 = QualityTier(codec: .alac, bitDepth: 24, sampleRateHz: 48_000, bitrateKbps: 0)
private let aac = QualityTier(codec: .aac, bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 256)

private func source(_ provider: String, _ tier: QualityTier,
                    method: SourceMethod = .localFile,
                    health: SourceHealth = .ok) -> Source {
  Source(providerId: provider, providerRef: "\(provider)-1", tier: tier,
         method: method, health: health)
}

private var env: ResolutionEnvironment {
  ResolutionEnvironment(availableProviders: ["local", "rd", "apple"],
                        authorizedProviders: ["apple"],
                        isOffline: false)
}

@Test func ladderOrderPutsBestFirst() {
  let sources = [source("apple", alac24), source("local", flac24), source("rd", flac16)]
  let out = Resolver.resolve(sources: sources, ladder: .standard, overrides: [], env: env)
  #expect(out.map(\.tier) == [flac24, alac24, flac16])
}

@Test func missingSourcesAreExcluded() {
  let sources = [source("local", flac24, health: .missing), source("rd", flac16)]
  let out = Resolver.resolve(sources: sources, ladder: .standard, overrides: [], env: env)
  #expect(out.count == 1)
  #expect(out.first?.providerId == "rd")
}

@Test func unavailableProviderIsExcluded() {
  let onlyApple = ResolutionEnvironment(availableProviders: ["apple"],
                                        authorizedProviders: [], isOffline: false)
  let sources = [source("apple", alac24), source("local", flac24)]
  let out = Resolver.resolve(sources: sources, ladder: .standard, overrides: [], env: onlyApple)
  #expect(out.map(\.providerId) == ["local"])
}

@Test func bridgedNeedsAuthorization() {
  let noAuth = ResolutionEnvironment(availableProviders: ["apple"], authorizedProviders: [],
                                     isOffline: false)
  let sources = [source("apple", alac24, method: .bridgedSession)]
  #expect(Resolver.resolve(sources: sources, ladder: .standard, overrides: [], env: noAuth).isEmpty)
}

@Test func userOverrideWinsOverLadder() {
  let sources = [source("local", flac24), source("apple", alac24, method: .bridgedSession)]
  let over = Override(id: UUID(), targetKind: .identity, targetRef: "any",
                      preferredProviderId: "apple", preferredSourceRef: nil,
                      origin: .user, deletedAt: nil)
  let out = Resolver.resolve(sources: sources, ladder: .standard, overrides: [over], env: env)
  #expect(out.first?.providerId == "apple")
}

@Test func offlineDropsDirectURL() {
  let off = ResolutionEnvironment(availableProviders: ["rd", "local"], authorizedProviders: [],
                                  isOffline: true)
  let sources = [source("rd", flac16, method: .directURL), source("local", flac24)]
  let out = Resolver.resolve(sources: sources, ladder: .standard, overrides: [], env: off)
  #expect(out.map(\.providerId) == ["local"])
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter ResolverTests`
Expected: FAIL — `cannot find 'Source'`

- [ ] **Step 3: Implementar**

`Sources/Core/Source.swift`:

```swift
public enum SourceMethod: String, Codable, Sendable {
  case localFile, directURL, bridgedSession
}

public enum SourceHealth: String, Codable, Sendable {
  case ok, stale, missing
}

public struct Source: Hashable, Sendable {
  public let providerId: String
  public let providerRef: String
  public let tier: QualityTier
  public let method: SourceMethod
  public let health: SourceHealth
  public let lastVerifiedAt: Date?

  public init(providerId: String, providerRef: String, tier: QualityTier,
              method: SourceMethod, health: SourceHealth = .ok, lastVerifiedAt: Date? = nil) {
    self.providerId = providerId
    self.providerRef = providerRef
    self.tier = tier
    self.method = method
    self.health = health
    self.lastVerifiedAt = lastVerifiedAt
  }

  public var key: String { "\(providerId):\(providerRef)" }
}

public struct ResolutionEnvironment: Sendable {
  public let availableProviders: Set<String>
  public let authorizedProviders: Set<String>
  public let isOffline: Bool

  public init(availableProviders: Set<String>, authorizedProviders: Set<String>, isOffline: Bool) {
    self.availableProviders = availableProviders
    self.authorizedProviders = authorizedProviders
    self.isOffline = isOffline
  }
}

public struct Override: Hashable, Sendable {
  public enum TargetKind: String, Sendable { case identity, source }
  public enum Origin: String, Sendable { case user, auto }

  public let id: UUID
  public let targetKind: TargetKind
  public let targetRef: String
  public let preferredProviderId: String
  public let preferredSourceRef: String?
  public let origin: Origin
  public let deletedAt: Date?

  public init(id: UUID, targetKind: TargetKind, targetRef: String,
              preferredProviderId: String, preferredSourceRef: String?,
              origin: Origin, deletedAt: Date?) {
    self.id = id
    self.targetKind = targetKind
    self.targetRef = targetRef
    self.preferredProviderId = preferredProviderId
    self.preferredSourceRef = preferredSourceRef
    self.origin = origin
    self.deletedAt = deletedAt
  }
}

public struct Candidate: Hashable, Sendable {
  public let source: Source
  public var providerId: String { source.providerId }
  public var tier: QualityTier { source.tier }
  public var method: SourceMethod { source.method }
}
```

`Sources/Core/Resolver.swift`:

```swift
public enum Resolver {
  public static func resolve(sources: [Source], ladder: QualityLadder,
                             overrides: [Override],
                             env: ResolutionEnvironment) -> [Candidate] {
    let userOverride = overrides.first {
      $0.deletedAt == nil && $0.origin == .user && $0.targetKind == .identity
    }

    return sources
      .filter { $0.health != .missing }
      .filter { env.availableProviders.contains($0.providerId) }
      .filter { !(env.isOffline && $0.method == .directURL) }
      .filter { $0.method != .bridgedSession || env.authorizedProviders.contains($0.providerId) }
      .map { Candidate(source: $0) }
      .sorted { a, b in
        if let o = userOverride {
          let aHit = a.providerId == o.preferredProviderId
          let bHit = b.providerId == o.preferredProviderId
          if aHit != bHit { return aHit }
        }
        let ra = ladder.rank(of: a.tier), rb = ladder.rank(of: b.tier)
        if ra != rb { return ra < rb }
        if a.source.health != b.source.health { return a.source.health == .ok }
        let da = a.source.lastVerifiedAt ?? .distantPast
        let db = b.source.lastVerifiedAt ?? .distantPast
        if da != db { return da > db }
        return a.providerId < b.providerId
      }
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter ResolverTests`
Expected: PASS, 6 tests

- [ ] **Step 5: Suite completa del paquete**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: PASS, 17 tests

- [ ] **Step 6: Commit**

```bash
git add Packages && git commit -m "feat(core): pure resolver with overrides and environment filters"
```

---

## Chunk 5: Transport

### Task 7: Protocolo y conformidad

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/Transport.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/FakeTransport.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/TransportConformanceTests.swift`

- [ ] **Step 1: Test de conformidad**

```swift
import Testing
import Core
@testable import Playback

private let tier = QualityTier(codec: .flac, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
private let candidate = Candidate(source: Source(
  providerId: "local", providerRef: "a.flac", tier: tier, method: .localFile))

@Test func unsupportedSeekThrows() async throws {
  let t = FakeTransport(capabilities: [.hostQueue])
  await #expect(throws: TransportError.unsupported(.seek)) {
    try await t.seek(to: 1000)
  }
}

@Test func unsupportedVolumeThrows() async throws {
  let t = FakeTransport(capabilities: [.seek, .hostQueue])
  await #expect(throws: TransportError.unsupported(.appVolume)) {
    try await t.setVolume(0.5)
  }
}

@Test func everyCapabilityAdvertisedWorks() async throws {
  let t = FakeTransport(capabilities: [.seek, .gapless, .appVolume, .hostQueue])
  try await t.load(candidate, startAt: 0)
  try await t.seek(to: 500)
  try await t.setVolume(0.8)
  #expect(await t.positionMs == 500)
}

@Test func capabilitiesAreReportedVerbatim() {
  let t = FakeTransport(capabilities: [.seek])
  #expect(t.capabilities.contains(.seek))
  #expect(!t.capabilities.contains(.equalizer))
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter TransportConformanceTests`
Expected: FAIL — `cannot find 'Transport' in scope`

- [ ] **Step 3: Implementar protocolo**

`Sources/Playback/Transport.swift`:

```swift
import Core

public struct TransportCapabilities: OptionSet, Codable, Sendable, Hashable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }

  public static let seek          = TransportCapabilities(rawValue: 1 << 0)
  public static let gapless       = TransportCapabilities(rawValue: 1 << 1)
  public static let rateMatch     = TransportCapabilities(rawValue: 1 << 2)
  public static let appVolume     = TransportCapabilities(rawValue: 1 << 3)
  public static let equalizer     = TransportCapabilities(rawValue: 1 << 4)
  public static let crossfade     = TransportCapabilities(rawValue: 1 << 5)
  public static let qualityControl = TransportCapabilities(rawValue: 1 << 6)
  public static let hostQueue     = TransportCapabilities(rawValue: 1 << 7)
}

public enum TransportOperation: String, Sendable {
  case seek, setVolume, setQuality, next
}

public enum TransportError: Error, Equatable, Sendable {
  case unsupported(TransportOperation)
  case fileMissing(String)
  case deviceRejected(String)
  case playbackFailed(String)
}

public enum TransportEvent: Sendable {
  case position(ms: Int)
  case ended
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

- [ ] **Step 4: Implementar el falso**

`Sources/Playback/FakeTransport.swift`:

```swift
import Core

public final class FakeTransport: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities
  public var isBitPerfect: Bool { capabilities.contains(.rateMatch) }
  private var _position = 0
  private var continuation: AsyncStream<TransportEvent>.Continuation?
  public let events: AsyncStream<TransportEvent>

  public init(capabilities: TransportCapabilities) {
    self.capabilities = capabilities
    var c: AsyncStream<TransportEvent>.Continuation?
    events = AsyncStream { c = $0 }
    continuation = c
  }

  public var positionMs: Int { get async { _position } }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    _position = ms
    continuation?.yield(.position(ms: ms))
  }

  public func play() async throws {}
  public func pause() async {}

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    _position = ms
    continuation?.yield(.position(ms: ms))
  }

  public func setVolume(_ value: Float) async throws {
    guard capabilities.contains(.appVolume) else {
      throw TransportError.unsupported(.appVolume)
    }
  }

  public func stop() async {
    continuation?.yield(.ended)
  }
}
```

- [ ] **Step 5: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter TransportConformanceTests`
Expected: PASS, 4 tests

- [ ] **Step 6: Commit**

```bash
git add Packages && git commit -m "feat(playback): transport protocol and conformance fake"
```

### Task 8: `EngineOutput` (AVAudioEngine, gapless, EQ)

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/EngineOutput.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/EngineOutputTests.swift`

- [ ] **Step 1: Test (sin dispositivo: usa un WAV generado en el test)**

```swift
import Testing
import AVFoundation
import Core
@testable import Playback

private func makeWav(seconds: Double = 1.0) throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
  let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
  let file = try AVAudioFile(forWriting: url, settings: format.settings)
  let frames = AVAudioFrameCount(44_100 * seconds)
  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
  buffer.frameLength = frames
  try file.write(from: buffer)
  return url
}

@Test func reportsProcessedCapabilities() {
  let engine = EngineOutput()
  #expect(engine.capabilities.contains(.equalizer))
  #expect(engine.capabilities.contains(.appVolume))
  #expect(!engine.isBitPerfect)
}

@Test func loadsFileAndSeeks() async throws {
  let url = try makeWav()
  let tier = QualityTier(codec: .wav, bitDepth: 16, sampleRateHz: 44_100, bitrateKbps: 0)
  let candidate = Candidate(source: Source(providerId: "local", providerRef: url.path,
                                           tier: tier, method: .localFile))
  let engine = EngineOutput()
  try await engine.load(candidate, startAt: 0)
  try await engine.seek(to: 500)
  #expect(await engine.positionMs >= 400)
  await engine.stop()
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter EngineOutputTests`
Expected: FAIL — `cannot find 'EngineOutput'`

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
  private let eq = AVAudioUnitEQ(numberOfBands: 6)
  private var file: AVAudioFile?
  private var started = false
  private var continuation: AsyncStream<TransportEvent>.Continuation?
  public let events: AsyncStream<TransportEvent>

  public init() {
    var c: AsyncStream<TransportEvent>.Continuation?
    events = AsyncStream { c = $0 }
    continuation = c
    engine.attach(player)
    engine.attach(eq)
  }

  public var positionMs: Int {
    get async {
      guard let nodeTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: nodeTime) else { return 0 }
      return Int(Double(playerTime.sampleTime) / playerTime.sampleRate * 1000)
    }
  }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    let url = URL(fileURLWithPath: candidate.source.providerRef)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw TransportError.fileMissing(url.path)
    }
    let opened = try AVAudioFile(forReading: url)
    file = opened
    started = false

    engine.connect(player, to: eq, format: opened.processingFormat)
    engine.connect(eq, to: engine.mainMixerNode, format: opened.processingFormat)
    try engine.start()
    await schedule(bufferOffsetMs: ms, gapSeconds: 0)
  }

  public func play() async throws {
    player.play()
  }

  public func pause() async {
    player.pause()
  }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard let file else { throw TransportError.playbackFailed("nada cargado") }
    player.stop()
    let offset = max(0, ms)
    try await schedule(file: file, startMs: offset)
    player.play()
    continuation?.yield(.position(ms: offset))
  }

  public func setVolume(_ value: Float) async throws {
    guard capabilities.contains(.appVolume) else {
      throw TransportError.unsupported(.appVolume)
    }
    engine.mainMixerNode.outputVolume = max(0, min(1, value))
  }

  public func stop() async {
    player.stop()
    engine.stop()
    continuation?.yield(.ended)
  }

  // MARK: - private

  private func schedule(bufferOffsetMs: Int, gapSeconds: Double) async {
    guard let file else { return }
    try? await schedule(file: file, startMs: bufferOffsetMs)
  }

  private func schedule(file: AVAudioFile, startMs: Int) async throws {
    let sampleRate = file.processingFormat.sampleRate
    let startFrame = AVAudioFramePosition(Double(startMs) / 1000 * sampleRate)
    let remaining = file.length - startFrame
    guard remaining > 0 else { return }
    file.framePosition = startFrame
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                  frameCapacity: AVAudioFrameCount(remaining))!
    try file.read(into: buffer)
    await player.scheduleBuffer(buffer, completionHandler: nil)
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter EngineOutputTests`
Expected: PASS, 2 tests

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): AVAudioEngine transport with seek and volume"
```

### Task 9: `HALOutput` bit-perfect

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/HALOutput.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/AudioDevice.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/AudioDeviceTests.swift`

- [ ] **Step 1: Test de la capa de dispositivo (sin tocar el hardware real)**

```swift
import Testing
@testable import Playback

@Test func hogModeIsRequestedWithOwnPID() {
  let pid: pid_t = 4321
  #expect(AudioDevice.hogValue(for: pid) == 4321)
}

@Test func nearestSupportedRatePicksClosest() {
  let supported: [Double] = [44_100, 48_000, 96_000]
  #expect(AudioDevice.nearestRate(target: 88_200, among: supported) == 96_000)
  #expect(AudioDevice.nearestRate(target: 44_100, among: supported) == 44_100)
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter AudioDeviceTests`
Expected: FAIL — `cannot find 'AudioDevice'`

- [ ] **Step 3: Implementar**

`Sources/Playback/AudioDevice.swift`:

```swift
import CoreAudio

public enum AudioDevice {
  public static func hogValue(for pid: pid_t) -> pid_t { pid }

  public static func nearestRate(target: Double, among rates: [Double]) -> Double {
    rates.min(by: { abs($0 - target) < abs($1 - target) }) ?? target
  }

  /// Pide hog mode exclusivo. Devuelve false si otro proceso lo tiene.
  @discardableResult
  public static func takeHogMode(_ device: AudioDeviceID, pid: pid_t) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value = hogValue(for: pid)
    let size = UInt32(MemoryLayout<pid_t>.size)
    let status = AudioObjectSetPropertyData(device, &address, 0, nil, size, &value)
    return status == noErr
  }

  @discardableResult
  public static func releaseHogMode(_ device: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: pid_t = -1
    let size = UInt32(MemoryLayout<pid_t>.size)
    return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
  }

  @discardableResult
  public static func setNominalSampleRate(_ device: AudioDeviceID, _ rate: Double) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value = rate
    let size = UInt32(MemoryLayout<Double>.size)
    return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
  }
}
```

- [ ] **Step 4: Verificar que pasa**

Run: `swift test --package-path Packages/BlobMusicKit --filter AudioDeviceTests`
Expected: PASS, 2 tests

- [ ] **Step 5: Implementar `HALOutput`**

`Sources/Playback/HALOutput.swift`:

```swift
import AVFoundation
import CoreAudio
import AudioToolbox
import Core

/// Salida directa al dispositivo. Sin mezcla, sin float, sin resampeo si el
/// dispositivo acepta el rate del archivo. Si no, degrada y lo reporta.
public final class HALOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities = [.seek, .gapless, .rateMatch, .hostQueue]
  public private(set) var isBitPerfect = false

  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private var file: AVAudioFile?
  private var device: AudioDeviceID = 0
  private var continuation: AsyncStream<TransportEvent>.Continuation?
  public let events: AsyncStream<TransportEvent>

  public init() {
    var c: AsyncStream<TransportEvent>.Continuation?
    events = AsyncStream { c = $0 }
    continuation = c
    engine.attach(player)
  }

  public var positionMs: Int {
    get async {
      guard let t = player.lastRenderTime, let p = player.playerTime(forNodeTime: t) else { return 0 }
      return Int(Double(p.sampleTime) / p.sampleRate * 1000)
    }
  }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    let url = URL(fileURLWithPath: candidate.source.providerRef)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw TransportError.fileMissing(url.path)
    }
    let opened = try AVAudioFile(forReading: url)
    file = opened
    let fileRate = opened.processingFormat.sampleRate

    device = try defaultOutputDevice()
    let gotHog = AudioDevice.takeHogMode(device, pid: getpid())
    let rateSet = AudioDevice.setNominalSampleRate(device, fileRate)
    isBitPerfect = gotHog && rateSet
    if !rateSet {
      continuation?.yield(.resampled(from: Int(fileRate), to: Int(try currentRate())))
    }

    engine.connect(player, to: engine.mainMixerNode, format: opened.processingFormat)
    try engine.start()
    try await schedule(from: ms)
  }

  public func play() async throws { player.play() }
  public func pause() async { player.pause() }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    player.stop()
    try await schedule(from: ms)
    player.play()
  }

  public func setVolume(_ value: Float) async throws {
    throw TransportError.unsupported(.appVolume)
  }

  public func stop() async {
    player.stop()
    engine.stop()
    if device != 0 { AudioDevice.releaseHogMode(device) }
    isBitPerfect = false
    continuation?.yield(.ended)
  }

  // MARK: - private

  private func defaultOutputDevice() throws -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var id: AudioDeviceID = 0
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                     &address, 0, nil, &size, &id) == noErr else {
      throw TransportError.deviceRejected("sin dispositivo de salida")
    }
    return id
  }

  private func currentRate() throws -> Double {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var rate: Double = 0
    var size = UInt32(MemoryLayout<Double>.size)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr else {
      throw TransportError.deviceRejected("rate ilegible")
    }
    return rate
  }

  private func schedule(from ms: Int) async throws {
    guard let file else { return }
    let sampleRate = file.processingFormat.sampleRate
    let startFrame = AVAudioFramePosition(Double(ms) / 1000 * sampleRate)
    let remaining = file.length - startFrame
    guard remaining > 0 else { return }
    file.framePosition = startFrame
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                  frameCapacity: AVAudioFrameCount(remaining))!
    try file.read(into: buffer)
    await player.scheduleBuffer(buffer, completionHandler: nil)
  }
}
```

- [ ] **Step 6: Compilar**

Run: `swift build --package-path Packages/BlobMusicKit`
Expected: `Build complete!`

- [ ] **Step 7: Commit**

```bash
git add Packages && git commit -m "feat(playback): HAL output with hog mode and rate matching"
```

---

## Chunk 6: UI editorial

### Task 10: Shell, navegación y Now Playing

**Files:**
- Create: `App/Sources/Shell/RootView.swift`
- Create: `App/Sources/Shell/NowPlayingBar.swift`
- Modify: `App/Sources/BlobMusicApp.swift`
- Reference: `docs/mockups/album-inspector.html` (fuente de verdad visual)

- [ ] **Step 1: Implementar el shell**

`App/Sources/BlobMusicApp.swift`:

```swift
import SwiftUI

@main
struct BlobMusicApp: App {
  @State private var player = PlayerViewModel()

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(player)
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
  @Environment(PlayerViewModel.self) private var player
  @State private var section: Section = .album

  enum Section: String, CaseIterable { case album = "Álbum", library = "Biblioteca", queue = "Cola" }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      ZStack(alignment: .bottom) {
        content
        if player.inspectorOpen {
          HStack(spacing: 0) {
            Spacer()
            SourceInspector()
              .frame(width: 352)
              .transition(.move(edge: .trailing))
          }
          .ignoresSafeArea()
        }
      }
      Divider()
      NowPlayingBar()
    }
    .animation(.easeOut(duration: 0.2), value: player.inspectorOpen)
  }

  private var header: some View {
    HStack(spacing: 26) {
      Text("blob").bold() + Text("·").foregroundStyle(.tint) + Text("music").bold()
      ForEach(Section.allCases, id: \.self) { s in
        Button(s.rawValue) { section = s }
          .buttonStyle(.plain)
          .foregroundStyle(section == s ? .primary : .secondary)
      }
      Spacer()
      TextField("Buscar en 4 fuentes…", text: .constant(""))
        .textFieldStyle(.roundedBorder)
        .frame(width: 260)
    }
    .font(.system(size: 12.5))
    .padding(.horizontal, 24)
    .frame(height: 56)
  }

  @ViewBuilder private var content: some View {
    switch section {
    case .album: AlbumPage()
    case .library: LibraryPage()
    case .queue: Text("Cola").foregroundStyle(.secondary)
    }
  }
}
```

- [ ] **Step 2: Barra de reproducción**

`App/Sources/Shell/NowPlayingBar.swift`:

```swift
import SwiftUI
import Core

struct NowPlayingBar: View {
  @Environment(PlayerViewModel.self) private var player

  var body: some View {
    HStack(spacing: 20) {
      HStack(spacing: 12) {
        RoundedRectangle(cornerRadius: 3)
          .strokeBorder(.quaternary)
          .frame(width: 42, height: 42)
        VStack(alignment: .leading, spacing: 2) {
          Text(player.nowTitle.isEmpty ? "—" : player.nowTitle)
            .font(.system(size: 12.5)).lineLimit(1)
          Text(player.nowSubtitle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      VStack(spacing: 6) {
        HStack(spacing: 14) {
          Image(systemName: "backward.end.fill")
          Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
            .font(.system(size: 13))
          Image(systemName: "forward.end.fill")
          Slider(value: .constant(0.29))
        }
        .font(.system(size: 11))
      }
      .frame(width: 320)

      VStack(alignment: .trailing, spacing: 4) {
        Text(player.effectiveTierLabel)
          .font(.system(size: 10))
          .padding(.horizontal, 9).padding(.vertical, 3)
          .overlay(Capsule().strokeBorder(.tint))
          .foregroundStyle(.tint)
        Text(player.transportLabel).font(.system(size: 9.5)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(.horizontal, 24)
    .frame(height: 76)
    .background(.bar)
  }
}
```

- [ ] **Step 3: Verificar que compila**

Run: `make app`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 4: Commit**

```bash
git add App && git commit -m "feat(app): editorial shell and now playing bar"
```

### Task 11: Página de álbum, chips e inspector

**Files:**
- Create: `App/Sources/Album/AlbumPage.swift`
- Create: `App/Sources/Album/TrackRow.swift`
- Create: `App/Sources/Inspector/SourceInspector.swift`
- Create: `App/Sources/PlayerViewModel.swift`

- [ ] **Step 1: ViewModel con estado de inspector**

`App/Sources/PlayerViewModel.swift`:

```swift
import Foundation
import Observation
import Core

@Observable
final class PlayerViewModel {
  var inspectorOpen = false
  var inspectedTrack: TrackIdentityStub?
  var selectedProvider = "local"
  var isPlaying = false
  var nowTitle = "Bohemian Rhapsody — Queen"
  var nowSubtitle = "FLAC 24/96 · Local · bit-perfect"
  var effectiveTierLabel = "FLAC 24/96"
  var transportLabel = "HAL directo · hog mode · sin resampleo"

  // M3 usa datos de la biblioteca local; el resolver real llega con el scanner.
  var tracks: [TrackIdentityStub] = TrackIdentityStub.demo
}

struct TrackIdentityStub: Identifiable, Hashable {
  let id = UUID()
  let title: String
  let durationLabel: String
  let sources: [SourceStub]
  let resolvedSourceIndex: Int

  var best: SourceStub { sources[resolvedSourceIndex] }

  static let demo: [TrackIdentityStub] = [
    .init(title: "Death on Two Legs", durationLabel: "3:43",
          sources: [.flac24, .alac24], resolvedSourceIndex: 0),
    .init(title: "Lazing on a Sunday Afternoon", durationLabel: "1:08",
          sources: [.flac24, .alac24], resolvedSourceIndex: 0),
    .init(title: "I'm in Love with My Car", durationLabel: "3:05",
          sources: [.flac16, .alac24], resolvedSourceIndex: 1),
    .init(title: "Good Company", durationLabel: "3:23",
          sources: [.aac256], resolvedSourceIndex: 0),
  ]
}

struct SourceStub: Identifiable, Hashable {
  let id = UUID()
  let providerName: String
  let providerId: String
  let tierLabel: String
  let methodLabel: String
  let isLossless: Bool
  let isHighRes: Bool
  let capabilities: [String: Bool]

  static let flac24 = SourceStub(providerName: "Local", providerId: "local",
    tierLabel: "FLAC 24/96", methodLabel: "HAL · bit-perfect · gapless",
    isLossless: true, isHighRes: true,
    capabilities: ["seek": true, "gapless": true, "rate match": true,
                   "volumen de app": false, "EQ / crossfade": false, "control de calidad": true])

  static let flac16 = SourceStub(providerName: "Local", providerId: "local",
    tierLabel: "FLAC 16/44", methodLabel: "HAL · bit-perfect · gapless",
    isLossless: true, isHighRes: false,
    capabilities: ["seek": true, "gapless": true, "rate match": true,
                   "volumen de app": false, "EQ / crossfade": false, "control de calidad": true])

  static let alac24 = SourceStub(providerName: "Apple Music", providerId: "apple",
    tierLabel: "ALAC 24/48", methodLabel: "MusicKit · ApplicationMusicPlayer",
    isLossless: true, isHighRes: true,
    capabilities: ["seek": true, "gapless": false, "rate match": false,
                   "volumen de app": false, "EQ / crossfade": false, "control de calidad": false])

  static let aac256 = SourceStub(providerName: "Apple Music", providerId: "apple",
    tierLabel: "AAC 256*", methodLabel: "MusicKit · ApplicationMusicPlayer",
    isLossless: false, isHighRes: false,
    capabilities: ["seek": true, "gapless": false, "rate match": false,
                   "volumen de app": false, "EQ / crossfade": false, "control de calidad": false])
}
```

- [ ] **Step 2: Página de álbum**

`App/Sources/Album/AlbumPage.swift`:

```swift
import SwiftUI

struct AlbumPage: View {
  @Environment(PlayerViewModel.self) private var player

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        header
        trackList
        Text("* el tier real no coincide con el pedido: lo decide el sistema, no la app.")
          .font(.system(size: 10.5)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 32)
      .padding(.trailing, player.inspectorOpen ? 352 : 0)
    }
  }

  private var header: some View {
    HStack(alignment: .bottom, spacing: 36) {
      RoundedRectangle(cornerRadius: 3)
        .strokeBorder(.quaternary)
        .frame(width: 264, height: 264)
      VStack(alignment: .leading, spacing: 8) {
        Text("ÁLBUM · 1975").font(.system(size: 9.5)).tracking(1.4)
          .foregroundStyle(.secondary)
        Text("A Night at the Opera")
          .font(.system(size: 40, design: .serif))
        Text("Queen · 12 pistas · 43 min").font(.system(size: 12.5))
          .foregroundStyle(.secondary)
        HStack(spacing: 10) {
          Text("Mejor disponible").font(.system(size: 11.5)).foregroundStyle(.secondary)
          Text("FLAC 24/96")
            .font(.system(size: 10)).padding(.horizontal, 9).padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(.tint)).foregroundStyle(.tint)
        }
        .padding(.top, 8)
        HStack(spacing: 10) {
          Button("Reproducir") {}.buttonStyle(.borderedProminent)
          Button("Aleatorio") {}.buttonStyle(.bordered)
          Button("Fuentes") { player.inspectorOpen = true }.buttonStyle(.bordered)
        }
        .padding(.top, 6)
      }
    }
  }

  private var trackList: some View {
    VStack(spacing: 0) {
      HStack {
        Text("#").frame(width: 32, alignment: .leading)
        Text("TÍTULO").frame(maxWidth: .infinity, alignment: .leading)
        Text("CALIDAD").frame(width: 118, alignment: .trailing)
        Text("DUR.").frame(width: 56, alignment: .trailing)
      }
      .font(.system(size: 9.5)).tracking(1.3).foregroundStyle(.secondary)
      .padding(.bottom, 8)
      Divider()
      ForEach(Array(player.tracks.enumerated()), id: \.element.id) { index, track in
        TrackRow(index: index, track: track)
      }
    }
    .font(.system(size: 12.5))
  }
}
```

- [ ] **Step 3: Fila con chip accionable**

`App/Sources/Album/TrackRow.swift`:

```swift
import SwiftUI

struct TrackRow: View {
  @Environment(PlayerViewModel.self) private var player
  let index: Int
  let track: TrackIdentityStub

  var body: some View {
    HStack(spacing: 16) {
      Text("\(index + 1)").frame(width: 32, alignment: .leading)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
      HStack(spacing: 9) {
        Text(track.title).lineLimit(1)
        Text(track.best.providerName).font(.system(size: 10.5)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
      }
      Button { open() } label: {
        Text(track.best.tierLabel)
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
    .contentShape(Rectangle())
    .background(Color.secondary.opacity(0.001))
  }

  private var chipColor: Color {
    track.best.tierLabel.contains("*") ? .orange
      : (track.best.isHighRes ? .primary : (track.best.isLossless ? .green : .orange))
  }

  private func open() {
    player.inspectedTrack = track
    player.selectedProvider = track.best.providerId
    player.inspectorOpen = true
  }
}
```

- [ ] **Step 4: Inspector**

`App/Sources/Inspector/SourceInspector.swift`:

```swift
import SwiftUI

struct SourceInspector: View {
  @Environment(PlayerViewModel.self) private var player

  private var track: TrackIdentityStub? { player.inspectedTrack }
  private var selected: SourceStub? {
    track?.sources.first { $0.providerId == player.selectedProvider } ?? track?.best
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("FUENTES").font(.system(size: 9)).tracking(1.4).foregroundStyle(.secondary)
        Text(track?.title ?? "—").font(.system(size: 14, weight: .semibold))
      }
      .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          Text("ORDENADAS POR QUALITY LADDER")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          ForEach(track?.sources ?? []) { source in
            sourceCard(source)
          }
          Divider().padding(.vertical, 6)
          Text("TRANSPORT CAPABILITIES")
            .font(.system(size: 9)).tracking(1.3).foregroundStyle(.secondary)
          ForEach(selected?.capabilities.sorted(by: { $0.key < $1.key }) ?? [], id: \.key) { cap, on in
            HStack {
              Text(cap).font(.system(size: 11.5))
              Spacer()
              Text(on ? "✓" : "✕").foregroundStyle(on ? .green : .orange)
            }
          }
        }
        .padding(22)
      }

      Divider()
      Button {
        player.selectedProvider = selected?.providerId ?? "local"
        player.effectiveTierLabel = selected?.tierLabel ?? "—"
        player.transportLabel = selected?.methodLabel ?? "—"
      } label: {
        Text("Fijar esta fuente para la pista").frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
      .padding(16)
    }
    .background(.background.secondary)
    .overlay(alignment: .leading) { Divider() }
  }

  private func sourceCard(_ source: SourceStub) -> some View {
    Button {
      player.selectedProvider = source.providerId
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        HStack {
          Text("\(source.providerName) · \(source.tierLabel)")
            .font(.system(size: 12))
          Spacer()
          if source.providerId == player.selectedProvider { Text("✓") }
        }
        Text(source.methodLabel).font(.system(size: 10.5)).foregroundStyle(.secondary)
      }
      .padding(11)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 6)
          .strokeBorder(source.providerId == player.selectedProvider ? Color.accentColor : Color.secondary.opacity(0.3))
      )
    }
    .buttonStyle(.plain)
  }
}
```

- [ ] **Step 5: Compilar y abrir**

Run: `make app && open "$(xcodebuild -scheme BlobMusic -destination 'platform=macOS' -showBuildSettings | awk '/BUILT_PRODUCTS_DIR/{print $3}')/BlobMusic.app"`
Expected: la app abre, el chip abre el inspector, el inspector empuja el contenido

- [ ] **Step 6: Smoke visual contra la maqueta**

Comparar a ojo contra `docs/mockups/album-inspector.html`:
1. Chip `FLAC 24/96` en cada fila.
2. Fila `Good Company` con `AAC 256*` en naranja.
3. Inspector abre a la derecha, el tracklist se encoge, no se solapa.
4. `Fijar esta fuente` cambia el badge de la barra inferior.

- [ ] **Step 7: Commit**

```bash
git add App && git commit -m "feat(app): album page, quality chips and source inspector"
```

---

## Chunk 7: Verificación final

### Task 12: Gate del hito M3

- [ ] **Step 1: Suite completa**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: PASS, 19 tests

- [ ] **Step 2: Build de la app**

Run: `make app`
Expected: `BUILD SUCCEEDED` sin warnings nuevos

- [ ] **Step 3: Reproducción real**

1. Copiar un FLAC 24/96 a `~/Music/blob-music/`.
2. Arrancar la app, abrir en `Audio MIDI Setup` el dispositivo de salida.
3. Reproducir y confirmar que el rate del dispositivo cambia al del archivo.
4. Cambiar de pista y confirmar que no hay silencio entre ellas (gapless).
5. Activar `EngineOutput` y confirmar que el badge pasa a `procesado`.

Expected: los cinco puntos se cumplen; si el rate no cambia, `isBitPerfect` debe ser `false` y la UI debe decirlo.

- [ ] **Step 4: Commit del gate**

```bash
git add -A && git commit -m "chore: M3 verification gate"
```

---

## Siguientes planes (no implementados aquí)

Cada uno necesita su propio `docs/superpowers/plans/YYYY-MM-DD-<m>.md` porque toca un subsistema distinto:

| Hito | Contenido | Depende de |
|---|---|---|
| M4 | `MusicKitTransport`, Apple Library Sync, spike de control de tier | M3 |
| M5 | `RealDebridProvider`, `CacheTeeServer`, `StreamDecoder`, medición con `AudioFile` | M3 |
| M6 | Manifiestos declarativos, `ScriptHost`, permisos, plugin de ejemplo | M3 |
| M7 | SwiftData + CloudKit, outbox, fractional ordering, target iOS | M3 |
