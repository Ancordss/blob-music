import SwiftUI

struct WaveformScrubber: View {
  @EnvironmentObject private var model: AppModel

  private let bars = 96

  var body: some View {
    VStack(spacing: 4) {
      GeometryReader { geometry in
        HStack(alignment: .center, spacing: 2) {
          ForEach(0..<bars, id: \.self) { index in
            Capsule()
              .fill(.white.opacity(played(index) ? 0.92 : 0.20))
              .frame(width: max(1, geometry.size.width / CGFloat(bars) - 2),
                     height: height(index))
          }
        }
        .frame(width: geometry.size.width, height: 46, alignment: .center)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in
          guard model.durationMs > 0, geometry.size.width > 0 else { return }
          let ratio = min(max(value.location.x / geometry.size.width, 0), 1)
          let target = Int(Double(model.durationMs) * ratio)
          Task {
            try? await model.controller.seek(to: target)
            model.positionMs = target
          }
        })
      }
      .frame(height: 46)
      .frame(maxWidth: 560)

      HStack {
        Text(Self.time(model.positionMs))
        Spacer()
        Text(model.durationMs > 0 ? "-" + Self.time(max(0, model.durationMs - model.positionMs))
                                  : "0:00")
      }
      .font(.system(size: 11).monospacedDigit())
      .foregroundStyle(.tertiary)
      .frame(maxWidth: 560)
    }
    .padding(.horizontal, 24)
  }

  private var progress: Double {
    model.durationMs > 0 ? Double(model.positionMs) / Double(model.durationMs) : 0
  }

  private func played(_ index: Int) -> Bool {
    Double(index) / Double(bars) <= progress
  }

  private func height(_ index: Int) -> CGFloat {
    let t = Double(index) / Double(bars)
    return CGFloat(8 + abs(sin(t * 11)) * 22 + (index % 5 == 0 ? 10 : 0))
  }

  private static func time(_ ms: Int) -> String {
    String(format: "%d:%02d", ms / 60_000, (ms / 1000) % 60)
  }
}
