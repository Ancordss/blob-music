import SwiftUI

struct TransportControls: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 44) {
      Button { Task { await model.previous() } } label: {
        Image(systemName: "backward.fill").font(.system(size: 24))
      }
      .keyboardShortcut(.leftArrow, modifiers: .command)
      .help("Anterior (⌘←)")

      Button { Task { await model.togglePlay() } } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 32))
          .contentTransition(.symbolEffect(.replace))
      }
      .keyboardShortcut(.space, modifiers: [])
      .help(model.isPlaying ? "Pausa (espacio)" : "Reproducir (espacio)")

      Button { Task { await model.next() } } label: {
        Image(systemName: "forward.fill").font(.system(size: 24))
      }
      .keyboardShortcut(.rightArrow, modifiers: .command)
      .help("Siguiente (⌘→)")
    }
    .buttonStyle(.plain)
    .padding(.top, 8)
  }
}
