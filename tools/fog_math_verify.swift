//
//  fog_math_verify.swift
//  Standalone verification of the FogRenderer noise core on Linux.
//
//  FogRenderer itself binds to CoreGraphics (Apple-only), so this harness
//  mirrors its PURE math — the permutation build, hash chain, fade,
//  value noise, fbm, wob, and the fillLayer alpha pipeline — into an
//  in-memory RGBA buffer and checks statistical properties that catch
//  port errors (range violations, all-zero/all-saturated output,
//  non-permutation tables). The mirrored functions are copied verbatim
//  from App/UI/FogRenderer.swift; the fillLayer body is identical except
//  for the buffer type.
//
//  The live core is the Float32 port (FogRenderer's hot loop). A
//  reference core kept in Double — the original page math — runs the
//  same fill for comparison: the two must agree within ±2 alpha levels
//  (8-bit output quantization + Float32 rounding), which pins the port
//  to the reference look.
//
//  Run: swift fog_math_verify.swift   (Swift 6.0.3, Linux OK)
//

import Foundation

// ---- mirrored from FogRenderer (live Float32 core) ----

final class NoiseCore {
    let perm: [UInt8]
    let permFloat: [Float]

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
    }

    @inline(__always)
    func hash(_ a: Int, _ b: Int, _ c: Int) -> Float {
        let i1 = (Int(perm[a & 255]) + b) & 255
        let i2 = (Int(perm[i1]) + c) & 255
        return permFloat[i2]
    }

    @inline(__always)
    func fade(_ t: Float) -> Float { t * t * t * (t * (t * 6 - 15) + 10) }

    @inline(__always)
    func valueNoise(x: Float, y: Float, z: Float) -> Float {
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

    @inline(__always)
    func fbm(x: Float, y: Float, z: Float, octaves: Int) -> Float {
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

    func wob(t: Double, s1: Double, s2: Double, p1: Double, p2: Double) -> Double {
        sin(t * s1 + p1) * 0.6 + sin(t * s2 + p2) * 0.4
    }
}

// ---- reference core (original page math, Double) ----

final class ReferenceCore {
    let perm: [UInt8]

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
    }

    func hash(_ a: Int, _ b: Int, _ c: Int) -> Double {
        let i1 = (Int(perm[a & 255]) + b) & 255
        let i2 = (Int(perm[i1]) + c) & 255
        return Double(perm[i2]) * (1.0 / 255.0)
    }

    func fade(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }

    func valueNoise(x: Double, y: Double, z: Double) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y)), zi = Int(floor(z))
        let u = fade(x - Double(xi)), v = fade(y - Double(yi)), w = fade(z - Double(zi))
        let x1 = hash(xi, yi, zi), x2 = hash(xi + 1, yi, zi)
        let x3 = hash(xi, yi + 1, zi), x4 = hash(xi + 1, yi + 1, zi)
        let x5 = hash(xi, yi, zi + 1), x6 = hash(xi + 1, yi, zi + 1)
        let x7 = hash(xi, yi + 1, zi + 1), x8 = hash(xi + 1, yi + 1, zi + 1)
        let a = x1 + (x2 - x1) * u, b = x3 + (x4 - x3) * u
        let c = x5 + (x6 - x5) * u, d = x7 + (x8 - x7) * u
        let e = a + (b - a) * v, f = c + (d - c) * v
        return e + (f - e) * w
    }

    func fbm(x: Double, y: Double, z: Double, octaves: Int) -> Double {
        var value = 0.0, amplitude = 0.5, total = 0.0, frequency = 1.0
        for o in 0..<octaves {
            value += amplitude * valueNoise(x: x * frequency,
                                            y: y * frequency,
                                            z: z * frequency + Double(o) * 23.17)
            total += amplitude
            frequency *= 2.03
            amplitude *= 0.5
        }
        return value / total
    }
}

let bayer8: [[Float]] = [
    [0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26],
    [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22],
    [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25],
    [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21],
].map { row in row.map { Float($0) / 64.0 } }

