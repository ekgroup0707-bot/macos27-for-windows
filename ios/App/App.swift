import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }

    // ⌘W や ⌘C を iPad のメニューに取られず、macOS に届けるため
    override func buildMenu(with builder: UIMenuBuilder) {
        guard builder.system == .main else { return }
        for m: UIMenu.Identifier in [.file, .edit, .format, .view, .window, .help] { builder.remove(menu: m) }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["LINK"] { Link(s)?.save() }
        #endif
        let w = UIWindow(windowScene: scene)
        w.overrideUserInterfaceStyle = .dark
        w.rootViewController = RemoteViewController()
        w.makeKeyAndVisible()
        window = w
    }

    private var remote: RemoteViewController? { window?.rootViewController as? RemoteViewController }
    func sceneWillResignActive(_ scene: UIScene) { remote?.letGo() }
    func sceneDidEnterBackground(_ scene: UIScene) { remote?.sleep() }
    func sceneWillEnterForeground(_ scene: UIScene) { remote?.wake() }
}
