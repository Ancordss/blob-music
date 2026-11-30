import SwiftUI

struct TransportControls: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 44) {
      Button { Task { await model.previous() } } label: {
        Image(systemName: "backward.fill").font(.system(size: 24))
      }
      .buttonStyle(.plain)

      Button { model.togglePlay() } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 32))
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.space, modifiers: [])

      Button { Task { await model.next() } } label: {
        Image(systemName: "forward.fill").font(.system(size: 24))
      }
      .buttonStyle(.plain)
    }
    .padding(.top, 8)
  }
}