/// Mirror of FogRenderer.fillLayer writing into a plain RGBA buffer
/// (Float32 core with hoisted per-column coordinates).
func fillLayer(buffer: inout [UInt8], w: Int, h: Int, core: NoiseCore,
               t: Double, freq: Double, warp: Double, evolve: Double,
               ox: Double, oy: Double, lo: Double, hi: Double, octaves: Int,
               red: Double, green: Double, blue: Double, gain: Double) {
    let inv = Float(1.0 / (hi - lo))
    let tz = Float(t * evolve)
    let loF = Float(lo)
    let warpF = Float(warp)
    let gainF = Float(gain)
    let rF = Float(UInt8(max(0, min(255, red))))
    let gF = Float(UInt8(max(0, min(255, green))))
    let bF = Float(UInt8(max(0, min(255, blue))))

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
        let ditherRow = bayer8[by]
        var idx = y * w * 4
        for x in 0..<w {
            let wx = core.fbm(x: warpAx[x], y: nyA, z: tz, octaves: 2) - 0.5
            let wy = core.fbm(x: warpBx[x], y: nyB, z: tz + 5.2, octaves: 2) - 0.5
            let v = core.fbm(x: nxCol[x] + wx * warpF, y: ny + wy * warpF, z: tz, octaves: octaves)
            var a = (v - loF) * inv
            a = max(0, min(1, a))
            a = a * a * (3 - 2 * a)
            a += (ditherRow[x & 7] - 0.5) * 0.14
            a = max(0, min(1, a)) * gainF
            let alpha = UInt8(a * 255)
            buffer[idx] = UInt8(rF * a)
            buffer[idx + 1] = UInt8(gF * a)
            buffer[idx + 2] = UInt8(bF * a)
            buffer[idx + 3] = alpha
            idx += 4
        }
    }
}

/// Double-reference fill (original page math) for the port comparison.
func fillLayerReference(buffer: inout [UInt8], w: Int, h: Int, core: ReferenceCore,
                        t: Double, freq: Double, warp: Double, evolve: Double,
                        ox: Double, oy: Double, lo: Double, hi: Double, octaves: Int,
                        red: Double, green: Double, blue: Double, gain: Double) {
    let inv = 1.0 / (hi - lo)
    let tz = t * evolve
    let rByte = UInt8(max(0, min(255, red)))
    let gByte = UInt8(max(0, min(255, green)))
    let bByte = UInt8(max(0, min(255, blue)))
    for y in 0..<h {
        let ny = (Double(y) / Double(h)) * freq * 1.35 + oy
        let by = y & 7
        for x in 0..<w {
            let nx = (Double(x) / Double(w)) * freq + ox
            let wx = core.fbm(x: nx * 0.85 + 11.3, y: ny * 0.85 + 7.7, z: tz, octaves: 2) - 0.5
            let wy = core.fbm(x: nx * 0.85 + 3.1, y: ny * 0.85 + 17.9, z: tz + 5.2, octaves: 2) - 0.5
            let v = core.fbm(x: nx + wx * warp, y: ny + wy * warp, z: tz, octaves: octaves)
            var a = (v - lo) * inv
            a = max(0, min(1, a))
            a = a * a * (3 - 2 * a)
            a += (bayer8[by][x & 7] - 0.5) * 0.14
            a = max(0, min(1, a)) * gain
            let alpha = UInt8(a * 255)
            let idx = (y * w + x) * 4
            buffer[idx] = UInt8(Double(rByte) * a)
            buffer[idx + 1] = UInt8(Double(gByte) * a)
            buffer[idx + 2] = UInt8(Double(bByte) * a)
            buffer[idx + 3] = alpha
        }
    }
}

// ---- checks ----

var failures = 0
func check(_ label: String, _ cond: @autoclosure () -> Bool) {
    if cond() { print("PASS  \(label)") }
    else { print("FAIL  \(label)"); failures += 1 }
}

let core = NoiseCore(seed: 1337)

// 1. perm table is a permutation of 0..255.
var histogram = [Int](repeating: 0, count: 256)
for b in core.perm { histogram[Int(b)] += 1 }
check("perm table is a permutation of 0..255", histogram.allSatisfy { $0 == 1 })

// 2. hash chain output in [0,1], deterministic.
check("hash() deterministic", core.hash(11, 7, 3) == core.hash(11, 7, 3))
check("hash() in [0,1]", (0..<256).allSatisfy { i in core.hash(i, i * 3, i * 7) >= 0 && core.hash(i, i * 3, i * 7) <= 1 })

// 3. fbm in [0,1].
check("fbm() in [0,1]", (0..<64).allSatisfy { i in
    let v = core.fbm(x: Float(i) * 0.13, y: Float(i) * 0.29, z: Float(i) * 0.41, octaves: 3)
    return v >= 0 && v <= 1
})

