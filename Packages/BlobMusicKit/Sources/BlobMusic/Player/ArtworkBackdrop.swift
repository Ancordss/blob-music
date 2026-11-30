import SwiftUI

struct ArtworkBackdrop: View {
  let tint: Color

  var body: some View {
    ZStack {
      LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.18), .black],
                     startPoint: .top, endPoint: .bottom)
        .blur(radius: 90)
        .scaleEffect(1.3)
      RadialGradient(colors: [tint.opacity(0.35), .clear],
                     center: UnitPoint(x: 0.5, y: 0.28), startRadius: 40, endRadius: 720)
      LinearGradient(colors: [.black.opacity(0.30), .clear, .black.opacity(0.88)],
                     startPoint: .top, endPoint: .bottom)
    }
    .background(Color(red: 0.02, green: 0.03, blue: 0.04))
    .ignoresSafeArea()
  }
}
