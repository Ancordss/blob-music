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
