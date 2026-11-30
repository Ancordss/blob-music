import SwiftUI

struct TransportControls: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 44) {
      Button { } label: {
        Image(systemName: "backward.fill").font(.system(size: 24))
      }
      .buttonStyle(.plain).disabled(true).opacity(0.3)

      Button { model.togglePlay() } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 32))
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.space, modifiers: [])

      Button { } label: {
        Image(systemName: "forward.fill").font(.system(size: 24))
      }
      .buttonStyle(.plain).disabled(true).opacity(0.3)
    }
    .padding(.top, 8)
  }
}
