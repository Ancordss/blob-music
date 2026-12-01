import SwiftUI
import Core

/// Cabecera de sección con el mismo peso tipográfico en todas las pantallas.
struct PageHeader<Trailing: View>: View {
  let title: String
  var subtitle: String?
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.system(size: 28, weight: .semibold))
        if let subtitle {
          Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
      trailing
    }
  }
}

extension PageHeader where Trailing == EmptyView {
  init(title: String, subtitle: String? = nil) {
    self.init(title: title, subtitle: subtitle) { EmptyView() }
  }
}

/// Carátula con degradado de reserva: nunca queda un hueco blanco mientras
/// `AsyncImage` carga o si el plugin no publicó poster.
struct CoverImage: View {
  let url: URL?
  let size: CGFloat
  var cornerRadius: CGFloat = 8
  var seed: String = ""

  var body: some View {
    Group {
      if let url {
        AsyncImage(url: url) { phase in
          switch phase {
          case .success(let image):
            image.resizable().scaledToFill()
          default:
            fallback
          }
        }
      } else {
        fallback
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    .overlay {
      RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.white.opacity(0.08))
    }
  }

  private var hue: Double {
    let hash = abs(seed.unicodeScalars.reduce(0) { $0 &+ Int($1.value) })
    return Double(hash % 360) / 360
  }

  private var initials: String {
    seed.split(separator: " ")
      .filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
      .prefix(2)
      .compactMap { $0.first }.map(String.init).joined().uppercased()
  }

  private var fallback: some View {
    LinearGradient(colors: [Color(hue: hue, saturation: 0.48, brightness: 0.46),
                            Color(hue: hue, saturation: 0.62, brightness: 0.20)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
      .overlay {
        Text(initials)
          .font(.system(size: size * 0.30, weight: .semibold))
          .foregroundStyle(.white.opacity(0.75))
      }
  }
}

extension View {
  /// Tarjeta translúcida común a Ajustes e Inicio.
  func card(padding: CGFloat = 16) -> some View {
    self
      .padding(padding)
      .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
      .overlay {
        RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.07))
      }
  }
}

/// Campo de búsqueda global: el mismo control en el dashboard y en Buscar, con
/// el atajo `⌘F` enfocándolo desde cualquier sección.
struct GlobalSearchField: View {
  @EnvironmentObject private var model: AppModel
  var focused: FocusState<Bool>.Binding

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 15)).foregroundStyle(.secondary)
      TextField(t("Search for a song, an artist…"), text: $model.query)
        .textFieldStyle(.plain)
        .font(.system(size: 15))
        .focused(focused)
        .onSubmit { Task { await model.runSearch() } }
      if model.searching {
        ProgressView().controlSize(.small)
      }
      if !model.query.isEmpty {
        Button { model.clearSearch() } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
      }
      Text("⌘F")
        .font(.system(size: 9).weight(.medium))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
    }
    .padding(.horizontal, 14)
    .frame(height: 46)
    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13))
    .overlay {
      RoundedRectangle(cornerRadius: 13)
        .strokeBorder(Color.primary.opacity(focused.wrappedValue ? 0.25 : 0.09))
    }
  }
}

/// Panel de cristal que hereda el degradado de la portada: el fondo de la app
/// se intuye a través del material y el tinte continúa dentro de la hoja.
struct GlassPanel: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  let base: Color
  let tint: Color
  var corner: CGFloat = 22

  private var stops: [Color] {
    if scheme == .dark {
      return [base.opacity(0.55), tint.opacity(0.16), .black.opacity(0.38)]
    }
    return [.white.opacity(0.82), tint.opacity(0.10), .white.opacity(0.55)]
  }

  func body(content: Content) -> some View {
    content
      .background {
        ZStack {
          RoundedRectangle(cornerRadius: corner).fill(.ultraThinMaterial)
          LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
          RadialGradient(colors: [tint.opacity(scheme == .dark ? 0.20 : 0.14), .clear],
                         center: UnitPoint(x: 0.85, y: 0.02),
                         startRadius: 10, endRadius: 560)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner))
      }
      .clipShape(RoundedRectangle(cornerRadius: corner))
      .overlay {
        RoundedRectangle(cornerRadius: corner)
          .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.07))
      }
      .shadow(color: .black.opacity(scheme == .dark ? 0.42 : 0.12), radius: 34, y: 14)
      .animation(.easeInOut(duration: 0.5), value: base)
  }
}

extension View {
  func glassPanel(base: Color, tint: Color, corner: CGFloat = 22) -> some View {
    modifier(GlassPanel(base: base, tint: tint, corner: corner))
  }
}


/// Elevación suave al pasar el ratón, para tarjetas y portadas.
private final class HoverBox: ObservableObject {
  @Published var hovering = false
}

private struct HoverLift: ViewModifier {
  @StateObject private var box = HoverBox()

  func body(content: Content) -> some View {
    content
      .scaleEffect(box.hovering ? 1.015 : 1)
      .shadow(color: .black.opacity(box.hovering ? 0.22 : 0), radius: 14, y: 6)
      .onHover { box.hovering = $0 }
      .animation(.easeOut(duration: 0.16), value: box.hovering)
  }
}

extension View {
  func hoverLift() -> some View { modifier(HoverLift()) }
}

/// Menú contextual común para cualquier pista, álbum o artista.
struct ItemContextMenu: ViewModifier {
  @EnvironmentObject private var model: AppModel
  let item: PluginItems.Item
  let pluginId: String?

  func body(content: Content) -> some View {
    content.contextMenu {
      switch item.type {
      case "album":
        Button(t("Open album")) { Task { await model.openAlbum(item, pluginId: pluginId) } }
      case "artist":
        Button(t("Open artist")) { Task { await model.openArtist(item, pluginId: pluginId) } }
      default:
        Button(t("Play now")) { Task { await model.open(item, pluginId: pluginId) } }
        Button(t("Add to queue")) { model.enqueue(item) }
        Divider()
        Menu(t("Add to playlist")) {
          ForEach(model.playlists) { playlist in
            Button(playlist.name) {
              model.addToPlaylist(playlist.id, item: item, pluginId: pluginId ?? "")
            }
          }
          if !model.playlists.isEmpty { Divider() }
          Button(t("New playlist…")) {
            model.beginPlaylist(with: item, pluginId: pluginId)
          }
        }
      }
    }
  }
}

extension View {
  func itemMenu(_ item: PluginItems.Item, pluginId: String?) -> some View {
    modifier(ItemContextMenu(item: item, pluginId: pluginId))
  }
}
