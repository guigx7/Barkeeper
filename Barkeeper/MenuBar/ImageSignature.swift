import CoreGraphics

/// A small version of an item's image, to tell a real change (a badge, another icon) from
/// rendering noise. In color: a red badge is as bright as the gray behind it.
struct ImageSignature: Equatable, Sendable {
    private static let width = 24, height = 12
    private let cells: [UInt8]
    private let aspect: Double

    init?(_ image: CGImage) {
        guard image.width > 0, image.height > 0 else { return nil }
        var pixels = [UInt8](repeating: 128, count: Self.width * Self.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: Self.width, height: Self.height, bitsPerComponent: 8,
                                          bytesPerRow: Self.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            // Mid gray behind, so both white and black glyphs stand out.
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
            return true
        }
        guard drawn else { return nil }
        cells = pixels
        aspect = Double(image.width) / Double(image.height)
    }

    func differs(from other: ImageSignature) -> Bool {
        abs(aspect - other.aspect) > 0.05 || zip(cells, other.cells).contains { abs(Int($0) - Int($1)) > 36 }
    }
}
