import SwiftUI

/// Fondo de la app: derivado de la portada y adaptado al esquema. En claro se
/// aclara en lugar de oscurecerse para que el texto siga legible.
struct ArtworkBackdrop: View {
  @Environment(\.colorScheme) private var scheme
  let tint: Color
  var base: Color = Color(red: 0.05, green: 0.12, blue: 0.12)

  var body: some View {
    ZStack {
      if scheme == .dark {
        LinearGradient(colors: [base.opacity(0.95), tint.opacity(0.22), .black],
                       startPoint: .top, endPoint: .bottom)
          .blur(radius: 90)
          .scaleEffect(1.3)
        RadialGradient(colors: [tint.opacity(0.35), .clear],
                       center: UnitPoint(x: 0.5, y: 0.28), startRadius: 40, endRadius: 720)
        LinearGradient(colors: [.black.opacity(0.30), .clear, .black.opacity(0.88)],
                       startPoint: .top, endPoint: .bottom)
      } else {
        LinearGradient(colors: [base.opacity(0.28), tint.opacity(0.12), Color(white: 0.97)],
                       startPoint: .top, endPoint: .bottom)
          .blur(radius: 70)
          .scaleEffect(1.3)
        RadialGradient(colors: [tint.opacity(0.20), .clear],
                       center: UnitPoint(x: 0.5, y: 0.25), startRadius: 40, endRadius: 720)
        LinearGradient(colors: [.white.opacity(0.35), .clear, Color(white: 0.96)],
                       startPoint: .top, endPoint: .bottom)
      }
    }
    .background(scheme == .dark ? Color(red: 0.02, green: 0.03, blue: 0.04)
                                : Color(white: 0.97))
    .ignoresSafeArea()
    .animation(.easeInOut(duration: 0.8), value: base)
  }
}
