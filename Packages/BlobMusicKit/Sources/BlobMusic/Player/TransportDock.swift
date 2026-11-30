import SwiftUI

struct TransportDock: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 12) {
      Text(model.qualityPillLabel)
        .dockPill()
        .help("Calidad de la fuente en reproducción")
      Text(model.sourceLabel)
        .dockPill()
        .help("Plugin que entregó la fuente")
      Button {
        model.showSources()
      } label: {
        Label("Calidad", systemImage: "slider.horizontal.3")
          .font(.system(size: 12, weight: .medium))
          .dockPill()
      }
      .buttonStyle(.plain)
      .disabled(model.streams.isEmpty)
      .help("Cambiar la fuente sin perder el punto de reproducción")
      Button {
        model.showAddToPlaylist = true
      } label: {
        Label("Añadir", systemImage: "text.badge.plus")
          .font(.system(size: 12, weight: .medium))
          .dockPill()
      }
      .buttonStyle(.plain)
      .disabled(model.selected == nil)
      .help("Añadir la pista actual a una playlist")
      Spacer(minLength: 0)
      if let error = model.errorMessage {
        Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.14)))
    .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
    .padding(.bottom, 22)
  }
}

private extension View {
  func dockPill() -> some View {
    padding(.horizontal, 14).frame(height: 46)
      .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
  }
}
