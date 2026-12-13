import CoreGraphics
import CoreVideo
import ImageIO
import UIKit

/// Reads brightness (luma 0...1) from an image, addressed in upright normalized coordinates.
protocol LumaSampler {
    func meanLuma(inUpright rect: CGRect) -> Double
    /// Mean, share of near-white samples, share of near-black samples.
    func globalStats() -> (mean: Double, high: Double, low: Double)
}

/// Samples a camera buffer. The caller must lock the buffer's base address for the sampler's lifetime.
final class PixelBufferLumaSampler: LumaSampler {
    private let base: UnsafeMutablePointer<UInt8>
    private let width: Int
    private let height: Int
    private let rowBytes: Int
    /// 1 for a planar luma plane; 4 for BGRA.
    private let bytesPerPixel: Int
    private let orientation: CGImagePropertyOrientation

    init?(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        self.orientation = orientation
        if CVPixelBufferIsPlanar(pixelBuffer) {
            guard let address = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
            base = address.assumingMemoryBound(to: UInt8.self)
            width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
            height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
            rowBytes = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            bytesPerPixel = 1
        } else {
            guard let address = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
            base = address.assumingMemoryBound(to: UInt8.self)
            width = CVPixelBufferGetWidth(pixelBuffer)
            height = CVPixelBufferGetHeight(pixelBuffer)
            rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
            bytesPerPixel = 4
        }
        if width == 0 || height == 0 { return nil }
    }

    private func luma(x: Int, y: Int) -> Int {
        let p = base + y * rowBytes + x * bytesPerPixel
        if bytesPerPixel == 1 { return Int(p[0]) }
        // BGRA
        return (Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8
    }

    func meanLuma(inUpright rect: CGRect) -> Double {
        let stored = NormalizedGeometry.mapRect(rect) { NormalizedGeometry.storedFromUpright($0, orientation) }
        let clipped = stored.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return 0 }
        let x0 = Int(clipped.minX * CGFloat(width)), x1 = max(x0 + 1, Int(clipped.maxX * CGFloat(width)))
        let y0 = Int(clipped.minY * CGFloat(height)), y1 = max(y0 + 1, Int(clipped.maxY * CGFloat(height)))
        let step = max(1, min(x1 - x0, y1 - y0) / 24)
        var sum = 0, count = 0
        var y = y0
        while y < min(y1, height) {
            var x = x0
            while x < min(x1, width) {
                sum += luma(x: x, y: y)
                count += 1
                x += step
            }
            y += step
        }
        return count == 0 ? 0 : Double(sum) / Double(count) / 255.0
    }

    func globalStats() -> (mean: Double, high: Double, low: Double) {
        let step = max(1, min(width, height) / 60)
        var sum = 0, count = 0, high = 0, low = 0
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let v = luma(x: x, y: y)
                sum += v
                count += 1
                if v >= 248 { high += 1 }
                if v <= 8 { low += 1 }
                x += step
            }
            y += step
        }
        guard count > 0 else { return (0, 0, 0) }
        return (Double(sum) / Double(count) / 255.0, Double(high) / Double(count), Double(low) / Double(count))
    }
}

/// Samples a still photo, redrawn upright into a small grayscale bitmap.
final class GrayImageLumaSampler: LumaSampler {
    private let pixels: [UInt8]
    private let width: Int
    private let height: Int

    init?(image: UIImage, maxSide: CGFloat = 360) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let w = max(1, Int(size.width * scale)), h = max(1, Int(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        guard let cg = upright.cgImage else { return nil }
        var buffer = [UInt8](repeating: 0, count: w * h)
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        pixels = buffer
        width = w
        height = h
    }

    func meanLuma(inUpright rect: CGRect) -> Double {
        let clipped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return 0 }
        let x0 = Int(clipped.minX * CGFloat(width)), x1 = max(x0 + 1, Int(clipped.maxX * CGFloat(width)))
        let y0 = Int(clipped.minY * CGFloat(height)), y1 = max(y0 + 1, Int(clipped.maxY * CGFloat(height)))
        var sum = 0, count = 0
        for y in y0..<min(y1, height) {
            for x in x0..<min(x1, width) {
                sum += Int(pixels[y * width + x])
                count += 1
            }
        }
        return count == 0 ? 0 : Double(sum) / Double(count) / 255.0
    }

    func globalStats() -> (mean: Double, high: Double, low: Double) {
        guard !pixels.isEmpty else { return (0, 0, 0) }
        var sum = 0, high = 0, low = 0
        for v in pixels {
            sum += Int(v)
            if v >= 248 { high += 1 }
            if v <= 8 { low += 1 }
        }
        let n = Double(pixels.count)
        return (Double(sum) / n / 255.0, Double(high) / n, Double(low) / n)
    }
}
