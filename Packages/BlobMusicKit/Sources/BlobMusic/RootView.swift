import SwiftUI

/// Medidas compartidas por el rail, el contenido y el dock. Un solo sitio para
/// que todos los márgenes coincidan.
enum Metrics {
  static let railWidth: CGFloat = 64
  static let contentPadding: CGFloat = 28
  static let contentMaxWidth: CGFloat = 980
}

/// Columna de contenido: mismo ancho máximo y mismos márgenes que el dock del
/// reproductor, para que nada se descuadre al cambiar de sección.
struct ContentColumn<Content: View>: View {
  var spacing: CGFloat = 22
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      content
    }
    .padding(.horizontal, Metrics.contentPadding)
    .padding(.vertical, Metrics.contentPadding)
    .frame(maxWidth: Metrics.contentMaxWidth, alignment: .leading)
    .frame(maxWidth: .infinity, alignment: .center)
  }
}

/// Raíz de la app: backdrop, rail de navegación y la sección activa.
struct RootView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack {
      ArtworkBackdrop(tint: model.currentTint, base: model.backdropBase)
      HStack(spacing: 0) {
        Rail()
        Group {
          switch model.nav {
          case .home: DashboardView()
          case .search: SearchView()
          case .player: PlayerView()
          case .settings: SettingsView()
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if model.showStreams {
        StreamSheet()
      }
      if model.playlistDetail != nil {
        PlaylistSheet()
      }
      if model.showAddToPlaylist {
        AddToPlaylistSheet()
      }
      if model.albumDetail != nil {
        AlbumSheet()
      }
      if model.artistDetail != nil {
        ArtistSheet()
      }
    }
  }
}

private struct Rail: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 6) {
      ForEach(Destination.allCases) { destination in
        Button {
          model.nav = destination
        } label: {
          Image(systemName: destination.icon)
            .font(.system(size: 15))
            .frame(width: 40, height: 40)
            .background(model.nav == destination ? Color.white.opacity(0.15) : .clear,
                        in: RoundedRectangle(cornerRadius: 11))
            .foregroundStyle(model.nav == destination ? .primary : .secondary)
            .overlay(alignment: .leading) {
              if model.nav == destination {
                Capsule()
                  .fill(.white.opacity(0.8))
                  .frame(width: 2.5, height: 16)
                  .offset(x: -9)
              }
            }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        // El anillo de foco por defecto parecía "sección activa" y competía con
        // el resaltado real del rail.
        .focusEffectDisabled()
        .help(destination.title)
      }
      Spacer()
      Text("⌘,")
        .font(.system(size: 9))
        .foregroundStyle(.tertiary)
        .padding(.bottom, 12)
        .help("Ajustes (⌘,)")
    }
    .padding(.top, 56)
    .frame(width: Metrics.railWidth)
    .background(.ultraThinMaterial)
    .overlay(alignment: .trailing) { Divider() }
  }
}
