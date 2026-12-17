#if DEBUG
import SwiftUI

private struct PreviewFailure: Error {}

#Preview("Loading") {
    SupportView(model: SupportViewModel(fetchURL: {
        try await Task.sleep(for: .seconds(3600))
        throw PreviewFailure()
    }))
}

#Preview("Error") {
    SupportView(model: SupportViewModel(fetchURL: { throw PreviewFailure() }))
}

#Preview("Error, dark") {
    SupportView(model: SupportViewModel(fetchURL: { throw PreviewFailure() }))
        .preferredColorScheme(.dark)
}

#Preview("Settings row") {
    Form {
        SupportRow()
    }
}
#endif
