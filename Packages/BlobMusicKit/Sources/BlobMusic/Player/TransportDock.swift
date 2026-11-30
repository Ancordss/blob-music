import SwiftUI

struct TransportDock: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    HStack(spacing: 12) {
      Button { model.nav = 1 } label: {
        HStack(spacing: 8) {
          Circle().fill(model.torboxToken.isEmpty ? Color.orange : Color.green)
            .frame(width: 6, height: 6)
          Text(model.qualityPillLabel)
        }
      }
      .buttonStyle(.plain)
      .help("Ver fuentes")
      .dockPill()

      Text(model.routeLabel).dockPill()

      Spacer(minLength: 0)

      if let error = model.errorMessage {
        Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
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
