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
  private var statusObserver: NSKeyValueObservation?
  private var stallWork: DispatchWorkItem?
  private var currentURL: URL?
  /// Se avisa cuando la URL no arranca: la app prueba la siguiente fuente.
  var onFailure: ((URL) -> Void)?

  func load(_ url: URL) {
    stop()
    currentURL = url
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    self.player = player

    observer = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
    ) { [weak self] time in
      // `queue: .main` guarantees the main thread; this closure is not
      // actor-annotated, so state must be touched inside the actor.
      MainActor.assumeIsolated {
        guard let self else { return }
        let seconds = time.seconds
        if seconds.isFinite {
          self.positionMs = Int(seconds * 1000)
          if seconds > 0.5 { self.stallWork?.cancel() }
        }
        if let duration = player.currentItem?.duration.seconds,
           duration.isFinite, duration > 0 {
          self.durationMs = Int(duration * 1000)
        }
      }
    }
    statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      guard item.status == .failed else { return }
      Task { @MainActor in self?.fail(url) }
    }

    // Si en 25 s no hay ni un segundo reproducido, se da por muerta.
    let work = DispatchWorkItem { [weak self] in
      Task { @MainActor in
        guard let self, self.currentURL == url, self.positionMs == 0, self.isPlaying else { return }
        self.fail(url)
      }
    }
    stallWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)

    player.play()
    isPlaying = true
  }

  private func fail(_ url: URL) {
    guard currentURL == url else { return }
    stop()
    onFailure?(url)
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
    statusObserver?.invalidate()
    statusObserver = nil
    stallWork?.cancel()
    stallWork = nil
    currentURL = nil
    player?.pause()
    player = nil
    isPlaying = false
    positionMs = 0
    durationMs = 0
  }
}
