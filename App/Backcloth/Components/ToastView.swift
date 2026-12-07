import SwiftUI

/// Shows the toast of the app model at the bottom of a view and hides it after 4 seconds.
struct ToastOverlay: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(toast: toast) { model.toast = nil }
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(4))
                        if model.toast?.id == toast.id { model.toast = nil }
                    }
            }
        }
        .animation(.snappy(duration: 0.25), value: model.toast?.id)
    }
}

/// A capsule with an icon, a message and an optional action button.
struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.systemImage)
                .foregroundStyle(.secondary)
            Text(toast.message)
                .lineLimit(2)
            if let title = toast.actionTitle, let action = toast.action {
                Button(title) {
                    dismiss()
                    action()
                }
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Shows the toasts of the app model over this view.
    func toastOverlay() -> some View {
        modifier(ToastOverlay())
    }
}
