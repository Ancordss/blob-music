import SwiftUI

struct PlayerView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack {
      ArtworkBackdrop(tint: model.currentTint)
      HStack(spacing: 0) {
        Rail()
        VStack(spacing: 0) {
          switch model.nav {
          case 0: playerScreen
          case 1: DiscoverView()
          case 2: SearchView()
          default: PluginsView()
          }
        }
      }
      if model.selected != nil {
        StreamSheet()
      }
    }
  }

  private var playerScreen: some View {
    VStack(spacing: 0) {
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
    .padding(.top, 18)
  }

  private var queueList: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Reproducido").font(.system(size: 22, weight: .semibold))
      if model.history.isEmpty {
        Text("Todavía no has reproducido nada").font(.system(size: 13)).foregroundStyle(.secondary)
      } else {
        ForEach(Array(model.history.enumerated().reversed()), id: \.offset) { index, title in
          HStack {
            Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
            Text(title)
            Spacer()
          }
          Divider()
        }
      }
      Spacer()
    }
    .frame(maxWidth: 560)
    .frame(maxHeight: .infinity)
    .padding(.top, 40)
  }
}

private struct Rail: View {
  @EnvironmentObject private var model: AppModel

  private let icons = ["play.circle", "square.grid.2x2", "magnifyingglass", "puzzlepiece.extension"]
  private let labels = ["Reproductor", "Descubrir", "Buscar", "Plugins"]

  var body: some View {
    VStack(spacing: 6) {
      ForEach(0..<icons.count, id: \.self) { index in
        Button { model.nav = index } label: {
          Image(systemName: icons[index])
            .font(.system(size: 15))
            .frame(width: 38, height: 38)
            .background(model.nav == index ? Color.white.opacity(0.12) : .clear,
                        in: RoundedRectangle(cornerRadius: 11))
            .foregroundStyle(model.nav == index ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .help(labels[index])
      }
      Spacer()
      Circle()
        .fill(model.torboxToken.isEmpty ? Color.orange : Color.green)
        .frame(width: 7, height: 7)
        .padding(.bottom, 10)
        .help(model.debridStatus)
    }
    .padding(.top, 56)
    .frame(width: 64)
    .background(.ultraThinMaterial)
    .overlay(alignment: .trailing) { Divider() }
  }
}
