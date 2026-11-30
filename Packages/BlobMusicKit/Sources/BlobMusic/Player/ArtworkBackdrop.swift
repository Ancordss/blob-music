import SwiftUI

struct ArtworkBackdrop: View {
  /// Fondo apagado derivado de la portada; `tint` es su acento.
  let tint: Color
  var base: Color = Color(red: 0.05, green: 0.12, blue: 0.12)

  var body: some View {
    ZStack {
      LinearGradient(colors: [base.opacity(0.95), tint.opacity(0.22), .black],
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
    .animation(.easeInOut(duration: 0.8), value: base)
  }
}
