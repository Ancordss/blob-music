import SwiftUI
import Core

struct LyricLine: Identifiable, Hashable {
  let id: Int
  let timeMs: Int?
  let text: String
}

struct LyricsModel: Equatable {
  let plain: String?
  let lines: [LyricLine]
}

/// Letra centrada, con la línea actual resaltada y fundida hacia arriba y
/// abajo para que encaje con el degradado de la app.
struct LyricsView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    Group {
      if model.lyricsLoading {
        ProgressView().controlSize(.small)
      } else if let lyrics = model.lyrics {
        content(lyrics)
      } else {
        VStack(spacing: 6) {
          Text("Sin letra para esta pista")
            .font(.system(size: 14, weight: .medium))
          Text("El plugin de letras no encontró coincidencia.")
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onAppear {
      if model.lyrics == nil && !model.lyricsLoading { model.loadLyrics() }
    }
  }

  private func content(_ lyrics: LyricsModel) -> some View {
    let synced = lyrics.lines.contains { $0.timeMs != nil }
    return ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: synced ? 18 : 12) {
          ForEach(lyrics.lines) { line in
            lineView(line, synced: synced)
              .id(line.id)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 140)
        .padding(.horizontal, 24)
      }
      .frame(maxWidth: 760)
      .mask(
        LinearGradient(stops: [
          .init(color: .clear, location: 0),
          .init(color: .black, location: 0.16),
          .init(color: .black, location: 0.84),
          .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom)
      )
      .animation(.easeInOut(duration: 0.35), value: currentIndex)
      .onChange(of: currentIndex) { _, index in
        guard let index, synced else { return }
        withAnimation(.easeInOut(duration: 0.55)) {
          proxy.scrollTo(index, anchor: .center)
        }
      }
    }
  }

  @ViewBuilder
  private func lineView(_ line: LyricLine, synced: Bool) -> some View {
    let isCurrent = synced && line.id == currentIndex
    Text(line.text)
      .font(.system(size: isCurrent ? 23 : 17,
                    weight: isCurrent ? .semibold : .regular))
      .foregroundStyle(isCurrent ? Color.primary : Color.secondary.opacity(0.55))
      .multilineTextAlignment(.center)
      .lineSpacing(3)
      .frame(maxWidth: .infinity, alignment: .center)
      .scaleEffect(isCurrent ? 1.0 : 0.985)
      .animation(.easeInOut(duration: 0.3), value: isCurrent)
  }

  private var currentIndex: Int? {
    guard let lines = model.lyrics?.lines, lines.contains(where: { $0.timeMs != nil }) else {
      return nil
    }
    let position = model.positionMs
    var index: Int?
    for line in lines {
      guard let time = line.timeMs else { continue }
      if time <= position { index = line.id } else { break }
    }
    return index
  }
}
