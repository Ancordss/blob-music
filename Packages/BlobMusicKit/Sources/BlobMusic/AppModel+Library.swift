import Foundation

extension AppModel {
  static var defaultLibrary: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Music/blob-music", isDirectory: true)
  }
}
