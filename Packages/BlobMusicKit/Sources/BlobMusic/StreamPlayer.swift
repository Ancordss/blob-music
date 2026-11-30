import AVFoundation
import Foundation

/// Reproductor HTTP sobre AVPlayer. Sustituye al motor nativo: aquí el audio
/// llega como stream del plugin o del debrid, no como archivo local.
@MainActor
final class StreamPlayer: ObservableObject {
  @Published private(set) var isPlaying = false
  @Published private(set) var positionMs = 0
  @Published private(set) var durationMs = 0

  private var player: AVPlayer?
  private var observer: Any?

  func load(_ url: URL) {
    stop()
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    self.player = player

    observer = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
    ) { [weak self] time in
      guard let self else { return }
      let seconds = time.seconds
      if seconds.isFinite { self.positionMs = Int(seconds * 1000) }
      if let duration = player.currentItem?.duration.seconds, duration.isFinite, duration > 0 {
        self.durationMs = Int(duration * 1000)
      }
    }
    player.play()
    isPlaying = true
  }

  func toggle() {
    guard let player else { return }
    if isPlaying { player.pause() } else { player.play() }
    isPlaying.toggle()
  }

  func pause() {
    player?.pause()
    isPlaying = false
  }

  func seek(to ms: Int) {
    let target = CMTime(value: CMTimeValue(ms), timescale: 1000)
    player?.seek(to: target)
    positionMs = ms
  }

  func stop() {
    if let observer, let player { player.removeTimeObserver(observer) }
    observer = nil
    player?.pause()
    player = nil
    isPlaying = false
    positionMs = 0
    durationMs = 0
  }
}
