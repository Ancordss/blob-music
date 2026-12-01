import SwiftUI

struct TransportControls: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 28) {
      Button { Task { await model.previous() } } label: {
        Image(systemName: "backward.fill").font(.system(size: 24))
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      Button { model.togglePlay() } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 32))
          .frame(width: 52, height: 52)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.space, modifiers: [])

      Button { Task { await model.next() } } label: {
        Image(systemName: "forward.fill").font(.system(size: 24))
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
    .padding(.top, 8)
    .frame(maxWidth: .infinity)
  }
}
