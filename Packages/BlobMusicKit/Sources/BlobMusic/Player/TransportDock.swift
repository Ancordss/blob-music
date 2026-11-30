import SwiftUI

/// Barra inferior del reproductor: píldoras sueltas sobre un degradado que se
/// funde con el fondo, sin panel ni borde que corte la composición.
struct TransportDock: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 8) {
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
    .padding(.top, 14)
    .padding(.bottom, 20)
    .frame(maxWidth: .infinity)
    .background(alignment: .bottom) {
      LinearGradient(colors: [.clear, .black.opacity(0.30)],
                     startPoint: .top, endPoint: .bottom)
        .frame(height: 120)
        .allowsHitTesting(false)
    }
  }
}

private extension View {
  func dockPill() -> some View {
    padding(.horizontal, 13)
      .frame(height: 38)
      .background(.white.opacity(0.065), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(0.05)))
  }
}
