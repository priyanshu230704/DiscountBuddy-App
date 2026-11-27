import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "DuoDisplayPlugin") {
      DuoDisplayPlugin.shared.register(with: registrar)
    }
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // The scene creates the Flutter window after this returns. Attaching here
    // covers the storyboard path; the notification covers the scene path.
    DuoDisplayPlugin.shared.attachToFlutterViewIfNeeded()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(sceneDidActivate),
      name: UIScene.didActivateNotification,
      object: nil
    )
    return launched
  }

  @objc private func sceneDidActivate() {
    DuoDisplayPlugin.shared.attachToFlutterViewIfNeeded()
  }
}
