import UIKit

/// The system share sheet, from anywhere in the app (WhatsApp, Messages, Mail…), over whatever is on screen.
@MainActor
enum ShareOut {
    /// Shares a piece of text. `done` hears whether it was actually sent somewhere.
    static func text(_ text: String, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows).filter { !$0.isHidden && $0.rootViewController != nil && !($0 is ToastWindow) }
        // The app's own window, not the toast window that floats over it.
        guard let root = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, completed, _, _ in done(completed) }
        top.present(sheet, animated: true)
    }
}
