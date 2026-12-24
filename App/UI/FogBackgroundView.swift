import SwiftUI

/// Pixelated, ordered-dither fog in four teal shades (160×347, ~10 fps).
struct FogBackgroundView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 0.1)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 56_549) / 9
            if let image = Self.frame(t) {
                Image(decorative: image, scale: 1).interpolation(.none).resizable()
            }
        }
        .background(AppTheme.pageBackground)
        .accessibilityHidden(true)
        .inspectable("Fog background", ["type": "FogBackgroundView", "grid": "160 × 347",
                                        "shades": "4", "rate": "10 fps"])
    }

    private static let bayer: [Double] = (0..<64).map { i in
        let x = i % 8, y = i / 8
        var v = 0
        for bit in 0..<3 {
            let xb = (x >> bit) & 1, yb = (y >> bit) & 1
            v = v * 4 + ((xb ^ yb) * 2 + yb)
        }
        return (Double(v) + 0.5) / 64
    }
    private static let palette: [[UInt8]] = [[9, 26, 30], [16, 39, 43], [25, 56, 60], [38, 77, 80]]

    private static func frame(_ t: Double) -> CGImage? {
        let w = 160, h = 347
        var data = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                var u = Double(x) / 62, v = Double(y) / 62
                u += 0.9 * sin(v * 1.3 + 1 + t) + 0.45 * sin(v * 2.9 + u * 1.1 + 2 - t * 0.7)
                v += 0.8 * sin(u * 1.2 + 3 - t * 0.8) + 0.4 * sin(u * 2.6 + 4 + t * 0.6)
                let n = 0.5 + 0.25 * sin(u * 1.7 + v + 5) + 0.25 * sin(v * 2.1 - u * 0.6 + 6)
                let k = max(0, min(3, Int(n * n * 3.2 + bayer[(y & 7) * 8 + (x & 7)])))
                let i = (y * w + x) * 4
                for c in 0..<3 { data[i + c] = palette[k][c] }
            }
        }
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
