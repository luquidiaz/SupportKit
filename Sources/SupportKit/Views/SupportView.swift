import SwiftUI

/// The full-screen support screen: a top bar with the title and an X, and the widget below.
/// Asks for a fresh single-use link every time it appears. Present it with
/// `.supportSheet(isPresented:)`, or push/embed it yourself.
public struct SupportView: View {
    @State private var model: SupportViewModel

    public init() {
        _model = State(initialValue: SupportViewModel())
    }

    init(model: SupportViewModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        VStack(spacing: 0) {
            SupportTopBar()
            ZStack {
                if let url = model.url {
                    SupportWebView(url: url, environment: SupportKit.environment, appSlug: SupportKit.appSlug, model: model)
                }
                if model.phase == .loading {
                    SupportLoadingView()
                }
                if model.phase == .failed {
                    SupportErrorView(model: model)
                }
            }
        }
        .background(Color(.systemBackground))
        .task { await model.start() }
    }
}

/// Title and X. A plain bar (no glass capsules) that follows light and dark.
struct SupportTopBar: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 44, height: 44)
            Text(verbatim: L10n.title)
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.thinMaterial))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: L10n.close))
            .accessibilityIdentifier("support.close")
        }
        .padding(.horizontal, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct SupportLoadingView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text(verbatim: L10n.loading)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("support.loading")
    }
}

struct SupportErrorView: View {
    let model: SupportViewModel

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: L10n.errorTitle)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("support.error")
            Text(verbatim: L10n.errorMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await model.retry() }
            } label: {
                Text(verbatim: L10n.retry)
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
            .accessibilityIdentifier("support.retry")
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
