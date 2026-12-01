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

/// Letra en el reproductor: si viene sincronizada, resalta y acompaña la
/// línea actual; si no, se muestra como texto.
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
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(lyrics.lines) { line in
            Text(line.text)
              .font(.system(size: line.id == currentIndex ? 20 : 16,
                            weight: line.id == currentIndex ? .semibold : .regular))
              .foregroundStyle(line.id == currentIndex ? Color.primary : Color.secondary.opacity(0.7))
              .frame(maxWidth: .infinity, alignment: lyrics.lines.contains { $0.timeMs != nil } ? .leading : .center)
              .id(line.id)
          }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 8)
      }
      .frame(maxWidth: 640)
      .onChange(of: currentIndex) { _, index in
        withAnimation(.easeInOut(duration: 0.45)) {
          proxy.scrollTo(index, anchor: .center)
        }
      }
    }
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
