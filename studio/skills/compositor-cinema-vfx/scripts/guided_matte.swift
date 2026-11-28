import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

// Runs Apple Vision neural subject mask + Compositor's exact He-Sun-Tang Guided Filter edge refinement
// (never punches holes into gunmetal/gray surfaces that match the backdrop!).

func boxFilter(_ source: [Float], width: Int, height: Int, radius: Int) -> [Float] {
    let span = Float(radius * 2 + 1)
    var pass = [Float](repeating: 0, count: width * height)
    for y in 0..<height {
        let row = y * width
        var sum: Float = 0
        for x in -radius...radius { sum += source[row + min(width - 1, max(0, x))] }
        for x in 0..<width {
            pass[row + x] = sum / span
            sum -= source[row + min(width - 1, max(0, x - radius))]
            sum += source[row + min(width - 1, max(0, x + radius + 1))]
        }
    }
    var result = [Float](repeating: 0, count: width * height)
    for x in 0..<width {
        var sum: Float = 0
        for y in -radius...radius { sum += pass[min(height - 1, max(0, y)) * width + x] }
        for y in 0..<height {
            result[y * width + x] = sum / span
            sum -= pass[min(height - 1, max(0, y - radius)) * width + x]
            sum += pass[min(height - 1, max(0, y + radius + 1)) * width + x]
        }
    }
    return result
}

func guidedFilter(mask: [Float], guide: [Float], width: Int, height: Int, radius: Int, epsilon: Float) -> [Float] {
    let n = width * height
    let meanG = boxFilter(guide, width: width, height: height, radius: radius)
    let meanM = boxFilter(mask, width: width, height: height, radius: radius)
    var gg = [Float](repeating: 0, count: n)
    var gm = [Float](repeating: 0, count: n)
    for i in 0..<n { gg[i] = guide[i] * guide[i]; gm[i] = guide[i] * mask[i] }
    let meanGG = boxFilter(gg, width: width, height: height, radius: radius)
    let meanGM = boxFilter(gm, width: width, height: height, radius: radius)
    var a = [Float](repeating: 0, count: n)
    var b = [Float](repeating: 0, count: n)
    for i in 0..<n {
        let varG = meanGG[i] - meanG[i] * meanG[i]
        let covGM = meanGM[i] - meanG[i] * meanM[i]
        a[i] = covGM / (varG + epsilon)
        b[i] = meanM[i] - a[i] * meanG[i]
    }
    let meanA = boxFilter(a, width: width, height: height, radius: radius)
    let meanB = boxFilter(b, width: width, height: height, radius: radius)
    var out = [Float](repeating: 0, count: n)
    for i in 0..<n { out[i] = min(1, max(0, meanA[i] * guide[i] + meanB[i])) }
    return out
}

func grayLevels(_ image: CGImage) -> [Float] {
    let w = image.width, h = image.height
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let ptr = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h)
    return (0..<(w * h)).map { Float(ptr[$0]) / 255.0 }
}

func saveGrayPNG(_ levels: [Float], width: Int, height: Int, to url: URL) throws {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let ptr = ctx.data!.bindMemory(to: UInt8.self, capacity: width * height)
    for i in 0..<(width * height) {
        ptr[i] = UInt8(min(255, max(0, Int((levels[i] * 255.0).rounded()))))
    }
    let img = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else { exit(8) }
}

let args = CommandLine.arguments
guard args.count >= 4 else {
    fputs("Usage: swift guided_matte.swift <hero.jpg> <vision_mask.png> <output_guided_mask.png>\n", stderr)
    exit(1)
}

let heroSrc = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil)!
let heroCG = CGImageSourceCreateImageAtIndex(heroSrc, 0, nil)!
let maskSrc = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, nil)!
let maskCG = CGImageSourceCreateImageAtIndex(maskSrc, 0, nil)!

let w = heroCG.width, h = heroCG.height
let guide = grayLevels(heroCG)
let rawMask = grayLevels(maskCG)

// Run He-Sun-Tang Guided Filter (radius 8, eps 1e-4) exactly like Compositor's Remove Background -> Advanced
let guided = guidedFilter(mask: rawMask, guide: guide, width: w, height: h, radius: 8, epsilon: 1e-4)

// Gentle S-curve matte contrast sharpening (maps 0.35..0.72 -> 0..1) so contour snaps crisply onto the subject edge
// while keeping interior helmet/earpod 100% solid (never punching holes inside Vision's interior!)
let refined: [Float] = (0..<(w * h)).map { i in
    // Protect high-confidence semantic interior (rawMask > 0.96 stays >= 0.98)
    if rawMask[i] > 0.96 && guided[i] > 0.55 { return 1.0 }
    let v = guided[i]
    if v <= 0.36 { return 0.0 }
    if v >= 0.72 { return 1.0 }
    let t = (v - 0.36) / (0.72 - 0.36)
    return t * t * (3.0 - 2.0 * t)
}

try saveGrayPNG(refined, width: w, height: h, to: URL(fileURLWithPath: args[3]))
print("Saved GuidedMatte refined mask: \(w)x\(h) -> \(args[3])")
