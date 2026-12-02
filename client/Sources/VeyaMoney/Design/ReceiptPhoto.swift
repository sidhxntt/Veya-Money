import SwiftUI

/// A receipt photo: the one on this phone, or else the copy in your account (added on another phone, or
/// before a reload), fetched when it's shown and kept for the session. Shows nothing until there's a photo.
struct ReceiptPhoto<Content: View>: View {
    let data: Data?
    let key: String?
    @ViewBuilder var content: (UIImage) -> Content

    @State private var fetched: UIImage?

    var body: some View {
        if let data, let image = UIImage(data: data) {
            content(image)
        } else if let fetched {
            content(fetched)
        } else if let key {
            Color.clear
                .frame(height: 0)
                .task(id: key) {
                    if let photo = await SyncEngine.shared.receipt(key) { fetched = UIImage(data: photo) }
                }
        }
    }
}
