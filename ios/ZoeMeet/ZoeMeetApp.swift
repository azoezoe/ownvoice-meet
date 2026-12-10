import SwiftUI

@main @MainActor struct ZoeMeetApp: App {
    @StateObject private var model = MeetingModel()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            MeetingView(model: model)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { phase in
                    // A microphone permission alert makes the scene inactive: allow that prompt.
                    if phase == .background { model.leaveForeground() }
                }
        }
    }
}
