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
