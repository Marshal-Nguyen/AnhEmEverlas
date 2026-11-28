import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Native Apple Silicon ColorSync CMYK Engine for POD & Print Production
// Performs exact ICC profile conversion (Relative Colorimetric), Soft-Proofing,
// Out-of-Gamut Warning, Total Ink Coverage (TAC %) analysis, Black-Lock / TAC cap,
// and exports 300 DPI CMYK TIFF (LZW), CMYK PDF, and Gamut-Safe sRGB PNG.

struct Metrics: Encodable {
    let profileName: String
    let width: Int
    let height: Int
    let dpi: Double
    let physicalWidthInches: Double
    let physicalHeightInches: Double
    let outOfGamutPercent: Double
    let maxTacPercent: Double
    let meanTacPercent: Double
    let over280Percent: Double
    let over300Percent: Double
    let tacLimit: Double
    let blackLockEnabled: Bool
    let outputs: [String: String]
}

func savePNG(_ image: CGImage, to path: String, dpi: Double) throws {
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "cmyk", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create PNG destination"])
    }
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "cmyk", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
    }
}

func saveCMYKTIFF(_ image: CGImage, to path: String, dpi: Double) throws {
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil) else {
        throw NSError(domain: "cmyk", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot create TIFF destination"])
    }
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5], // LZW lossless
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "cmyk", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize TIFF"])
    }
}

func saveCMYKPDF(_ image: CGImage, to path: String, dpi: Double) throws {
    let url = URL(fileURLWithPath: path)
    let ptsPerPx = 72.0 / max(1.0, dpi)
    var mediaBox = CGRect(x: 0, y: 0, width: Double(image.width) * ptsPerPx, height: Double(image.height) * ptsPerPx)
    guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
        throw NSError(domain: "cmyk", code: 5, userInfo: [NSLocalizedDescriptionKey: "Cannot create PDF context"])
    }
    ctx.beginPDFPage(nil)
    ctx.draw(image, in: mediaBox)
    ctx.endPDFPage()
    ctx.closePDF()
}

let args = CommandLine.arguments
guard args.count >= 5 else {
    fputs("Usage: swift cmyk_engine.swift <input> <profile.icc> <out_dir> <dpi> [tac_limit] [black_lock:0|1]\n", stderr)
    exit(1)
}

let inputPath = args[1]
let iccPath = args[2]
let outDir = args[3]
let dpi = Double(args[4]) ?? 300.0
let tacLimit = args.count >= 6 ? (Double(args[5]) ?? 300.0) : 300.0
let blackLock = args.count >= 7 ? (args[6] == "1") : true

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: inputPath) as CFURL, nil),
      let srcImg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Failed to load input image: \(inputPath)\n", stderr)
    exit(2)
}

let iccData = try Data(contentsOf: URL(fileURLWithPath: iccPath))
guard let cmykSpace = CGColorSpace(iccData: iccData as CFData), cmykSpace.model == .cmyk else {
    fputs("Invalid CMYK ICC profile: \(iccPath)\n", stderr)
    exit(3)
}

let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let w = srcImg.width
let h = srcImg.height
let count = w * h
let bounds = CGRect(x: 0, y: 0, width: w, height: h)

// 1. Decode original sRGB RGBA (keeping alpha for transparent POD output)
let origCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
origCtx.clear(bounds)
origCtx.draw(srcImg, in: bounds)
let origRGBA = origCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

// 2. Flatten over pure white matte in sRGB (required for CMYK separation)
let flatCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: srgbSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
flatCtx.setFillColor(CGColor(colorSpace: srgbSpace, components: [1, 1, 1, 1])!)
flatCtx.fill(bounds)
flatCtx.draw(srcImg, in: bounds)
let flatImg = flatCtx.makeImage()!
let flatRGB = flatCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

// 3. Separate sRGB -> 4-channel CMYK using exact ICC Profile (Relative Colorimetric)
let cmykCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: cmykSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
cmykCtx.setRenderingIntent(.relativeColorimetric)
cmykCtx.draw(flatImg, in: bounds)
let inkPtr = cmykCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

// 4. Analyze Total Ink Coverage (TAC %) & build TAC Heatmap + optional Black-Lock & TAC Cap
let tacHeatCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                           space: srgbSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let tacHeatPtr = tacHeatCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

var maxTac: Double = 0
var sumTac: Double = 0
var activePixels = 0
var over280 = 0
var over300 = 0

