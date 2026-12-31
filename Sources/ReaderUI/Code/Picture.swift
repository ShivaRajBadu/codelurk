import AppKit

/// Reads pictures at screen size, so a huge photo doesn't take hundreds of megabytes.
enum Picture {
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp", "ico", "icns", "avif"]

    /// Gives the picture and its real size in pixels, or nil if the data isn't a picture.
    static func decode(_ data: Data) -> (image: NSImage, pixels: NSSize)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? CGFloat, let h = info[kCGImagePropertyPixelHeight] as? CGFloat,
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), 2000), kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return (NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height)), NSSize(width: w, height: h))
    }
}
