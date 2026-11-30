import UIKit
import CryptoKit

/// Stores artwork on disk and serves downscaled thumbnails from a small in-memory cache.
/// This prevents large libraries from keeping thousands of original covers in RAM.
final class ArtworkStore {
    static let shared = ArtworkStore()

    private let fileManager = FileManager.default
    private let ioQueue = DispatchQueue(label: "com.wiwyxuper.rixxmusic.artwork", qos: .utility)
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 350
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    let directory: URL

    init(documentsDirectory: URL? = nil) {
        let docs = documentsDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = docs.appendingPathComponent("Artwork", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func key(for songID: String) -> String { songID }

    func fileURL(for key: String) -> URL { directory.appendingPathComponent("\(key).jpg") }

    @discardableResult
    func store(data: Data, for key: String, maxPixel: CGFloat = 600) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let resized = downscale(image, maxPixel: maxPixel)
        guard let jpeg = resized.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try jpeg.write(to: fileURL(for: key), options: .atomic)
            let thumb = downscale(resized, maxPixel: 160)
            cache.setObject(thumb, forKey: cacheKey(key, size: 160), cost: jpegCost(thumb))
            return key
        } catch {
            return nil
        }
    }

    func image(for key: String?, pointSize: CGFloat, scale: CGFloat = UIScreen.main.scale) -> UIImage? {
        guard let key else { return nil }
        let pixel = max(64, pointSize * scale)
        let bucket = pixel <= 96 ? 96 : pixel <= 160 ? 160 : pixel <= 320 ? 320 : 600
        let ck = cacheKey(key, size: bucket)
        if let cached = cache.object(forKey: ck) { return cached }
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let image = UIImage(data: data) else { return nil }
        let rendered = downscale(image, maxPixel: CGFloat(bucket))
        cache.setObject(rendered, forKey: ck, cost: jpegCost(rendered))
        return rendered
    }

    func loadData(for key: String?) -> Data? {
        guard let key else { return nil }
        return try? Data(contentsOf: fileURL(for: key), options: .mappedIfSafe)
    }

    func remove(key: String?) {
        guard let key else { return }
        try? fileManager.removeItem(at: fileURL(for: key))
        [96, 160, 320, 600].forEach { cache.removeObject(forKey: cacheKey(key, size: $0)) }
    }

    func preload(keys: [String], pointSize: CGFloat = 56) {
        ioQueue.async {
            for key in keys {
                _ = self.image(for: key, pointSize: pointSize)
            }
        }
    }

    private func cacheKey(_ key: String, size: Int) -> NSString { "\(key)#\(size)" as NSString }

    private func jpegCost(_ image: UIImage) -> Int {
        let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
        return max(1, pixels * 4)
    }

    private func downscale(_ image: UIImage, maxPixel: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let maxSide = max(size.width, size.height)
        guard maxSide > maxPixel else { return image }
        let ratio = maxPixel / maxSide
        let target = CGSize(width: floor(size.width * ratio), height: floor(size.height * ratio))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

extension Notification.Name {
    static let libraryDidChange = Notification.Name("rixx.libraryDidChange")
}
