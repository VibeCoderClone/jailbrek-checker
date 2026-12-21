//
//  FogRenderer.swift
//  JailbreakChecker
//
//  Native port of the reference page's "fog" canvas: two animated
//  value-noise fbm layers with domain warping, screen-blended over a
//  near-black base, plus a radial highlight, vignette, and an
//  ordered-dither grain pass.
//
//  Performance model (mirrors the reference page, then tightened):
//    - noise layers are computed at low resolution (width/7 and
//      width/5.2, clamped) and scaled up with smoothing,
//    - the composite runs at device scale capped at 1.75×,
//    - the noise core runs in Float32 (the output is quantized to
//      8 bits per channel, so the Double→Float rounding is invisible)
//      and the per-pixel coordinates are hoisted out of the inner loop,
//    - everything that never changes between frames — the radial
//      highlight, the vignette, and the ordered-dither grain — is
//      baked ONCE per resize into static overlay images and drawn by
//      the view above the animated frame, instead of being re-rasterized
//      into every frame at full device resolution,
//    - the grain tile is baked once per resize instead of per frame.
//
//  The renderer is plain Swift (no SwiftUI imports) so it can run on a
//  background task; only the finished CGImage is published to the UI.
//

import Foundation
import CoreGraphics

final class FogRenderer {

    // MARK: Noise permutation (LCG-seeded, deterministic like the page)

    private let perm: [UInt8]
    /// perm[i] / 255 as Float — the hash chain's terminal lookup, so the
    /// hot loop never converts bytes to floating point.
    private let permFloat: [Float]
    private let colorSpace: CGColorSpace

    /// Serializes buffer (re)configuration against in-flight frame
    /// renders. The render loop runs detached; a rotation triggers
    /// configure() while a frame may still be rendering.
    private let stateLock = NSLock()

