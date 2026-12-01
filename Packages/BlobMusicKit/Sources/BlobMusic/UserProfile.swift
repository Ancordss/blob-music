import Foundation

/// Perfil local del usuario: qué escucha y si ya pasó el setup inicial.
/// Vive en UserDefaults; el mismo perfil se puede sincronizar más adelante.
struct UserProfile: Codable, Equatable {
  var genres: [String] = []
  var artists: [String] = []       // ids de plugin (lastfm:artist:…)
  var artistNames: [String] = []
  var onboardingDone: Bool = false

  init(genres: [String] = [], artists: [String] = [], artistNames: [String] = [],
       onboardingDone: Bool = false) {
    self.genres = genres
    self.artists = artists
    self.artistNames = artistNames
    self.onboardingDone = onboardingDone
  }

  // Compatible con perfiles guardados antes de existir los artistas.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    genres = (try? container.decodeIfPresent([String].self, forKey: .genres)) as? [String] ?? []
    artists = (try? container.decodeIfPresent([String].self, forKey: .artists)) as? [String] ?? []
    artistNames = (try? container.decodeIfPresent([String].self, forKey: .artistNames)) as? [String] ?? []
    onboardingDone = (try? container.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? false
  }
}

enum UserProfileStore {
  private static let key = "user.profile"

  static func load() -> UserProfile {
    guard let data = UserDefaults.standard.data(forKey: key),
          let profile = try? JSONDecoder().decode(UserProfile.self, from: data) else {
      return UserProfile()
    }
    return profile
  }

  static func save(_ profile: UserProfile) {
    guard let data = try? JSONEncoder().encode(profile) else { return }
    UserDefaults.standard.set(data, forKey: key)
  }
}
