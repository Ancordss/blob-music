import SwiftUI

/// Barra de progreso fina, sin barras de onda: una línea que se llena y un
/// punto que se agranda al pasar o arrastrar. Coherente con el resto (cristal
/// y tinte por pista).
/// Estado propio del gesto: este toolchain no trae el macro `@State`, así que
/// se usa un `ObservableObject` mínimo como en el resto de la app.
private final class ScrubState: ObservableObject {
  @Published var dragging = false
  @Published var hover = false
  @Published var dragRatio: Double?
}

struct WaveformScrubber: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var state = ScrubState()

  var body: some View {
    VStack(spacing: 8) {
      GeometryReader { geometry in
        let width = max(geometry.size.width, 1)
        let ratio = state.dragRatio ?? progress
        let knob: CGFloat = state.dragging ? 13 : (state.hover ? 11 : 8)

        ZStack(alignment: .leading) {
          Capsule()
            .fill(.white.opacity(0.12))
            .frame(height: 4)

          Capsule()
            .fill(LinearGradient(colors: [model.currentTint, .white.opacity(0.92)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: max(4, width * ratio), height: 4)

          Circle()
            .fill(.white)
            .frame(width: knob, height: knob)
            .shadow(color: model.currentTint.opacity(0.9), radius: 10)
            .offset(x: min(max(width * ratio - knob / 2, 0), width - knob))
        }
        .frame(height: 22)
        .contentShape(Rectangle())
        .onHover { state.hover = $0 }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              state.dragging = true
              state.dragRatio = clamp(value.location.x / width)
            }
            .onEnded { value in
              let target = Int(Double(model.durationMs) * clamp(value.location.x / width))
              state.dragRatio = nil
              state.dragging = false
              if model.durationMs > 0 { model.seek(to: target) }
            }
        )
        .animation(.easeOut(duration: 0.15), value: state.dragging)
        .animation(.easeOut(duration: 0.15), value: state.hover)
      }
      .frame(height: 22)
      .frame(maxWidth: 560)

      HStack {
        Text(Self.time(model.positionMs))
        Spacer()
        Text(model.durationMs > 0
             ? "-" + Self.time(max(0, model.durationMs - model.positionMs))
             : "0:00")
      }
      .font(.system(size: 11).monospacedDigit())
      .foregroundStyle(.tertiary)
      .frame(maxWidth: 560)
    }
  }

  private var progress: Double {
    model.durationMs > 0 ? min(Double(model.positionMs) / Double(model.durationMs), 1) : 0
  }

  private func clamp(_ value: Double) -> Double {
    min(max(value, 0), 1)
  }

  private static func time(_ ms: Int) -> String {
    String(format: "%d:%02d", ms / 60_000, (ms / 1000) % 60)
  }
}
