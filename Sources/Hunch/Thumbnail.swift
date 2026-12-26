import AppKit
import HunchCore

/// Copied images, shrunk so several can be shown to the model at once.
enum Thumbnail {
    /// Skips any image that can't be read, so ids still line up with what was sent.
    @concurrent static func jpegs(of clips: [Clip]) async -> [(clip: Clip, jpeg: Data)] {
        clips.compactMap { clip in
            guard case .image(let png, _, _) = clip.content, let source = CGImageSourceCreateWithData(png as CFData, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1280,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary),
                  let jpeg = NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else { return nil }
            return (clip, jpeg)
        }
    }
}
