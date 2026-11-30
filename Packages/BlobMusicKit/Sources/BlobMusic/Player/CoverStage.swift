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

  @ViewBuilder
  private func cover(side: CGFloat) -> some View {
    Group {
      if let raw = model.selected?.poster, let url = URL(string: raw) {
        AsyncImage(url: url) { phase in
          switch phase {
          case .success(let image):
            image.resizable().scaledToFill()
          default:
            placeholder
          }
        }
      } else {
        placeholder
      }
    }
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: 22))
    .overlay {
      RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.10))
    }
    .shadow(color: .black.opacity(0.85), radius: 60, y: 40)
    .shadow(color: model.currentTint.opacity(0.25), radius: 90)
  }

  private var placeholder: some View {
    ZStack(alignment: .bottomLeading) {
      LinearGradient(colors: [model.currentTint, .black.opacity(0.85)],
                     startPoint: .top, endPoint: .bottom)
      Text(initials)
        .font(.system(size: 64, weight: .semibold))
        .foregroundStyle(.white.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      Text("BLOB-MUSIC")
        .font(.system(size: 9)).tracking(2.2)
        .foregroundStyle(.white.opacity(0.55))
        .padding(16)
    }
  }

  private var initials: String {
    model.nowTitle.split(separator: " ")
      .filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
      .prefix(2)
      .compactMap { $0.first }.map(String.init).joined().uppercased()
  }
}
