import SwiftUI
import Core

/// Primer destino y pantalla de arranque. Reúne lo que antes estaba repartido
/// entre Descubrir y Buscar: estado de los plugins, búsqueda global, historial
/// y las filas de catálogo. No hay pestaña "Descubrir" aparte porque sus filas
/// son justamente lo que este dashboard muestra primero.
struct DashboardView: View {
  @EnvironmentObject private var model: AppModel
  @FocusState private var searchFocused: Bool

  private let previewLimit = 4

  var body: some View {
    ScrollView {
      ContentColumn(spacing: 26) {
        PageHeader(title: "Inicio") {
          if model.loadingPlugins {
            ProgressView().controlSize(.small)
          }
        }

        GlobalSearchField(focused: $searchFocused)

        if !model.searchGroups.isEmpty || model.searching || !model.searchFailures.isEmpty {
          searchResults
        }

        continueListening

        playlistsSection

        forYouSection

        if model.rows.isEmpty && !model.loadingPlugins {
          Text(model.plugins.isEmpty
            ? "Sin plugins. Instala uno en Ajustes → Plugins."
            : "Ningún catálogo respondió. Si el plugin pide una clave, configúrala en Ajustes → Plugins.")
            .font(.system(size: 13)).foregroundStyle(.secondary)
        }

        ForEach(model.rows) { row in
          shelf(row)
        }
      }
    }
    .onAppear {
      if model.consumeSearchFocus() { searchFocused = true }
    }
    .onChange(of: model.searchFocusTick) { _, _ in
      if model.consumeSearchFocus() { searchFocused = true }
    }
  }

  private var forYouSection: some View {
    Group {
      if model.forYou.isEmpty {
        EmptyView()
      } else {
        VStack(alignment: .leading, spacing: 10) {
          Text("Para ti")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
              ForEach(model.forYou) { item in
                Button {
                  Task { await model.open(item, pluginId: model.genrePluginId) }
                } label: {
                  VStack(alignment: .leading, spacing: 6) {
                    CoverImage(url: item.poster.flatMap(URL.init(string:)), size: 120,
                               cornerRadius: 11, seed: item.name)
                    Text(item.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    Text(item.artist ?? "").font(.system(size: 10))
                      .foregroundStyle(.secondary).lineLimit(1)
                  }
                  .frame(width: 120)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverLift()
              }
            }
            .padding(.vertical, 2)
          }
          .defaultScrollAnchor(.leading)
        }
      }
    }
    .task {
      if model.forYou.isEmpty && model.profile.onboardingDone {
        await model.loadForYou()
      }
    }
  }

  private var playlistsSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Text("Playlists")
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        Button("Nueva") {
          model.newPlaylistName = ""
          model.showNewPlaylist = true
        }
        .buttonStyle(.plain)
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
      }

      if model.playlists.isEmpty {
        Text("Crea una y añade pistas con clic derecho → Añadir a playlist.")
          .font(.system(size: 12)).foregroundStyle(.tertiary)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(alignment: .top, spacing: 14) {
            ForEach(model.playlists) { playlist in
              Button {
                model.playlistDetail = playlist.id
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  CoverImage(url: poster(playlist.poster), size: 96, cornerRadius: 10,
                             seed: playlist.name)
                  Text(playlist.name)
                    .font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                  Text("\(playlist.entries.count) pista\(playlist.entries.count == 1 ? "" : "s")")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .frame(width: 96)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .hoverLift()
            }
          }
          .padding(.vertical, 2)
        }
        .defaultScrollAnchor(.leading)
      }
    }
  }

  private var searchResults: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Resultados")
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        Button("Ver todo") { model.nav = .search }
          .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
      }
      if model.searching && model.searchGroups.isEmpty {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("consultando \(model.plugins.count) plugins…")
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
      }
      ForEach(model.searchGroups) { group in
        VStack(alignment: .leading, spacing: 6) {
          Text(group.pluginName)
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
          ForEach(previewItems(group.items)) { item in
            MediaRow(item: item, pluginId: group.pluginId)
          }
        }
      }
      ForEach(model.searchFailures, id: \.self) { id in
        Text("búsqueda falló en \(id)").font(.system(size: 11)).foregroundStyle(.orange)
      }
    }
    .card()
  }

  /// Mezcla corta para la portada: pistas, pero también álbumes y artistas.
  private func previewItems(_ items: [PluginItems.Item]) -> [PluginItems.Item] {
    var seen = Set<String>()
    let unique = items.filter {
      let key = $0.type + "|" + $0.name.lowercased().filter { $0.isLetter || $0.isNumber }
      return seen.insert(key).inserted
    }
    var picked: [PluginItems.Item] = []
    for type in ["track", "album", "artist"] {
      let limit = type == "track" ? 3 : 2
      picked += unique.filter { $0.type == type }.prefix(limit)
    }
    return picked.isEmpty ? Array(unique.prefix(previewLimit)) : picked
  }

  private var continueListening: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Continuar escuchando")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
      if model.recentlyPlayed.isEmpty {
        Text("Lo que reproduzcas aparecerá aquí.")
          .font(.system(size: 12)).foregroundStyle(.tertiary)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(alignment: .top, spacing: 14) {
            ForEach(model.recentlyPlayed) { played in
              Button {
                Task { await model.openRecent(played) }
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  CoverImage(url: poster(played.item.poster), size: 96, cornerRadius: 10, seed: played.item.name)
                  Text(played.item.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                  Text(played.item.artist ?? played.pluginId ?? "")
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(width: 96)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.vertical, 2)
        }
        .defaultScrollAnchor(.leading)
      }
    }
  }

  private func shelf(_ row: CatalogRow) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(row.title)
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 14) {
          ForEach(row.items) { item in
            Button {
              if item.type == "album" {
                Task { await model.openAlbum(item, pluginId: row.pluginId) }
              } else {
                Task { await model.open(item, pluginId: row.pluginId) }
              }
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: poster(item.poster), size: 132, cornerRadius: 12, seed: item.name)
                Text(item.name)
                  .font(.system(size: 12, weight: .medium))
                  .lineLimit(1)
                Text(item.artist ?? item.album ?? item.type)
                  .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
              }
              .frame(width: 132)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverLift()
          }
        }
        .padding(.vertical, 2)
      }
      .defaultScrollAnchor(.leading)
    }
  }

  private func poster(_ raw: String?) -> URL? {
    guard let raw, let url = URL(string: raw) else { return nil }
    return url
  }
}

