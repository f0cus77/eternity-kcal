import SwiftUI
import UserNotifications

@main
struct EternityApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootContainer()
                .ignoresSafeArea()
                .preferredColorScheme(.dark)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // klepnutí na připomínku „zapiš jídlo“ → otevře zápis
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        if let font = UIFont(name: "Outfit-Bold", size: 18) {
            UINavigationBar.appearance().titleTextAttributes = [.font: font]
        }
        return true
    }
}

struct RootContainer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> RootController { RootController() }
    func updateUIViewController(_ controller: RootController, context: Context) {}
}
