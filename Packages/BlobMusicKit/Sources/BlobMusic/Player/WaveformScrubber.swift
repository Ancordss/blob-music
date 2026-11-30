import SwiftUI

/// Estado propio del gesto: este toolchain no trae el macro `@State`, así que
/// se usa un `ObservableObject` mínimo como en el resto de la app.
private final class ScrubState: ObservableObject {
  @Published var dragging = false
  @Published var hover = false
  @Published var dragRatio: Double?
}

/// Barra de progreso: línea fina que se llena con el tinte de la portada y un
/// punto que solo aparece al pasar o arrastrar. Sin barras de onda.
struct WaveformScrubber: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var state = ScrubState()

  var body: some View {
    VStack(spacing: 6) {
      GeometryReader { geometry in
        let width = max(geometry.size.width, 1)
        let ratio = state.dragRatio ?? progress
        let height: CGFloat = state.dragging ? 6 : (state.hover ? 5 : 4)
        let knob: CGFloat = state.dragging ? 14 : 11

        ZStack(alignment: .leading) {
          Capsule()
            .fill(Color.primary.opacity(0.12))
            .frame(height: height)

          Capsule()
            .fill(LinearGradient(colors: [model.currentTint, model.currentTint.opacity(0.65)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: max(height, width * ratio), height: height)
            .shadow(color: model.currentTint.opacity(0.55), radius: 8, y: 1)

          if state.hover || state.dragging {
            Circle()
              .fill(Color.primary)
              .frame(width: knob, height: knob)
              .shadow(color: .black.opacity(0.35), radius: 5)
              .offset(x: min(max(width * ratio - knob / 2, 0), width - knob))
          }
        }
        .frame(height: 26)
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
        .animation(.easeOut(duration: 0.16), value: state.dragging)
        .animation(.easeOut(duration: 0.16), value: state.hover)
      }
      .frame(height: 26)
      .frame(maxWidth: 560)

      HStack {
        Text(Self.time(model.positionMs))
        Spacer()
        Text(model.durationMs > 0
             ? "-" + Self.time(max(0, model.durationMs - model.positionMs))
             : "0:00")
      }
      .font(.system(size: 10.5, weight: .medium).monospacedDigit())
      .foregroundStyle(.secondary.opacity(0.75))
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
