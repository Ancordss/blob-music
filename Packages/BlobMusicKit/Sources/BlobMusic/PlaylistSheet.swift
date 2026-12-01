import SwiftUI
import Core

/// Detalle de una playlist: se abre desde Inicio y no es un destino del rail
/// porque su contenido es efímero (una playlist concreta).
struct PlaylistSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    if let id = model.playlistDetail, let playlist = model.playlist(id) {
      ZStack(alignment: .bottom) {
        Color.black.opacity(0.22).ignoresSafeArea()
          .onTapGesture { model.playlistDetail = nil }

        VStack(alignment: .leading, spacing: 12) {
          Capsule().fill(.secondary.opacity(0.4)).frame(width: 38, height: 4)
            .frame(maxWidth: .infinity)

          HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
              Text(playlist.name).font(.system(size: 15, weight: .semibold))
              Text("\(playlist.entries.count) pista\(playlist.entries.count == 1 ? "" : "s")")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Reproducir") {
              model.playlistDetail = nil
              Task { await model.playPlaylist(id) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .disabled(playlist.entries.isEmpty)
            Button("Borrar") { model.deletePlaylist(id) }
              .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.orange)
            Button { model.playlistDetail = nil } label: { Image(systemName: "xmark") }
              .buttonStyle(.plain).foregroundStyle(.secondary)
          }

          if playlist.entries.isEmpty {
            Text("Vacía. Añade pistas con clic derecho → Añadir a playlist.")
              .font(.system(size: 12)).foregroundStyle(.tertiary)
          } else {
            ScrollView {
              VStack(spacing: 6) {
                ForEach(playlist.entries) { entry in
                  row(playlist: playlist, entry: entry)
                }
              }
            }
            .frame(maxHeight: 340)
          }
        }
        .padding(18)
        .frame(maxWidth: 720)
        .glassPanel(base: model.backdropBase, tint: model.currentTint)
        .padding(20)
      }
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
  }

  private func row(playlist: Playlist, entry: PlaylistEntry) -> some View {
    HStack(spacing: 10) {
      Button {
        model.playlistDetail = nil
        Task { await model.open(entry.item, pluginId: entry.pluginId) }
      } label: {
        HStack(spacing: 10) {
          CoverImage(url: entry.item.poster.flatMap(URL.init(string:)), size: 34,
                     cornerRadius: 6, seed: entry.item.name)
          VStack(alignment: .leading, spacing: 1) {
            Text(entry.item.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            Text(entry.item.artist ?? entry.pluginId)
              .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .itemMenu(entry.item, pluginId: entry.pluginId)

      Button {
        model.removeFromPlaylist(playlist.id, entryId: entry.id)
      } label: {
        Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(.tertiary)
      }
      .buttonStyle(.plain)
    }
    .padding(8)
    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
  }
}