/// Fila compacta de resultados, reutilizada por el dashboard y la búsqueda.
/// Fila de resultado que cambia según el tipo: pista, álbum o artista.
struct MediaRow: View {
  @EnvironmentObject private var model: AppModel
  let item: PluginItems.Item
  let pluginId: String

  var body: some View {
    switch item.type {
    case "album":
      Button { Task { await model.openAlbum(item, pluginId: pluginId) } } label: {
        content(icon: "square.stack")
      }
      .buttonStyle(.plain)
    case "artist":
      Button { Task { await model.openArtist(item, pluginId: pluginId) } } label: {
        content(icon: "person")
      }
      .buttonStyle(.plain)
    default:
      TrackRow(item: item, pluginId: pluginId)
    }
  }

  private func content(icon: String) -> some View {
    HStack(spacing: 10) {
      CoverImage(url: item.poster.flatMap(URL.init(string:)), size: 36,
                 cornerRadius: item.type == "artist" ? 18 : 6, seed: item.name)
      VStack(alignment: .leading, spacing: 1) {
        Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
        Text(subtitle)
          .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
      Image(systemName: icon).font(.system(size: 10)).foregroundStyle(.tertiary)
    }
    .padding(.vertical, 4)
    .contentShape(Rectangle())
  }

  private var subtitle: String {
    let parts = [item.artist, item.album].compactMap { $0 }
    if !parts.isEmpty { return parts.joined(separator: " · ") }
    return item.type == "artist" ? "Artista" : item.type
  }
}

struct TrackRow: View {
  @EnvironmentObject private var model: AppModel
  let item: PluginItems.Item
  let pluginId: String

  var body: some View {
    Button {
      Task { await model.open(item, pluginId: pluginId) }
    } label: {
      HStack(spacing: 10) {
        CoverImage(url: item.poster.flatMap(URL.init(string:)), size: 36, cornerRadius: 6, seed: item.name)
        VStack(alignment: .leading, spacing: 1) {
          Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
          Text(secondary)
            .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.system(size: 9)).foregroundStyle(.tertiary)
      }
      .padding(.vertical, 4)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button("Reproducir ahora") {
        Task { await model.open(item, pluginId: pluginId) }
      }
      Button("Añadir a la cola") {
        model.enqueue(item)
      }
      Divider()
      Menu("Añadir a playlist") {
        ForEach(model.playlists) { playlist in
          Button(playlist.name) {
            model.addToPlaylist(playlist.id, item: item, pluginId: pluginId)
          }
        }
        if !model.playlists.isEmpty { Divider() }
        Button("Nueva playlist…") {
          model.beginPlaylist(with: item, pluginId: pluginId)
        }
      }
    }
  }

  private var secondary: String {
    let parts = [item.artist, item.album].compactMap { $0 }
    return parts.isEmpty ? pluginId : parts.joined(separator: " · ")
  }
}
