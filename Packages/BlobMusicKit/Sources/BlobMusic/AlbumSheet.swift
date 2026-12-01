import SwiftUI
import Core

/// Vista de álbum: portada compartida y sus pistas. Se abre desde una fila de
/// catálogo de tipo `album`; no es destino del rail.
struct AlbumSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    if let album = model.albumDetail {
      ZStack(alignment: .bottom) {
        Color.black.opacity(0.22).ignoresSafeArea()
          .onTapGesture { model.albumDetail = nil }

        VStack(alignment: .leading, spacing: 12) {
          Capsule().fill(.secondary.opacity(0.4)).frame(width: 38, height: 4)
            .frame(maxWidth: .infinity)

          HStack(alignment: .top, spacing: 14) {
            CoverImage(url: album.poster.flatMap(URL.init(string:)), size: 88,
                       cornerRadius: 10, seed: album.name)
            VStack(alignment: .leading, spacing: 3) {
              Text(album.name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
              Text(album.artist ?? "").font(.system(size: 11.5)).foregroundStyle(.secondary)
              Text("\(model.albumTracks.count) pista\(model.albumTracks.count == 1 ? "" : "s")")
                .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            Button("Reproducir") { Task { await model.playAlbum() } }
              .buttonStyle(.plain)
              .font(.system(size: 11.5))
              .disabled(model.albumTracks.isEmpty)
            Button { model.albumDetail = nil } label: { Image(systemName: "xmark") }
              .buttonStyle(.plain).foregroundStyle(.secondary)
          }

          if model.albumLoading {
            HStack(spacing: 8) {
              ProgressView().controlSize(.small)
              Text("cargando pistas…").font(.system(size: 11)).foregroundStyle(.secondary)
            }
          } else if model.albumTracks.isEmpty {
            Text("El plugin no devolvió pistas para este álbum.")
              .font(.system(size: 12)).foregroundStyle(.tertiary)
          } else {
            ScrollView {
              VStack(spacing: 6) {
                ForEach(model.albumTracks) { track in
                  row(track)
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

  private func row(_ track: PluginItems.Item) -> some View {
    Button {
      let pluginId = model.albumPluginId
      model.albumDetail = nil
      Task { await model.open(track, pluginId: pluginId) }
    } label: {
      HStack(spacing: 10) {
        CoverImage(url: track.poster.flatMap(URL.init(string:)), size: 30,
                   cornerRadius: 5, seed: track.name)
        VStack(alignment: .leading, spacing: 1) {
          Text(track.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
          Text(track.artist ?? "").font(.system(size: 10))
            .foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 0)
        Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.secondary)
      }
      .padding(8)
      .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
      .contentShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .itemMenu(track, pluginId: model.albumPluginId)
  }
}