    /// Reference seed: 1337.
    init(seed: UInt32 = 1337) {
        var s: UInt32 = seed
        var p = Array(UInt8(0)...UInt8(255)).map { Int($0) }
        for i in stride(from: 255, through: 1, by: -1) {
            s = s &* 1664525 &+ 1013904223
            let r = Double(s) / 4294967296.0
            let j = Int(r * Double(i + 1))
            p.swapAt(i, min(j, i))
        }
        perm = p.map { UInt8($0) }
        permFloat = perm.map { Float($0) * (1.0 / 255.0) }
        colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    @inline(__always)
    private func hash(_ a: Int, _ b: Int, _ c: Int) -> Float {
        // Reference hash chain, computed in Int domain (perm values are
        // bytes; the nested additions index back into the table).
        let i1 = (Int(perm[a & 255]) + b) & 255
        let i2 = (Int(perm[i1]) + c) & 255
        return permFloat[i2]
    }

    /// Quintic smoothstep (reference `fade`).
    @inline(__always)
    private func fade(_ t: Float) -> Float {
        t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// 3D value noise (reference `vn`).
    @inline(__always)
    private func valueNoise(x: Float, y: Float, z: Float) -> Float {
        let xi = Int(floor(x)), yi = Int(floor(y)), zi = Int(floor(z))
        let u = fade(x - Float(xi)), v = fade(y - Float(yi)), w = fade(z - Float(zi))
        let x1 = hash(xi, yi, zi), x2 = hash(xi + 1, yi, zi)
        let x3 = hash(xi, yi + 1, zi), x4 = hash(xi + 1, yi + 1, zi)
        let x5 = hash(xi, yi, zi + 1), x6 = hash(xi + 1, yi, zi + 1)
        let x7 = hash(xi, yi + 1, zi + 1), x8 = hash(xi + 1, yi + 1, zi + 1)
        let a = x1 + (x2 - x1) * u, b = x3 + (x4 - x3) * u
        let c = x5 + (x6 - x5) * u, d = x7 + (x8 - x7) * u
        let e = a + (b - a) * v, f = c + (d - c) * v
        return e + (f - e) * w
    }

    /// Fractal Brownian motion (reference `fbm`).
    @inline(__always)
    private func fbm(x: Float, y: Float, z: Float, octaves: Int) -> Float {
        var value: Float = 0, amplitude: Float = 0.5, total: Float = 0, frequency: Float = 1
        for o in 0..<octaves {
            value += amplitude * valueNoise(x: x * frequency,
                                            y: y * frequency,
                                            z: z * frequency + Float(o) * 23.17)
            total += amplitude
            frequency *= 2.03
            amplitude *= 0.5
        }
        return value / total
    }

    /// Slow sinusoidal drift of the layer origin (reference `wob`).
    private func wob(t: Double, s1: Double, s2: Double, p1: Double, p2: Double) -> Double {
        sin(t * s1 + p1) * 0.6 + sin(t * s2 + p2) * 0.4
    }

    // MARK: Buffers

    private struct Layer {
        let context: CGContext
        let width: Int
        let height: Int
        let data: UnsafeMutableRawPointer
    }

    private var layerA: Layer?
    private var layerB: Layer?
    private var composite: CGContext?
    private var grainImage: CGImage?
    private var atmosphereImage: CGImage?
    private var configuredFor: CGSize = .zero
    private var configuredScale: CGFloat = 0

    private func makeLayer(width: Int, height: Int) -> Layer? {
        guard let ctx = CGContext(data: nil,
                                  width: width,
                                  height: height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        return Layer(context: ctx,
                     width: width,
                     height: height,
                     data: ctx.data!)
    }

    /// (Re)build buffers for a new view size. `pointSize` is the view
    /// size in points; `scale` is the display scale (capped to 1.75
    /// like the reference page's devicePixelRatio clamp). Also (re)bakes
    /// the static overlay images — see staticOverlayImages().
    func configure(pointSize: CGSize, scale: CGFloat) {
        let size = CGSize(width: max(pointSize.width, 2),
                          height: max(pointSize.height, 2))
        stateLock.lock()
        defer { stateLock.unlock() }
        let dpr = min(max(scale, 1), 1.75)
        // Identity includes the effective scale so a scale-only change
        // (view moved to a different display) rebuilds the buffers too.
        if configuredFor == size, configuredScale == dpr, composite != nil { return }
        configuredFor = size
        configuredScale = dpr

        let w = max(2, Int(size.width * dpr))
        let h = max(2, Int(size.height * dpr))

        // Reference buffer sizing: cssW/7 (clamped 64...180) and
        // cssW/5.2 (clamped 80...232).
        let aW = max(64, min(180, Int(size.width / 7)))
        let aH = max(48, Int(Double(aW) * size.height / size.width))
        let bW = max(80, min(232, Int(size.width / 5.2)))
        let bH = max(56, Int(Double(bW) * size.height / size.width))

        layerA = makeLayer(width: aW, height: aH)
        layerB = makeLayer(width: bW, height: bH)
        composite = CGContext(data: nil,
                              width: w,
                              height: h,
                              bitsPerComponent: 8,
                              bytesPerRow: w * 4,
                              space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        grainImage = makeGrainImage(width: w, height: h)
        atmosphereImage = makeAtmosphereImage(width: w, height: h)
    }

    /// The two static overlays that used to be drawn into every frame:
    /// the radial highlight + vignette ("atmosphere") and the
    /// ordered-dither grain. Both are baked once per resize and never
    /// change between frames, so the views stack them ON TOP of the
    /// animated frame as plain layers/images. Source-over compositing is
    /// associative, so fog ⊕ atmosphere ⊕ grain is pixel-identical to the
    /// old single-canvas result.
    func staticOverlayImages() -> (atmosphere: CGImage?, grain: CGImage?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (atmosphereImage, grainImage)
    }

    // MARK: Layer fill (reference `fillLayer`)

    private static let bayer8: [[Float]] = [
        [0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26],
        [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22],
        [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25],
        [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21],
    ].map { row in row.map { Float($0) / 64.0 } }

    private func fillLayer(_ layer: Layer,
                           t: Double,
                           freq: Double,
                           warp: Double,
                           evolve: Double,
                           ox: Double,
                           oy: Double,
                           lo: Double,
                           hi: Double,
                           octaves: Int,
                           red: Double,
                           green: Double,
                           blue: Double,
                           gain: Double) {
        let w = layer.width, h = layer.height
        let ptr = layer.data.assumingMemoryBound(to: UInt8.self)
        let inv = Float(1.0 / (hi - lo))
        let tz = Float(t * evolve)
        let loF = Float(lo)
        let warpF = Float(warp)
        let gainF = Float(gain)
        let rByte = UInt8(max(0, min(255, red)))
        let gByte = UInt8(max(0, min(255, green)))
        let bByte = UInt8(max(0, min(255, blue)))
        let rF = Float(rByte), gF = Float(gByte), bF = Float(bByte)

        // Per-column source coordinates depend only on x, so compute them
        // once per frame instead of once per pixel (3 divisions and a
        // handful of multiplies saved per pixel).
        var nxCol = [Float](repeating: 0, count: w)
        var warpAx = [Float](repeating: 0, count: w)
        var warpBx = [Float](repeating: 0, count: w)
        let wf = Float(w), fF = Float(freq), oxF = Float(ox)
        for x in 0..<w {
            let nx = (Float(x) / wf) * fF + oxF
            nxCol[x] = nx
            warpAx[x] = nx * 0.85 + 11.3
            warpBx[x] = nx * 0.85 + 3.1
        }

        for y in 0..<h {
            let ny = (Float(y) / Float(h)) * fF * 1.35 + Float(oy)
            let nyA = ny * 0.85 + 7.7
            let nyB = ny * 0.85 + 17.9
            let by = y & 7
            let ditherRow = Self.bayer8[by]
            var idx = y * w * 4
            for x in 0..<w {
                let wx = fbm(x: warpAx[x], y: nyA, z: tz, octaves: 2) - 0.5
                let wy = fbm(x: warpBx[x], y: nyB, z: tz + 5.2, octaves: 2) - 0.5
                let v = fbm(x: nxCol[x] + wx * warpF, y: ny + wy * warpF, z: tz, octaves: octaves)

                var a = (v - loF) * inv
                a = max(0, min(1, a))
                a = a * a * (3 - 2 * a)                                   // smoothstep
                a += (ditherRow[x & 7] - 0.5) * 0.14                      // ordered dither
                a = max(0, min(1, a)) * gainF

                let alpha = UInt8(a * 255)
                // Premultiplied buffer: color channels carry alpha.
                ptr[idx] = UInt8(rF * a)
                ptr[idx + 1] = UInt8(gF * a)
                ptr[idx + 2] = UInt8(bF * a)
                ptr[idx + 3] = alpha
                idx += 4
            }
        }
    }

    // MARK: Static overlays (baked once per resize)

    /// Ordered-dither grain tile (reference ordered-dither grain pass).
    private func makeGrainImage(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil,
                                  width: width,
                                  height: height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        guard let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0..<height {
            let by = y & 7
            for x in 0..<width {
                let v = Self.bayer8[by][x & 7] - 0.5
                let alpha = abs(v) * 2 * 38 / 255.0
                let idx = (y * width + x) * 4
                if v > 0 {
                    // White grain (premultiplied with alpha).
                    let a = UInt8(alpha * 255)
                    let wv = UInt8(Double(a))
                    ptr[idx] = wv; ptr[idx + 1] = wv; ptr[idx + 2] = wv
                    ptr[idx + 3] = a
                } else {
                    // Black grain: premultiplied black is all zeros.
                    ptr[idx] = 0; ptr[idx + 1] = 0; ptr[idx + 2] = 0
                    ptr[idx + 3] = UInt8(alpha * 255)
                }
            }
        }
        return ctx.makeImage()
    }

    /// Radial highlight + vignette on a transparent canvas — the two
    /// gradient passes the reference drew over every frame. Identical
    /// geometry and gradients to the original composite passes; drawn by
    /// the view between the fog frame and the grain overlay.
    private func makeAtmosphereImage(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil,
                                  width: width,
                                  height: height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let w = CGFloat(width), h = CGFloat(height)

        // Radial highlight (rgba(122,150,220,0.10) → transparent).
        let highlight = CGGradient(colorSpace: colorSpace,
                                   colorComponents: [122.0 / 255.0, 150.0 / 255.0, 220.0 / 255.0, 0.10,
                                                     122.0 / 255.0, 150.0 / 255.0, 220.0 / 255.0, 0.0],
                                   locations: [0, 1], count: 2)
        if let highlight {
            ctx.drawRadialGradient(highlight,
                                   startCenter: CGPoint(x: w * 0.5, y: h * 0.40),
                                   startRadius: 0,
                                   endCenter: CGPoint(x: w * 0.5, y: h * 0.40),
                                   endRadius: max(w, h) * 0.8,
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        // Vignette (transparent → rgba(0,0,0,0.45)).
        let vignette = CGGradient(colorSpace: colorSpace,
                                  colorComponents: [0, 0, 0, 0,
                                                    0, 0, 0, 0.45],
                                  locations: [0, 1], count: 2)
        if let vignette {
            ctx.drawRadialGradient(vignette,
                                   startCenter: CGPoint(x: w * 0.5, y: h * 0.5),
                                   startRadius: min(w, h) * 0.38,
                                   endCenter: CGPoint(x: w * 0.5, y: h * 0.5),
                                   endRadius: max(w, h) * 0.78,
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return ctx.makeImage()
    }

    // MARK: Frame composition (reference `drawScene`)

    /// Render one frame at logical time `t` (seconds): the near-black
    /// base, the two animated noise layers and the depth haze. The
    /// static highlight/vignette/grain are NOT included — the views stack
    /// staticOverlayImages() above this frame, which keeps them out of
    /// the per-frame raster work. Returns the composited image, or nil
    /// while buffers are unavailable.
    func renderFrame(time t: Double) -> CGImage? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let a = layerA, let b = layerB, let canvas = composite else {
            return nil
        }

        // Layer origins drift (reference renderFog).
        let oxa = wob(t: t, s1: 0.013, s2: 0.021, p1: 1.7, p2: 4.2) * 4.5
        let oya = wob(t: t, s1: 0.011, s2: 0.019, p1: 3.1, p2: 0.6) * 3.5
        fillLayer(a, t: t, freq: 2.3, warp: 1.10, evolve: 0.050,
                  ox: oxa, oy: oya, lo: 0.26, hi: 0.74, octaves: 3,
                  red: 88, green: 116, blue: 205, gain: 0.92)

        let oxb = wob(t: t, s1: 0.023, s2: 0.037, p1: 0.9, p2: 5.1) * 6
        let oyb = wob(t: t, s1: 0.029, s2: 0.043, p1: 2.2, p2: 1.9) * 5
        fillLayer(b, t: t, freq: 4.8, warp: 1.80, evolve: 0.090,
                  ox: oxb, oy: oyb, lo: 0.44, hi: 0.82, octaves: 4,
                  red: 140, green: 166, blue: 236, gain: 0.60)

        let w = CGFloat(canvas.width), h = CGFloat(canvas.height)

        // Base fill: #0B1226 (icon navy — the current theme; the
        // reference page's original #04060b was replaced by the blue
        // theme). Components: 0x0B, 0x12, 0x26 over 255.
        if let baseColor = CGColor(colorSpace: colorSpace,
                                   components: [0.0431, 0.0706, 0.1490, 1]) {
            canvas.setFillColor(baseColor)
        }
        canvas.setBlendMode(.normal)
        canvas.fill(CGRect(x: 0, y: 0, width: w, height: h))

        guard let aImage = a.context.makeImage(),
              let bImage = b.context.makeImage() else { return nil }

        // Layer A at 95% alpha.
        canvas.setBlendMode(.normal)
        canvas.setAlpha(0.95)
        canvas.draw(aImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Layer B screen-blended at 45%.
        canvas.setBlendMode(.screen)
        canvas.setAlpha(0.45)
        canvas.draw(bImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Depth haze: layer A offset and slightly zoomed, screen 20%.
        canvas.setAlpha(0.20)
        canvas.draw(aImage,
                    in: CGRect(x: -w * 0.07, y: -h * 0.05,
                               width: w * 1.14, height: h * 1.12))
        canvas.setBlendMode(.normal)
        canvas.setAlpha(1)

        return canvas.makeImage()
    }
}