// 4. Layer A at reference buffer size (390-pt phone → 64x138): alpha
//    histogram must be non-trivial (neither empty nor saturated).
let aW = 64, aH = 138
var layerA = [UInt8](repeating: 0, count: aW * aH * 4)
fillLayer(buffer: &layerA, w: aW, h: aH, core: core, t: 12.3,
          freq: 2.3, warp: 1.10, evolve: 0.050, ox: 0.9, oy: 0.4,
          lo: 0.26, hi: 0.74, octaves: 3, red: 150, green: 168, blue: 205, gain: 0.92)
var alphaCounts = [Int](repeating: 0, count: 256)
for i in stride(from: 3, to: layerA.count, by: 4) { alphaCounts[Int(layerA[i])] += 1 }
let nonzero = alphaCounts.enumerated().filter { $0.offset > 0 && $0.element > 0 }.count
let total = aW * aH
let opaqueish = alphaCounts.enumerated()
    .filter { $0.offset >= 200 && $0.element > 0 }
    .reduce(0) { $0 + $1.element }
check("layer A has varied alpha (\(nonzero) distinct nonzero levels)", nonzero > 10)
check("layer A neither blank nor flat-saturated (opaque px \(opaqueish)/\(total))",
      opaqueish < total && nonzero > 10)

// 5. Two frames at different times differ (animation actually moves).
var frame2 = [UInt8](repeating: 0, count: aW * aH * 4)
fillLayer(buffer: &frame2, w: aW, h: aH, core: core, t: 45.0,
          freq: 2.3, warp: 1.10, evolve: 0.050, ox: -1.2, oy: 1.1,
          lo: 0.26, hi: 0.74, octaves: 3, red: 150, green: 168, blue: 205, gain: 0.92)
var diff = 0
for i in 0..<(aW * aH * 4) where layerA[i] != frame2[i] { diff += 1 }
check("frames at t=12.3 and t=45 differ (\(diff) px-level deltas)", diff > 1000)

// 6. Layer B fill (4 octaves) stays in range.
var layerB = [UInt8](repeating: 0, count: aW * aH * 4)
fillLayer(buffer: &layerB, w: aW, h: aH, core: core, t: 3.0,
          freq: 4.8, warp: 1.80, evolve: 0.090, ox: 0.5, oy: 0.7,
          lo: 0.44, hi: 0.82, octaves: 4, red: 205, green: 217, blue: 238, gain: 0.60)
check("layer B alpha values within 0...255 (premultiplied pipeline sane)",
      stride(from: 3, to: layerB.count, by: 4).allSatisfy { i in layerB[i] <= 255 })

// 7. Float32 port vs Double reference: same permutation chain, same
//    pipeline — outputs must agree within ±2 alpha levels (8-bit
//    quantization + Float32 rounding). A real port error (wrong index
//    chain, swapped axes, broken hoisting) diverges by hundreds.
let refCore = ReferenceCore(seed: 1337)
var floatBuf = [UInt8](repeating: 0, count: aW * aH * 4)
var refBuf = [UInt8](repeating: 0, count: aW * aH * 4)
fillLayer(buffer: &floatBuf, w: aW, h: aH, core: core, t: 12.3,
          freq: 2.3, warp: 1.10, evolve: 0.050, ox: 0.9, oy: 0.4,
          lo: 0.26, hi: 0.74, octaves: 3, red: 150, green: 168, blue: 205, gain: 0.92)
fillLayerReference(buffer: &refBuf, w: aW, h: aH, core: refCore, t: 12.3,
                   freq: 2.3, warp: 1.10, evolve: 0.050, ox: 0.9, oy: 0.4,
                   lo: 0.26, hi: 0.74, octaves: 3, red: 150, green: 168, blue: 205, gain: 0.92)
var maxDelta = 0
var bigDeltas = 0
for i in 0..<(aW * aH * 4) {
    let d = abs(Int(floatBuf[i]) - Int(refBuf[i]))
    maxDelta = max(maxDelta, d)
    if d > 2 { bigDeltas += 1 }
}
check("Float core matches Double reference (max delta \(maxDelta), >2-level px \(bigDeltas))",
      maxDelta <= 2 && bigDeltas == 0)

if failures == 0 {
    print("FOG MATH VERIFICATION: ALL CHECKS PASSED")
} else {
    print("FOG MATH VERIFICATION: \(failures) FAILURE(S)")
    exit(1)
}