for i in 0..<count {
    let idx = i * 4
    let alpha = origRGBA[idx + 3]
    let c = Double(inkPtr[idx]) / 255.0 * 100.0
    let m = Double(inkPtr[idx + 1]) / 255.0 * 100.0
    let y = Double(inkPtr[idx + 2]) / 255.0 * 100.0
    let k = Double(inkPtr[idx + 3]) / 255.0 * 100.0
    let tac = c + m + y + k

    if alpha > 16 {
        activePixels += 1
        sumTac += tac
        if tac > maxTac { maxTac = tac }
        if tac > 280.0 { over280 += 1 }
        if tac > 300.0 { over300 += 1 }
    }

    // False-color TAC heatmap
    if alpha <= 16 {
        tacHeatPtr[idx] = 18; tacHeatPtr[idx + 1] = 22; tacHeatPtr[idx + 2] = 28; tacHeatPtr[idx + 3] = 255
    } else if tac <= 180 {
        let t = tac / 180.0
        tacHeatPtr[idx] = UInt8(22 + 20 * t); tacHeatPtr[idx + 1] = UInt8(45 + 95 * t); tacHeatPtr[idx + 2] = UInt8(75 + 45 * t); tacHeatPtr[idx + 3] = 255
    } else if tac <= 240 {
        tacHeatPtr[idx] = 46; tacHeatPtr[idx + 1] = 196; tacHeatPtr[idx + 2] = 116; tacHeatPtr[idx + 3] = 255
    } else if tac <= 280 {
        tacHeatPtr[idx] = 246; tacHeatPtr[idx + 1] = 204; tacHeatPtr[idx + 2] = 64; tacHeatPtr[idx + 3] = 255
    } else if tac <= 300 {
        tacHeatPtr[idx] = 255; tacHeatPtr[idx + 1] = 132; tacHeatPtr[idx + 2] = 36; tacHeatPtr[idx + 3] = 255
    } else {
        tacHeatPtr[idx] = 255; tacHeatPtr[idx + 1] = 36; tacHeatPtr[idx + 2] = 68; tacHeatPtr[idx + 3] = 255
    }

    // Optional clean Black-Lock & TAC Safety Cap on exported CMYK ink channels
    if blackLock && alpha > 220 {
        let r0 = Int(flatRGB[idx]), g0 = Int(flatRGB[idx + 1]), b0 = Int(flatRGB[idx + 2])
        let maxC = max(r0, max(g0, b0)), minC = min(r0, min(g0, b0))
        // Pure neutral dark black -> lock to crisp Rich Black (40C 30M 30Y 100K = 200% TAC) or Pure Black (0/0/0/100K)
        if maxC <= 12 && (maxC - minC) <= 4 {
            inkPtr[idx] = UInt8(0.35 * 255)
            inkPtr[idx + 1] = UInt8(0.28 * 255)
            inkPtr[idx + 2] = UInt8(0.28 * 255)
            inkPtr[idx + 3] = 255
        } else if tac > tacLimit && tac > 0 {
            // Proportionally scale CMY under K so total ink strictly obeys TAC limit!
            let remain = max(0.0, tacLimit - k)
            let cmySum = c + m + y
            if cmySum > 0.01 {
                let scale = min(1.0, remain / cmySum)
                inkPtr[idx] = UInt8(min(255, max(0, Int((c * scale / 100.0 * 255.0).rounded()))))
                inkPtr[idx + 1] = UInt8(min(255, max(0, Int((m * scale / 100.0 * 255.0).rounded()))))
                inkPtr[idx + 2] = UInt8(min(255, max(0, Int((y * scale / 100.0 * 255.0).rounded()))))
            }
        }
    }
}

let cmykExportImg = cmykCtx.makeImage()!

// 5. Soft-Proof back to sRGB (exact round-trip preview of how CMYK prints)
let proofCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                         space: srgbSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
proofCtx.setRenderingIntent(.relativeColorimetric)
proofCtx.draw(cmykExportImg, in: bounds)
let proofImg = proofCtx.makeImage()!
let proofPtr = proofCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

// 6. Compute Out-of-Gamut Warning Map & Gamut-Safe Transparent sRGB PNG
let gamutCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                         space: srgbSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let gamutPtr = gamutCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

let safePngCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                           space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let safePngPtr = safePngCtx.data!.bindMemory(to: UInt8.self, capacity: count * 4)

