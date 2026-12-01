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
        .help(t("Exit focus mode (Esc)"))
      }
    }
    .onExitCommand { model.focusMode = false }
    .padding(.horizontal, Metrics.contentPadding)
    .frame(maxWidth: Metrics.contentMaxWidth, maxHeight: .infinity)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var topBar: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(t("Player"))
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
      .accessibilityLabel(t("Focus mode"))
      .help(t("Focus mode: just the music (⇧⌘F)"))
    }
    .padding(.top, 18)
  }

  private var modePicker: some View {
    HStack {
      Spacer()
      HStack(spacing: 2) {
        ForEach(AppModel.PlayerMode.allCases, id: \.self) { mode in
          Button(mode.title) { model.mode = mode }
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
      infoShelf(t("From album"), model.trackAlbum)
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
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(t("Queue")).font(.system(size: 22, weight: .semibold))
          Spacer()
          if !model.queue.isEmpty {
            Button(t("Clear")) { model.clearQueue() }
              .buttonStyle(.plain)
              .font(.system(size: 11.5))
              .foregroundStyle(.secondary)
          }
        }

        if model.queue.isEmpty {
          Text(t("The queue is empty. Add tracks by right-clicking → Add to queue."))
            .font(.system(size: 13)).foregroundStyle(.secondary)
        } else {
          ForEach(Array(model.queue.enumerated()), id: \.element.id) { index, item in
            Button {
              Task { await model.playQueueItem(at: index) }
            } label: {
              HStack(spacing: 10) {
                Text("\(index + 1)")
                  .font(.system(size: 11).monospacedDigit())
                  .foregroundStyle(.secondary)
                  .frame(width: 22, alignment: .trailing)
                CoverImage(url: item.poster.flatMap(URL.init(string:)),
                           size: 34, cornerRadius: 6, seed: item.name)
                VStack(alignment: .leading, spacing: 1) {
                  Text(item.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                  Text(item.artist ?? "")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if index == model.queueIndex {
                  Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10)).foregroundStyle(model.currentTint)
                }
              }
              .padding(7)
              .background(index == model.queueIndex ? Color.primary.opacity(0.07) : .clear,
                          in: RoundedRectangle(cornerRadius: 9))
              .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .contextMenu {
              Button(t("Play")) { Task { await model.playQueueItem(at: index) } }
              Divider()
              Button(t("Move up")) { model.moveQueueItem(from: index, to: index - 1) }
                .disabled(index == 0)
              Button(t("Move down")) { model.moveQueueItem(from: index, to: index + 1) }
                .disabled(index >= model.queue.count - 1)
              Divider()
              Button(t("Remove from queue")) { model.removeQueueItem(at: index) }
            }
          }
        }
      }
    }
    .frame(maxWidth: 560)
    .padding(.top, 30)
  }
}