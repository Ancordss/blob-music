import SwiftUI

struct BlobMusicApp: App {
  @StateObject private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      PlayerView()
        .environmentObject(model)
        .frame(minWidth: 980, minHeight: 640)
        .task { await model.bootstrap() }
    }
    .windowStyle(.hiddenTitleBar)
  }
}
