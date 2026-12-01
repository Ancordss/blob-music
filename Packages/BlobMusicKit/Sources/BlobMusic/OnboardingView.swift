import SwiftUI
import Core

/// Setup de primera instalación a pantalla completa: géneros y artistas.
struct OnboardingView: View {
  @EnvironmentObject private var model: AppModel

  private var genres: [(key: String, label: String)] {
    [
      ("rock", "Rock"), ("pop", "Pop"), ("hip-hop", "Hip-hop"),
      ("electronic", t("Electronic")), ("jazz", "Jazz"), ("r&b", "R&B"),
      ("metal", "Metal"), ("indie", "Indie"), ("reggaeton", t("Reggaeton")),
      ("classical", t("Classical"))
    ]
  }

  var body: some View {
    ZStack {
      Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
      LinearGradient(colors: [model.backdropBase.opacity(0.75),
                              model.currentTint.opacity(0.20),
                              Color.black.opacity(0.55)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
        .ignoresSafeArea()

      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 30) {
          VStack(alignment: .leading, spacing: 8) {
            Text(t("Welcome"))
              .font(.system(size: 38, weight: .semibold))
            Text(t("Pick a few genres and artists. They shape your recommendations and search."))
              .font(.system(size: 13)).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }

          VStack(alignment: .leading, spacing: 12) {
            sectionTitle(t("Genres"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
              ForEach(genres, id: \.key) { genre in
                let on = model.onboardingGenres.contains(genre.key)
                Button {
                  model.toggleOnboardingGenre(genre.key)
                } label: {
                  HStack(spacing: 7) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                      .font(.system(size: 12))
                    Text(genre.label).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                  }
                  .padding(.horizontal, 14).frame(height: 40)
                  .background(on ? model.currentTint.opacity(0.32) : Color.primary.opacity(0.06),
                              in: RoundedRectangle(cornerRadius: 11))
                  .overlay(RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(Color.primary.opacity(0.08)))
                  .contentShape(RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
              }
            }
          }

          VStack(alignment: .leading, spacing: 12) {
            sectionTitle(t("Artists"))
            if model.suggestedArtists.isEmpty {
              HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(t("loading artists…")).font(.system(size: 11)).foregroundStyle(.secondary)
              }
            } else {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14)], spacing: 16) {
                ForEach(model.suggestedArtists) { artist in
                  artistCard(artist)
                }
              }
            }
          }

          HStack(alignment: .center, spacing: 18) {
            Text(L10n.f("%d genres · %d artists", model.onboardingGenres.count, model.onboardingArtists.count))
              .font(.system(size: 11.5)).foregroundStyle(.secondary)
            Spacer()
            Button {
              Task { await model.finishOnboarding() }
            } label: {
              Text(t("Start"))
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 34).frame(height: 44)
                .background(model.currentTint, in: Capsule())
                .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
            .disabled(model.onboardingGenres.isEmpty && model.onboardingArtists.isEmpty)
            .opacity(model.onboardingGenres.isEmpty && model.onboardingArtists.isEmpty ? 0.45 : 1)
          }
          .padding(.top, 6)
        }
        .padding(.horizontal, 56)
        .padding(.top, 54)
        .padding(.bottom, 44)
        .frame(maxWidth: 980, alignment: .leading)
      }
    }
    .transition(.opacity)
    .task { await model.loadSuggestedArtists() }
  }

  private func sectionTitle(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 11, weight: .semibold))
      .tracking(1.2)
      .foregroundStyle(.secondary)
  }

  private func artistCard(_ artist: PluginItems.Item) -> some View {
    let on = model.onboardingArtists.contains(artist.id)
    return Button {
      model.toggleOnboardingArtist(artist.id)
    } label: {
      VStack(spacing: 7) {
        CoverImage(url: artist.poster.flatMap(URL.init(string:)), size: 84,
                   cornerRadius: 42, seed: artist.name)
          .overlay(
            Circle().strokeBorder(on ? model.currentTint : Color.clear, lineWidth: 2.5)
          )
          .overlay(alignment: .bottomTrailing) {
            if on {
              Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 17))
                .foregroundStyle(model.currentTint)
                .background(Circle().fill(Color.black.opacity(0.55)).padding(2))
                .offset(x: 2, y: 2)
            }
          }
        Text(artist.name)
          .font(.system(size: 11.5, weight: on ? .semibold : .regular))
          .lineLimit(1)
          .foregroundStyle(on ? Color.primary : Color.secondary)
      }
      .frame(width: 104)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
