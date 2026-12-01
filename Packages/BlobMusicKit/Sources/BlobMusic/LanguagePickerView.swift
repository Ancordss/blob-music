import SwiftUI

/// First-launch language picker. English is the default; Spanish is offered
/// here and can be changed later in Settings → General.
struct LanguagePickerView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack {
      Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
      LinearGradient(colors: [Color.black.opacity(0.55),
                              model.currentTint.opacity(0.22),
                              Color.black.opacity(0.7)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
        .ignoresSafeArea()

      VStack(alignment: .leading, spacing: 26) {
        VStack(alignment: .leading, spacing: 8) {
          Text("BLOB-MUSIC")
            .font(.system(size: 11, weight: .semibold)).tracking(2.4)
            .foregroundStyle(.secondary)
          Text("Choose your language")
            .font(.system(size: 34, weight: .semibold))
          Text("Elige tu idioma")
            .font(.system(size: 15)).foregroundStyle(.secondary)
        }

        HStack(spacing: 12) {
          languageButton(.en)
          languageButton(.es)
        }
      }
      .padding(34)
      .frame(maxWidth: 460, alignment: .leading)
      .glassPanel(base: model.backdropBase, tint: model.currentTint)
      .padding(40)
    }
  }

  private func languageButton(_ language: AppLanguage) -> some View {
    Button {
      model.language = language
      model.showLanguagePicker = false
    } label: {
      HStack(spacing: 10) {
        Text(language.label)
          .font(.system(size: 15, weight: .medium))
        Spacer(minLength: 0)
        if model.language == language {
          Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .semibold))
        }
      }
      .padding(.horizontal, 16).padding(.vertical, 13)
      .frame(maxWidth: .infinity)
      .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
      .contentShape(RoundedRectangle(cornerRadius: 12))
    }
    .buttonStyle(.plain)
  }
}
