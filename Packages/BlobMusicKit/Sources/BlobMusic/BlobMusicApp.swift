import SwiftUI

struct BlobMusicApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @StateObject private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(model)
        .preferredColorScheme(model.theme.colorScheme)
        .frame(minWidth: 980, minHeight: 640)
        .task { await model.bootstrap() }
    }
    .windowStyle(.hiddenTitleBar)
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Ajustes…") { model.nav = .settings }
          .keyboardShortcut(",", modifiers: .command)
      }
      CommandGroup(after: .appSettings) {
        Button("Modo enfoque") { model.toggleFocus() }
          .keyboardShortcut("f", modifiers: [.command, .shift])
      }
      CommandGroup(after: .textEditing) {
        Button("Buscar…") { model.focusSearch() }
          .keyboardShortcut("f", modifiers: .command)
      }
      CommandMenu("Ir") {
        Button("Inicio") { model.nav = .home }
          .keyboardShortcut("1", modifiers: .command)
        Button("Buscar") { model.nav = .search }
          .keyboardShortcut("2", modifiers: .command)
        Button("Reproductor") { model.nav = .player }
          .keyboardShortcut("3", modifiers: .command)
        Button("Ajustes") { model.nav = .settings }
          .keyboardShortcut("4", modifiers: .command)
      }
    }
  }
}
