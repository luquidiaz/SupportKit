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
#endif
