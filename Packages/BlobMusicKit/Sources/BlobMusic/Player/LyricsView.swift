import SwiftUI
import Core

struct LyricsView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      content
      Spacer(minLength: 0)
    }
    .frame(maxWidth: 560, alignment: .leading)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(.horizontal, 24)
  }

  @ViewBuilder private var content: some View {
    if model.lyrics.isEmpty {
      Text("Sin letra. Coloca un archivo .lrc junto al audio.")
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
    } else {
      let current = LyricsParser.index(atMs: model.positionMs, in: model.lyrics) ?? 0
      VStack(alignment: .leading, spacing: 18) {
        ForEach(Array(model.lyrics.enumerated()), id: \.offset) { index, line in
          Text(line.text)
            .font(.system(size: 27, weight: .semibold))
            .foregroundStyle(style(index, current))
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func style(_ index: Int, _ current: Int) -> HierarchicalShapeStyle {
    if index == current { return .primary }
    return abs(index - current) == 1 ? .secondary : .quaternary
  }
}
