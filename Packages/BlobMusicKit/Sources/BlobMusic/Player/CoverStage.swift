import SwiftUI

struct CoverStage: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    GeometryReader { geometry in
      let side = max(160, min(geometry.size.height * 0.52, geometry.size.width - 120, 430))
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        cover(side: side)
        Text(model.nowTitle)
          .font(.system(size: 22, weight: .semibold))
          .lineLimit(1)
          .padding(.top, 24)
        Text(model.subtitle)
          .font(.system(size: 13))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .padding(.top, 5)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func cover(side: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: 22)
      .fill(LinearGradient(colors: [model.currentTint, .black.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom))
      .overlay(alignment: .bottomLeading) {
        Text("BLOB-MUSIC")
          .font(.system(size: 9)).tracking(2.2)
          .foregroundStyle(.white.opacity(0.55))
          .padding(16)
      }
      .overlay {
        RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.10))
      }
      .frame(width: side, height: side)
      .shadow(color: .black.opacity(0.85), radius: 60, y: 40)
      .shadow(color: model.currentTint.opacity(0.25), radius: 90)
  }
}
