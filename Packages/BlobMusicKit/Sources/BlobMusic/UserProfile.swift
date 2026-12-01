import Foundation

/// Perfil local del usuario: qué escucha y si ya pasó el setup inicial.
/// Vive en UserDefaults; el mismo perfil se puede sincronizar más adelante.
struct UserProfile: Codable, Equatable {
  var genres: [String] = []
  var onboardingDone: Bool = false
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
