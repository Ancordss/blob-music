import SwiftUI
import Core

/// Pantalla del reproductor. Comparte márgenes y ancho con el resto de
/// secciones (y con el dock) para que el rail no desplace el contenido.
struct PlayerView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 0) {
      if !model.focusMode {
        topBar
        modePicker
      }
      Group {
        switch model.mode {
        case .art:
          if model.focusMode {
            CoverStage(maxSide: 560)
          } else {
            ScrollView(.vertical, showsIndicators: false) {
              VStack(spacing: 20) {
                CoverStage(maxSide: 430).frame(height: 430)
                infoShelves
              }
              .padding(.bottom, 12)
            }
          }
        case .lyrics: LyricsView()
        case .queue: queueList
        default: CoverStage()
        }
      }
      .id(model.mode)
      .transition(.opacity)
      .animation(.easeInOut(duration: 0.22), value: model.mode)
      WaveformScrubber()
      TransportControls()
      if model.focusMode {
        Spacer().frame(height: 24)
      } else {
        TransportDock()
      }
    }
    .overlay(alignment: .topTrailing) {
      if model.focusMode {
        Button {
          model.focusMode = false
        } label: {
          Image(systemName: "arrow.down.right.and.arrow.up.left")
            .font(.system(size: 12, weight: .medium))
            .padding(9)
            .background(Color.primary.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(.top, 16)
        .padding(.trailing, 6)
        .help("Salir del modo enfoque (Esc)")
      }
    }
    .onExitCommand { model.focusMode = false }
    .padding(.horizontal, Metrics.contentPadding)
    .frame(maxWidth: Metrics.contentMaxWidth, maxHeight: .infinity)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var topBar: some View {
    HStack(alignment: .firstTextBaseline) {
      Text("Reproductor")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.secondary)
      Text(model.sourceLabel)
        .font(.system(size: 10))
        .foregroundStyle(.tertiary)
      Spacer()
      Button {
        model.toggleFocus()
      } label: {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
          .font(.system(size: 12, weight: .medium))
          .padding(7)
          .background(Color.primary.opacity(0.07), in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Modo enfoque")
      .help("Modo enfoque: solo la música (⇧⌘F)")
    }
    .padding(.top, 18)
  }

  private var modePicker: some View {
    HStack {
      Spacer()
      HStack(spacing: 2) {
        ForEach(AppModel.PlayerMode.allCases, id: \.self) { mode in
          Button(mode.rawValue) { model.mode = mode }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(model.mode == mode ? Color.primary.opacity(0.11) : .clear, in: Capsule())
            .foregroundStyle(model.mode == mode ? Color.primary : Color.secondary.opacity(0.85))
        }
      }
      .padding(3)
      .background(Color.primary.opacity(0.06), in: Capsule())
      Spacer()
    }
    .padding(.top, 10)
  }

  @ViewBuilder
  private var infoShelves: some View {
    if !model.trackAlbum.isEmpty {
      infoShelf("Del álbum", model.trackAlbum)
    }
    if !model.trackSimilar.isEmpty {
      infoShelf("Recomendado", model.trackSimilar)
    }
  }

  private func infoShelf(_ title: String, _ items: [PluginItems.Item]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.secondary)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(items) { item in
            Button {
              Task { await model.open(item, pluginId: model.selectedPluginId) }
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                CoverImage(url: item.poster.flatMap(URL.init(string:)), size: 92,
                           cornerRadius: 9, seed: item.name)
                Text(item.name)
                  .font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                Text(item.album ?? item.artist ?? "")
                  .font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
              }
              .frame(width: 92)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.vertical, 2)
      }
      .defaultScrollAnchor(.leading)
    }
    .frame(maxWidth: 720)
  }

  private var queueList: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Reproducido").font(.system(size: 22, weight: .semibold))
      if model.recentlyPlayed.isEmpty {
        Text("Todavía no has reproducido nada").font(.system(size: 13)).foregroundStyle(.secondary)
      } else {
        ForEach(Array(model.recentlyPlayed.enumerated()), id: \.element.id) { index, played in
          HStack(spacing: 10) {
            Text("\(model.recentlyPlayed.count - index)")
              .foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
            CoverImage(url: played.item.poster.flatMap(URL.init(string:)),
                       size: 34, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 1) {
              Text(played.item.name).lineLimit(1)
              Text(played.item.artist ?? played.pluginId ?? "")
                .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button {
              Task { await model.openRecent(played) }
            } label: {
              Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
          }
          Divider().opacity(0.4)
        }
      }
      Spacer()
    }
    .frame(maxWidth: 560)
    .frame(maxHeight: .infinity)
    .padding(.top, 40)
  }
}
