import Cocoa
import FlutterMacOS
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  private var fileOpenChannel: FlutterMethodChannel?
  private var dockBadgeChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    self.appearance = NSAppearance(named: .darkAqua)
    self.titlebarAppearsTransparent = true
    self.backgroundColor = NSColor(red: 0x14 / 255, green: 0x14 / 255, blue: 0x16 / 255, alpha: 1)

    RegisterGeneratedPlugins(registry: flutterViewController)
    DesktopSandboxFileAccess.shared.attach(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    DesktopWebAuthBridge.shared.attach(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    DesktopAppleCredentialBridge.shared.attach(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
      DesktopSandboxFileAccess.shared.attach(
        binaryMessenger: controller.engine.binaryMessenger
      )
      DesktopWebAuthBridge.shared.attach(
        binaryMessenger: controller.engine.binaryMessenger
      )
      DesktopAppleCredentialBridge.shared.attach(
        binaryMessenger: controller.engine.binaryMessenger
      )
    }
    installDesktopFileOpenChannel(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    DesktopNativeUpdateMenuBridge.shared.attach(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    installDockBadgeChannel(
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }

  /// The Dock badge while games download (`setBadge` with a short label,
  /// or nil to clear it). Main window only.
  private func installDockBadgeChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "chessever.desktop/dock_badge",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "setBadge" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let label = call.arguments as? String
      NSApp.dockTile.badgeLabel = (label?.isEmpty ?? true) ? nil : label
      result(nil)
    }
    dockBadgeChannel = channel
  }

  private func installDesktopFileOpenChannel(
    binaryMessenger: FlutterBinaryMessenger
  ) {
    fileOpenChannel = FlutterMethodChannel(
      name: "chessever.desktop/file_open",
      binaryMessenger: binaryMessenger
    )
    DesktopFileOpenBridge.shared.attach(channel: fileOpenChannel!)
  }
}
