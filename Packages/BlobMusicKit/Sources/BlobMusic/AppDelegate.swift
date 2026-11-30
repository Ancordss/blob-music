import AppKit

/// Un ejecutable de SPM no trae Info.plist, así que macOS no lo trata como
/// app normal: arranca sin foco y el teclado se queda en la terminal. Esto lo
/// registra como app regular y le da la ventana activa al terminar de lanzar.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    if let window = NSApp.windows.first {
      window.makeKeyAndOrderFront(nil)
      window.makeKey()
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }
}
