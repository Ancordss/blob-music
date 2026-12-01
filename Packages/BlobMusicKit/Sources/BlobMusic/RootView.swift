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
        if !model.focusMode {
          Rail()
        }
        Group {
          switch model.nav {
          case .home: DashboardView()
          case .search: SearchView()
          case .player: PlayerView()
          case .settings: SettingsView()
          }
        }
        .id(model.nav)
        .transition(.opacity)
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
      if model.onboardingVisible {
        OnboardingView()
      }
      if model.showLanguagePicker {
        LanguagePickerView()
      }
    }
    .id(model.language)
    .animation(.easeInOut(duration: 0.22), value: model.nav)
    .animation(.easeOut(duration: 0.24), value: model.showStreams)
    .animation(.easeOut(duration: 0.24), value: model.playlistDetail)
    .animation(.easeOut(duration: 0.24), value: model.showAddToPlaylist)
    .animation(.easeOut(duration: 0.24), value: model.albumDetail)
    .animation(.easeOut(duration: 0.24), value: model.artistDetail)
    .animation(.easeInOut(duration: 0.35), value: model.onboardingVisible)
    .alert(t("New playlist"), isPresented: $model.showNewPlaylist) {
      TextField(t("Name"), text: $model.newPlaylistName)
      Button(t("Create")) { model.createPlaylist() }
      Button(t("Cancel"), role: .cancel) { model.newPlaylistName = "" }
    } message: {
      Text(t("Then add tracks from the context menu or with Add."))
    }
  }
}

private struct Rail: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 5) {
      ForEach(Destination.allCases.filter { $0 != .settings }) { destination in
        Button {
          model.nav = destination
        } label: {
          Image(systemName: destination.icon)
            .font(.system(size: 15))
            .frame(width: 38, height: 38)
            .background(model.nav == destination ? Color.primary.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(model.nav == destination ? .primary : .secondary)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        // El anillo de foco por defecto parecía "sección activa" y competía con
        // el resaltado real del rail.
        .focusEffectDisabled()
        .help(destination.title)
      }
      Spacer()
      Button {
        model.nav = .settings
      } label: {
        Image(systemName: "gearshape")
          .font(.system(size: 15))
          .frame(width: 38, height: 38)
          .background(model.nav == .settings ? Color.primary.opacity(0.11) : .clear,
                      in: RoundedRectangle(cornerRadius: 10))
          .foregroundStyle(model.nav == .settings ? Color.primary : Color.secondary)
      }
      .buttonStyle(.plain)
      .focusEffectDisabled()
      .padding(.bottom, 14)
      .help(t("Settings (⌘,)"))
    }
    .padding(.top, 34)
    .frame(width: Metrics.railWidth)
  }
}
