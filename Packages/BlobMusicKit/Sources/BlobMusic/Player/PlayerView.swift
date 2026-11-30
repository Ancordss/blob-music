import SwiftUI

struct PlayerView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack {
      ArtworkBackdrop(tint: model.currentTint)
      HStack(spacing: 0) {
        Rail()
        VStack(spacing: 0) {
          topBar
          stage
          WaveformScrubber()
          TransportControls()
          TransportDock()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if model.sheetOpen { sheetOverlay }
    }
    .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.sheetOpen)
    .onExitCommand { model.sheetOpen = false }
  }

  // MARK: - top

  private var topBar: some View {
    HStack(spacing: 12) {
      Text(model.nav.title.uppercased())
        .font(.system(size: 10.5)).tracking(1.8)
        .foregroundStyle(.secondary)
      Spacer(minLength: 8)
      if model.nav != .library { modePicker }
      Spacer(minLength: 8)
      if let errorMessage = model.errorMessage {
        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
          .font(.system(size: 10.5))
          .foregroundStyle(.orange)
          .lineLimit(1)
          .help(errorMessage)
      } else {
        Text(" ").font(.system(size: 10.5))
      }
    }
    .padding(.top, 18)
    .padding(.horizontal, 24)
  }

  private var modePicker: some View {
    HStack(spacing: 2) {
      ForEach(AppModel.PlayerMode.allCases) { mode in
        Button(mode.rawValue) {
          model.mode = mode
          model.nav = .player
        }
          .buttonStyle(.plain)
          .font(.system(size: 11))
          .padding(.horizontal, 14).padding(.vertical, 5)
          .background(model.mode == mode ? Color.white.opacity(0.16) : .clear, in: Capsule())
          .foregroundStyle(model.mode == mode ? .primary : .secondary)
      }
    }
    .padding(3)
    .background(.white.opacity(0.07), in: Capsule())
  }

  // MARK: - stage

  @ViewBuilder private var stage: some View {
    switch model.nav {
    case .library, .queue:
      QueueList()
    case .player, .sources:
      switch model.mode {
      case .art: CoverStage()
      case .lyrics: LyricsView()
      case .queue: QueueList()
      }
    }
  }

  // MARK: - hoja de fuentes

  private var sheetOverlay: some View {
    ZStack {
      Color.black.opacity(0.35)
        .ignoresSafeArea()
        .onTapGesture { model.sheetOpen = false }
        .transition(.opacity)
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        SourceSheet()
          .padding(.horizontal, 28)
          .padding(.bottom, 18)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
  }
}

private struct Rail: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 6) {
      ForEach(AppModel.NavSection.allCases) { section in
        Button { select(section) } label: {
          Image(systemName: section.symbol)
            .font(.system(size: 15))
            .frame(width: 38, height: 38)
            .background(model.nav == section ? Color.white.opacity(0.12) : .clear,
                        in: RoundedRectangle(cornerRadius: 11))
            .foregroundStyle(model.nav == section ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .help(section.title)
      }
      Spacer(minLength: 0)
      Button { Task { await model.setDSPEnabled(!model.dspEnabled) } } label: {
        Image(systemName: "slider.horizontal.3")
          .font(.system(size: 15))
          .frame(width: 38, height: 38)
          .background(model.dspEnabled ? Color.white.opacity(0.12) : .clear,
                      in: RoundedRectangle(cornerRadius: 11))
          .foregroundStyle(model.dspEnabled ? .primary : .secondary)
      }
      .buttonStyle(.plain)
      .help(model.dspEnabled ? "Volver a HAL directo" : "Procesar con AVAudioEngine")
      .padding(.bottom, 8)
    }
    .padding(.top, 56)
    .frame(width: 64)
    .background(.ultraThinMaterial)
    .overlay(alignment: .trailing) { Divider() }
  }

  private func select(_ section: AppModel.NavSection) {
    switch section {
    case .sources:
      model.nav = .player
      model.openSheet()
    case .queue:
      model.nav = .queue
      model.mode = .queue
    case .library:
      model.nav = .library
    case .player:
      model.nav = .player
      model.mode = .art
    }
  }
}
