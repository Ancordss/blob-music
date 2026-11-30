import SwiftUI

/// Barra inferior del reproductor: píldoras sueltas (como antes) pero al
/// tamaño del selector Portada/Letra/Cola, sobre un degradado que se funde
/// con el fondo.
struct TransportDock: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.colorScheme) private var scheme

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
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(alignment: .bottom) {
      LinearGradient(colors: [.clear, scheme == .dark ? .black.opacity(0.30)
                                                       : .white.opacity(0.55)],
                     startPoint: .top, endPoint: .bottom)
        .frame(height: 120)
        .allowsHitTesting(false)
    }
  }
}

private extension View {
  func dockPill() -> some View {
    padding(.horizontal, 13)
      .frame(height: 34)
      .background(Color.primary.opacity(0.06), in: Capsule())
      .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07)))
  }
}
