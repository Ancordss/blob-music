import SwiftUI

/// Pantalla del reproductor. Comparte márgenes y ancho con el resto de
/// secciones (y con el dock) para que el rail no desplace el contenido.
struct PlayerView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 0) {
      topBar
      modePicker
      Group {
        switch model.mode {
        case .art: CoverStage()
        case .queue: queueList
        default: CoverStage()
        }
      }
      WaveformScrubber()
      TransportControls()
      TransportDock()
    }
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
            .background(model.mode == mode ? Color.white.opacity(0.16) : .clear, in: Capsule())
            .foregroundStyle(model.mode == mode ? .primary : .secondary)
        }
      }
      .padding(3)
      .background(.white.opacity(0.07), in: Capsule())
      Spacer()
    }
    .padding(.top, 10)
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
