import ImageIO
import PhotosUI
import SwiftUI
import UIKit

/// A photo picked from the library, made a sensible size before anything reads, shows or uploads it. A 48-megapixel
/// photo takes about 200 MB once drawn, enough for iOS to close the app.
enum PhotoIntake {
    /// The picked photo as an upright JPEG, at most `side` pixels on its long edge. Nil when it can't be opened (a photo
    /// still in iCloud with no connection, say).
    static func load(_ item: PhotosPickerItem, side: Int = 2400) async -> Data? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await shrink(data, side: side)
    }

    static func shrink(_ data: Data, side: Int = 2400) async -> Data? {
        await Task.detached(priority: .userInitiated) { () -> Data? in
            let keep = [kCGImageSourceShouldCache: false] as CFDictionary
            let plan = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary
            guard let source = CGImageSourceCreateWithData(data as CFData, keep),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, plan) else { return nil }
            return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
        }.value
    }

    static let failed = "Couldn\u{2019}t open that photo. If it\u{2019}s in iCloud, check your internet and try again."
}
