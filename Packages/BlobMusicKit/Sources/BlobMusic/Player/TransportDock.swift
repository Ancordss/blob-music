import SwiftUI

struct TransportDock: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 12) {
      Button { model.openSheet() } label: {
        HStack(spacing: 8) {
          Circle()
            .fill(model.controller.isBitPerfect ? Color.green : Color.orange)
            .frame(width: 6, height: 6)
          Text(model.qualityPillLabel)
        }
      }
      .buttonStyle(.plain)
      .help("Ver fuentes")
      .dockPill()

      if model.controller.current != nil {
        Text(model.routeLabel)
          .monospacedDigit()
          .foregroundStyle(model.controller.isBitPerfect ? Color.green : Color.secondary)
          .dockPill()
      }

      Spacer(minLength: 0)

      if !model.nextTitle.isEmpty {
        HStack(spacing: 10) {
          RoundedRectangle(cornerRadius: 5).fill(model.nextTint).frame(width: 28, height: 28)
          VStack(alignment: .leading, spacing: 1) {
            Text("SIGUIENTE")
              .font(.system(size: 8.5)).tracking(1.4).foregroundStyle(.tertiary)
            Text(model.nextTitle)
              .font(.system(size: 11.5)).lineLimit(1)
          }
        }
        .dockPill()
      }
    }
    .padding(10)
    .frame(maxWidth: 760)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.14)))
    .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
    .padding(.bottom, 22).padding(.horizontal, 24)
  }
}

private extension View {
  func dockPill() -> some View {
    padding(.horizontal, 14).frame(height: 46)
      .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
  }
}
