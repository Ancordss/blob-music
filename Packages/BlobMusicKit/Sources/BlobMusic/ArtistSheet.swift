import SwiftUI
import Core

/// Perfil de artista: populares y sus álbumes. Se llega desde la búsqueda.
struct ArtistSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    if let artist = model.artistDetail {
      ZStack(alignment: .bottom) {
        Color.black.opacity(0.22).ignoresSafeArea()
          .onTapGesture { model.artistDetail = nil }

        VStack(alignment: .leading, spacing: 12) {
          Capsule().fill(.secondary.opacity(0.4)).frame(width: 38, height: 4)
            .frame(maxWidth: .infinity)

          HStack(alignment: .center, spacing: 14) {
            CoverImage(url: artist.poster.flatMap(URL.init(string:)), size: 76,
                       cornerRadius: 38, seed: artist.name)
            VStack(alignment: .leading, spacing: 2) {
              Text(artist.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
              Text(t("Artist")).font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            Button { model.artistDetail = nil } label: { Image(systemName: "xmark") }
              .buttonStyle(.plain).foregroundStyle(.secondary)
          }

          if model.artistLoading {
            HStack(spacing: 8) {
              ProgressView().controlSize(.small)
              Text(t("loading…")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
          }

          if !model.artistAlbums.isEmpty {
            Text(t("Albums")).font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(alignment: .top, spacing: 12) {
                ForEach(model.artistAlbums) { album in
                  Button {
                    model.artistDetail = nil
                    Task { await model.openAlbum(album, pluginId: model.artistPluginId) }
                  } label: {
                    VStack(alignment: .leading, spacing: 5) {
                      CoverImage(url: album.poster.flatMap(URL.init(string:)), size: 96,
                                 cornerRadius: 10, seed: album.name)
                      Text(album.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    }
                    .frame(width: 96)
                    .contentShape(Rectangle())
                  }
                  .buttonStyle(.plain)
                  .itemMenu(album, pluginId: model.artistPluginId)
                }
              }
              .padding(.vertical, 2)
            }
            .defaultScrollAnchor(.leading)
          }

          if !model.artistTracks.isEmpty {
            Text(t("Popular")).font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.secondary)
            ScrollView {
              VStack(spacing: 6) {
                ForEach(model.artistTracks) { track in
                  Button {
                    let pluginId = model.artistPluginId
                    model.artistDetail = nil
                    Task { await model.open(track, pluginId: pluginId) }
                  } label: {
                    HStack(spacing: 10) {
                      CoverImage(url: track.poster.flatMap(URL.init(string:)), size: 30,
                                 cornerRadius: 5, seed: track.name)
                      VStack(alignment: .leading, spacing: 1) {
                        Text(track.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Text(track.album ?? track.artist ?? "")
                          .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                      }
                      Spacer(minLength: 0)
                      Image(systemName: "play.fill").font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                  }
                  .buttonStyle(.plain)
                  .itemMenu(track, pluginId: model.artistPluginId)
                }
              }
            }
            .frame(maxHeight: 260)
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
}
