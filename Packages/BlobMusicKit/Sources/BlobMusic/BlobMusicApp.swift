import SwiftUI
import Core
import Playback

struct BlobMusicApp: App {
  @StateObject private var model: AppModel

  init() {
    let controller = PlaybackController(
      transportFactory: { backend -> any Transport in
        backend == .bitPerfect ? HALOutput() : EngineOutput()
      },
      environment: { backend in
        ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                              nativeBackend: backend, isOffline: false)
      })
    _model = StateObject(wrappedValue: AppModel(controller: controller))
  }

  var body: some Scene {
    WindowGroup {
      Text(model.nowTitle)
        .frame(minWidth: 900, minHeight: 620)
        .environmentObject(model)
        .task { await model.bootstrap() }
        .task {
          while !Task.isCancelled {
            await model.tick()
            try? await Task.sleep(nanoseconds: 250_000_000)
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1_180, height: 780)
  }
}
