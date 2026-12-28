import UIKit
import React
import React_RCTAppDelegate
import ReactAppDependencyProvider

open class ReactAppProvider: UIResponder, UIWindowSceneDelegate {
    
    public static let defaultName = "App"

    public var window: UIWindow?
    // @objc members are used by ReactHostHelper.mm.
    @objc public var reactNativeFactory: RCTReactNativeFactory?
    public var reactNativeDelegate: ReactNativeDelegate?
    public var moduleName: String = defaultName
    
    var reactRootViewName: String = defaultName
    
    private static weak var currentProvider: ReactAppProvider?
    private var reactRootViewController: UIViewController?

    public var hasStartedReact: Bool {
        return reactRootViewController != nil
    }

    public func setUpProvider(
        moduleName: String = ReactAppProvider.defaultName,
        reactRootViewName: String = ReactAppProvider.defaultName
    ) {
        self.moduleName = moduleName
        self.reactRootViewName = reactRootViewName
        guard reactNativeFactory == nil else {
            return
        }
        let delegate = ReactNativeDelegate()
        let factory = RCTReactNativeFactory(delegate: delegate)
        delegate.dependencyProvider = RCTAppDependencyProvider()
        reactNativeDelegate = delegate
        reactNativeFactory = factory
    }

    open func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        ReactAppProvider.currentProvider = self
        window = UIWindow(windowScene: windowScene)

        if let reactRootViewController = reactRootViewController {
            changeRoot(to: reactRootViewController)
        }
    }

    open func sceneDidDisconnect(_ scene: UIScene) {
        if ReactAppProvider.currentProvider === self {
            ReactAppProvider.currentProvider = nil
        }
    }

    open func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        forwardURLContextsToReact(URLContexts, in: scene)
    }

    public func handleURLContexts(
        _ URLContexts: Set<UIOpenURLContext>,
        whenReactInactive: ([AnyHashable: Any]) -> Void
    ) {
        if ReactAppProvider.isReactAppActive() {
            forwardURLContextsToReact(URLContexts, in: window?.windowScene)
        } else if let context = URLContexts.first {
            whenReactInactive(ReactAppProvider.launchOptions(fromURLContext: context))
        }
    }

    // React Native ignores the RCTLinkingManager.application(...) methods in scene-based apps,
    // so links and user activities are passed on through the scene methods.
    open func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        RCTLinkingManager.scene(scene, continue: userActivity)
    }

    public static func launchOptions(from connectionOptions: UIScene.ConnectionOptions) -> [AnyHashable: Any] {
        var launchOptions: [AnyHashable: Any] = [:]
        if let context = connectionOptions.urlContexts.first {
            launchOptions.merge(ReactAppProvider.launchOptions(fromURLContext: context)) { _, new in new }
        }
        if let userActivity = connectionOptions.userActivities.first {
            launchOptions[UIApplication.LaunchOptionsKey.userActivityDictionary] = [
                UIApplication.LaunchOptionsKey.userActivityType: userActivity.activityType,
                "UIApplicationLaunchOptionsUserActivityKey": userActivity
            ] as [AnyHashable: Any]
        }
        return launchOptions
    }

    public static func launchOptions(fromURLContext context: UIOpenURLContext) -> [AnyHashable: Any] {
        var launchOptions: [AnyHashable: Any] = [
            UIApplication.LaunchOptionsKey.url: context.url
        ]
        launchOptions[UIApplication.LaunchOptionsKey.sourceApplication] = context.options.sourceApplication
        launchOptions[UIApplication.LaunchOptionsKey.annotation] = context.options.annotation
        return launchOptions
    }

    private func forwardURLContextsToReact(_ URLContexts: Set<UIOpenURLContext>, in scene: UIScene?) {
        guard let scene = scene ?? UIApplication.shared.connectedScenes.first else {
            return
        }
        // RCTLinkingManager.scene(_:openURLContexts:) emits only the first URL, so pass each one on its own.
        URLContexts.forEach { context in
            RCTLinkingManager.scene(scene, openURLContexts: [context])
        }
    }

    public func setReactViewController(_ controller: UIViewController) {
        setReactViewController(controller, launchOptions: nil)
    }

    public func setReactViewController(_ controller: UIViewController, launchOptions: [AnyHashable: Any]?) {
        controller.view = reactAppView(launchOptions: launchOptions)
        reactRootViewController = controller
        changeRoot(to: controller)
    }

    public func reactAppView() -> UIView? {
        return reactAppView(launchOptions: nil)
    }

    public func reactAppView(launchOptions: [AnyHashable: Any]?) -> UIView? {
        guard let view = reactNativeFactory?.rootViewFactory.view(
            withModuleName: reactRootViewName,
            initialProperties: nil,
            launchOptions: launchOptions
        ) else {
            return nil
        }
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.frame = window?.bounds ?? .zero
        return view
    }

    public static func launchOptions(
        from url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> [AnyHashable: Any] {
        var launchOptions: [AnyHashable: Any] = [
            UIApplication.LaunchOptionsKey.url: url
        ]
        launchOptions[UIApplication.LaunchOptionsKey.sourceApplication] = options[.sourceApplication]
        launchOptions[UIApplication.LaunchOptionsKey.annotation] = options[.annotation]
        return launchOptions
    }

    public static func launchOptions(from userActivity: NSUserActivity) -> [AnyHashable: Any] {
        return [
            UIApplication.LaunchOptionsKey.userActivityDictionary: [
                UIApplication.LaunchOptionsKey.userActivityType: userActivity.activityType,
                "UIApplicationLaunchOptionsUserActivityKey": userActivity
            ] as [AnyHashable: Any]
        ]
    }

    public func startReactApp() {
        reactNativeFactory?.startReactNative(withModuleName: moduleName, in: window)
    }
    
    public func stopReactApp() {
    }
    
    @objc public static func shared() -> ReactAppProvider? {
        return currentProvider
    }

    public func changeRoot(to controller: UIViewController) {
        window?.rootViewController = controller
        window?.makeKeyAndVisible()
    }

    public var rootView: UIView? {
        return window?.rootViewController?.view
    }

    @MainActor
    public static func isReactAppActive() -> Bool {
        return ReactHostHelper.isReactAppActive()
    }
}


public class ReactNativeDelegate: RCTDefaultReactNativeFactoryDelegate {
    public override func sourceURL(for bridge: RCTBridge) -> URL? {
        self.bundleURL()
    }

    public override func bundleURL() -> URL? {
        return ReactNative.shared.bundleURL()
    }
}
