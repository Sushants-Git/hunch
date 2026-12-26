import AppKit
import HunchCore

enum Thumbnail {
    /// Skips any image that can't be read. The caller must number the clips returned here, not the ones passed in.
    @concurrent static func jpegs(of clips: [Clip]) async -> [(clip: Clip, jpeg: Data)] {
        clips.compactMap { clip in
            guard case .image(let png, _, _) = clip.content, let source = CGImageSourceCreateWithData(png as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1280,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary),
                  let jpeg = NSBitmapImageRep(cgImage: thumbnail)
                      .representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else { return nil }
            return (clip, jpeg)
        }
    }
}
