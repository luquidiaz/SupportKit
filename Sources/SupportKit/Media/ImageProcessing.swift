import UIKit

/// Photos go up as JPEG, at most 2048 px on the long side: enough to read a screenshot, a fraction of the bytes.
enum ImageProcessing {
    static let maxDimension: CGFloat = 2048
    static let quality: CGFloat = 0.8

    static func jpeg(from data: Data, maxDimension: CGFloat = maxDimension) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        return jpeg(from: image, maxDimension: maxDimension)
    }

    static func jpeg(from image: UIImage, maxDimension: CGFloat = maxDimension) -> Data? {
        let size = scaledSize(for: CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale),
                              maxDimension: maxDimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: quality)
    }

    static func scaledSize(for size: CGSize, maxDimension: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else {
            return CGSize(width: max(1, size.width.rounded()), height: max(1, size.height.rounded()))
        }
        let ratio = maxDimension / longest
        return CGSize(width: (size.width * ratio).rounded(), height: (size.height * ratio).rounded())
    }

    /// What is on screen right now (the key window), for "shake to report".
    @MainActor
    static func screenshot() -> UIImage? {
        guard let window = SupportWindows.keyWindow() else { return nil }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }
}

/// A photo waiting to be sent: a small preview for the screen and the JPEG that goes up.
struct PendingAttachment: Identifiable, Equatable, Sendable {
    let id: UUID
    let preview: UIImage
    let data: Data

    init(id: UUID = UUID(), preview: UIImage, data: Data) {
        self.id = id
        self.preview = preview
        self.data = data
    }

    var file: UploadFile {
        UploadFile(data: data, filename: "photo-\(id.uuidString.prefix(8).lowercased()).jpg", mimetype: "image/jpeg")
    }

    static func make(from image: UIImage) async -> PendingAttachment? {
        let jpeg = await Task.detached(priority: .userInitiated) { ImageProcessing.jpeg(from: image) }.value
        guard let jpeg, let preview = UIImage(data: jpeg) else { return nil }
        return PendingAttachment(preview: preview, data: jpeg)
    }

    static func make(from data: Data) async -> PendingAttachment? {
        let jpeg = await Task.detached(priority: .userInitiated) { ImageProcessing.jpeg(from: data) }.value
        guard let jpeg, let preview = UIImage(data: jpeg) else { return nil }
        return PendingAttachment(preview: preview, data: jpeg)
    }
}

@MainActor
enum SupportWindows {
    static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    static func keyWindow() -> UIWindow? {
        guard let scene = activeScene() else { return nil }
        return scene.keyWindow ?? scene.windows.first { $0.isKeyWindow } ?? scene.windows.first
    }

    static func topViewController() -> UIViewController? {
        var controller = keyWindow()?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }

    /// Something is presented over the app's root (a sheet, a paywall, an alert): don't add another.
    static var isPresentingModal: Bool {
        guard let root = keyWindow()?.rootViewController else { return true }
        return root.presentedViewController != nil
    }
}
