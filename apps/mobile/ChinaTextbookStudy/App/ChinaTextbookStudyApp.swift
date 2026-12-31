import SwiftUI

@main
struct ChinaTextbookStudyApp: App {
    @UIApplicationDelegateAdaptor(LearningAppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(DuoColors.primary)
                .onOpenURL { url in
                    if LearningDestination(url: url) == .learn {
                        NotificationService.shared.openLearningRequested = true
                    }
                }
        }
    }
}
