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
        Button(t("Settings…")) { model.nav = .settings }
          .keyboardShortcut(",", modifiers: .command)
      }
      CommandGroup(after: .appSettings) {
        Button(t("Focus mode")) { model.toggleFocus() }
          .keyboardShortcut("f", modifiers: [.command, .shift])
      }
      CommandGroup(after: .textEditing) {
        Button(t("Search…")) { model.focusSearch() }
          .keyboardShortcut("f", modifiers: .command)
      }
      CommandMenu(t("Go")) {
        Button(t("Home")) { model.nav = .home }
          .keyboardShortcut("1", modifiers: .command)
        Button(t("Search")) { model.nav = .search }
          .keyboardShortcut("2", modifiers: .command)
        Button(t("Player")) { model.nav = .player }
          .keyboardShortcut("3", modifiers: .command)
        Button(t("Settings")) { model.nav = .settings }
          .keyboardShortcut("4", modifiers: .command)
      }
    }
  }
}