var oogCount = 0
for i in 0..<count {
    let idx = i * 4
    let alpha = origRGBA[idx + 3]
    let r0 = Int(flatRGB[idx]), g0 = Int(flatRGB[idx + 1]), b0 = Int(flatRGB[idx + 2])
    let r1 = Int(proofPtr[idx]), g1 = Int(proofPtr[idx + 1]), b1 = Int(proofPtr[idx + 2])
    let delta = max(abs(r1 - r0), max(abs(g1 - g0), abs(b1 - b0)))
    let isOOG = alpha > 16 && delta > 12

    if isOOG {
        oogCount += 1
        // Highlight Out-of-Gamut pixels in unmistakable vivid magenta-pink
        gamutPtr[idx] = 255; gamutPtr[idx + 1] = 40; gamutPtr[idx + 2] = 190; gamutPtr[idx + 3] = 255
    } else {
        // Dimmed grayscale context so OOG zones pop immediately
        let gray = UInt8((0.299 * Double(r1) + 0.587 * Double(g1) + 0.114 * Double(b1)) * 0.52)
        gamutPtr[idx] = gray; gamutPtr[idx + 1] = gray; gamutPtr[idx + 2] = gray; gamutPtr[idx + 3] = 255
    }

    // Gamut-safe RGB PNG (preserves original alpha channel cleanly for DTG/DTF!)
    let af = Double(alpha) / 255.0
    safePngPtr[idx] = UInt8(min(255, max(0, Int((Double(r1) * af).rounded()))))
    safePngPtr[idx + 1] = UInt8(min(255, max(0, Int((Double(g1) * af).rounded()))))
    safePngPtr[idx + 2] = UInt8(min(255, max(0, Int((Double(b1) * af).rounded()))))
    safePngPtr[idx + 3] = alpha
}

let softProofPath = (outDir as NSString).appendingPathComponent("soft_proof.png")
let gamutWarnPath = (outDir as NSString).appendingPathComponent("gamut_warning.png")
let tacHeatPath = (outDir as NSString).appendingPathComponent("tac_heatmap.png")
let cmykTiffPath = (outDir as NSString).appendingPathComponent("print_cmyk_300dpi.tif")
let cmykPdfPath = (outDir as NSString).appendingPathComponent("print_cmyk_300dpi.pdf")
let gamutSafePngPath = (outDir as NSString).appendingPathComponent("gamut_safe_srgb_300dpi.png")

try savePNG(proofImg, to: softProofPath, dpi: dpi)
try savePNG(gamutCtx.makeImage()!, to: gamutWarnPath, dpi: dpi)
try savePNG(tacHeatCtx.makeImage()!, to: tacHeatPath, dpi: dpi)
try saveCMYKTIFF(cmykExportImg, to: cmykTiffPath, dpi: dpi)
try saveCMYKPDF(cmykExportImg, to: cmykPdfPath, dpi: dpi)
try savePNG(safePngCtx.makeImage()!, to: gamutSafePngPath, dpi: dpi)

let denom = Double(max(1, activePixels))
let metrics = Metrics(
    profileName: URL(fileURLWithPath: iccPath).deletingPathExtension().lastPathComponent,
    width: w,
    height: h,
    dpi: dpi,
    physicalWidthInches: Double(w) / dpi,
    physicalHeightInches: Double(h) / dpi,
    outOfGamutPercent: Double(oogCount) / denom * 100.0,
    maxTacPercent: maxTac,
    meanTacPercent: sumTac / denom,
    over280Percent: Double(over280) / denom * 100.0,
    over300Percent: Double(over300) / denom * 100.0,
    tacLimit: tacLimit,
    blackLockEnabled: blackLock,
    outputs: [
        "soft_proof": softProofPath,
        "gamut_warning": gamutWarnPath,
        "tac_heatmap": tacHeatPath,
        "cmyk_tiff": cmykTiffPath,
        "cmyk_pdf": cmykPdfPath,
        "gamut_safe_png": gamutSafePngPath,
    ]
)

let enc = JSONEncoder()
enc.outputFormatting = [.prettyPrinted, .sortedKeys]
let jsonData = try enc.encode(metrics)
try jsonData.write(to: URL(fileURLWithPath: (outDir as NSString).appendingPathComponent("cmyk_metrics.json")))
print(String(data: jsonData, encoding: .utf8)!)
