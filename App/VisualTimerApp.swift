import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    private let notificationPresenter = NotificationPresenter()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = notificationPresenter
        return true
    }
}

@main
struct VisualTimerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = TimerCoordinator.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(coordinator)
                // The HTML palette is a light design; keep it in Dark Mode too.
                .preferredColorScheme(.light)
                .task { coordinator.launch() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                coordinator.sceneDidBecomeActive()
            } else {
                coordinator.sceneDidLeaveForeground()
            }
        }
    }
}
