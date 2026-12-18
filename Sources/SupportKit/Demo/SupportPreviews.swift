#if DEBUG
import SwiftUI

#Preview("Hub") {
    let _ = SupportKit.configureDemo()
    SupportView()
}

#Preview("Hub, dark") {
    let _ = SupportKit.configureDemo()
    SupportView().preferredColorScheme(.dark)
}

#Preview("Hub, offline") {
    let _ = SupportKit.configureDemo(failing: true)
    SupportView()
}

#Preview("Idea composer") {
    let _ = SupportKit.configureDemo()
    ComposerView(kind: .idea) { _ in }
}

#Preview("Thread") {
    let _ = SupportKit.configureDemo()
    NavigationStack { ThreadView(number: 1042) }
}

#Preview("Settings row and toolbar") {
    let _ = SupportKit.configureDemo()
    NavigationStack {
        Form { SupportRow() }
            .toolbar { SupportToolbarButton() }
            .navigationTitle("Settings")
    }
}

#Preview("You asked, we built it") {
    WhatsNewView(
        ideas: [Idea(id: 4, title: "Streak widget for the Home Screen", description: "", status: .shipped, voteCount: 213,
                     voted: true, mine: false, launchedAt: Date(), launchedVersion: "5.6")],
        context: SupportContext(appName: "Fasting Timer", version: "5.6", build: "14", isAnonymous: true))
}

#Preview("Is it helping?") {
    let _ = SupportKit.configureDemo()
    VStack {
        Spacer()
        SupportHelpfulCard(alwaysShows: true)
    }
    .padding(20)
}

#Preview("Tell us more") {
    let _ = SupportKit.configureDemo()
    HelpfulFeedbackView { _ in }
}
#endif
