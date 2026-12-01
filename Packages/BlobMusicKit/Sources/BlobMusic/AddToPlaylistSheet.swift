import SwiftUI
import Core

/// Elegir playlist para la pista en reproducción. Se abre desde el dock; el
/// menú contextual de las filas usa el mismo `addToPlaylist` del modelo.
struct AddToPlaylistSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.opacity(0.22).ignoresSafeArea()
        .onTapGesture { model.showAddToPlaylist = false }

      VStack(alignment: .leading, spacing: 10) {
        Text(L10n.f("Add “%@” to…", model.selected?.name ?? ""))
          .font(.system(size: 14, weight: .semibold))

        if model.playlists.isEmpty {
          Text(t("No playlists yet."))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        } else {
          ForEach(model.playlists) { playlist in
            Button {
              add(to: playlist)
            } label: {
              HStack(spacing: 10) {
                Image(systemName: "music.note.list")
                  .font(.system(size: 11)).foregroundStyle(.secondary)
                Text(playlist.name).font(.system(size: 12.5))
                Spacer()
                Text("\(playlist.entries.count)")
                  .font(.system(size: 10)).foregroundStyle(.tertiary)
              }
              .padding(9)
              .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
              .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
          }
        }

        HStack(spacing: 8) {
          TextField(t("New playlist"), text: $model.newPlaylistName)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
          Button(t("Create and add")) {
            guard let item = model.selected else { return }
            let plugin = model.sourceLabel.isEmpty
              ? (model.selectedPluginId ?? "") : model.sourceLabel
            model.createPlaylistAndAdd(item: item, pluginId: plugin)
            model.showAddToPlaylist = false
          }
          .buttonStyle(.plain)
          .font(.system(size: 11.5, weight: .medium))
          .disabled(model.newPlaylistName.trimmingCharacters(in: .whitespaces).isEmpty)
        }

        HStack(spacing: 14) {
          Spacer()
          Spacer()
          Button(t("Close")) { model.showAddToPlaylist = false }
            .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .padding(.top, 4)
      }
      .padding(18)
      .frame(maxWidth: 520)
      .glassPanel(base: model.backdropBase, tint: model.currentTint)
      .padding(20)
    }
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  private func add(to playlist: Playlist) {
    guard let item = model.selected else { return }
    let plugin = model.sourceLabel.isEmpty ? (model.selectedPluginId ?? "") : model.sourceLabel
    model.addToPlaylist(playlist.id, item: item, pluginId: plugin)
    model.showAddToPlaylist = false
  }
}
