import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Reminder.shared.start()
        return true
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        if let renderer = UserDefaults.standard.string(forKey: "bench") {
            window.rootViewController = BenchViewController(renderer: renderer)
        } else {
            window.rootViewController = GameViewController()
        }
        #if DEBUG
        if let out = UserDefaults.standard.string(forKey: "capture") { window.rootViewController = CaptureViewController(out) }
        #endif
        window.makeKeyAndVisible()
        self.window = window
    }
}
