import SwiftUI

/// Setup de primera instalación: sin esto no hay recomendaciones afinadas.
/// El perfil se guarda en el dispositivo (mismo Apple ID comparte más adelante).
struct OnboardingView: View {
  @EnvironmentObject private var model: AppModel

  private let options: [(key: String, label: String)] = [
    ("rock", "Rock"), ("pop", "Pop"), ("hip-hop", "Hip-hop"),
    ("electronic", "Electrónica"), ("jazz", "Jazz"), ("r&b", "R&B"),
    ("metal", "Metal"), ("indie", "Indie"), ("reggaeton", "Reggaetón"),
    ("classical", "Clásica")
  ]

  var body: some View {
    ZStack {
      Color.black.opacity(0.25).ignoresSafeArea()

      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Hola")
            .font(.system(size: 30, weight: .semibold))
          Text("Elige los géneros que escuchas. Con eso armamos tus recomendaciones y el orden de búsqueda.")
            .font(.system(size: 12.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], spacing: 8) {
          ForEach(options, id: \.key) { option in
            Button {
              model.toggleOnboardingGenre(option.key)
            } label: {
              HStack(spacing: 6) {
                Image(systemName: model.onboardingGenres.contains(option.key)
                      ? "checkmark.circle.fill" : "circle")
                  .font(.system(size: 11))
                Text(option.label).font(.system(size: 12.5, weight: .medium))
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 12).frame(height: 38)
              .background(model.onboardingGenres.contains(option.key)
                          ? model.currentTint.opacity(0.28) : Color.primary.opacity(0.06),
                          in: RoundedRectangle(cornerRadius: 10))
              .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08)))
              .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
          }
        }

        HStack {
          Text("\(model.onboardingGenres.count) elegidos")
            .font(.system(size: 11)).foregroundStyle(.secondary)
          Spacer()
          Button("Empezar") {
            Task { await model.finishOnboarding() }
          }
          .buttonStyle(.plain)
          .font(.system(size: 13, weight: .semibold))
          .padding(.horizontal, 22).frame(height: 38)
          .background(model.currentTint.opacity(0.85), in: Capsule())
          .foregroundStyle(.black)
          .disabled(model.onboardingGenres.isEmpty)
          .opacity(model.onboardingGenres.isEmpty ? 0.5 : 1)
        }
      }
      .padding(26)
      .frame(maxWidth: 560)
      .glassPanel(base: model.backdropBase, tint: model.currentTint, corner: 24)
      .padding(40)
    }
    .transition(.opacity)
  }
}
