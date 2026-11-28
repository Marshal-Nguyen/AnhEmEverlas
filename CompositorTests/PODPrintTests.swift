import AppKit
import CoreImage
import Testing
@testable import Compositor

/// Unit tests for POD pre-flight inspection, GPU TAC/alpha overlays, CMYK ink limiting,
/// pure-K black locking, and DTG/DTF hard-edge & 45° halftone alpha preparation.
struct PODPrintTests {
    private func profile() throws -> CMYKProfile {
        try #require(CMYK.installed().first { $0.name == "Generic CMYK Profile" }, "macOS ships Generic CMYK")
    }

    private func makeRGBA(width: Int, height: Int, fill: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> CGImage {
        let context = try BrushRaster.context(width: width, height: height, mask: false)
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, a) = fill(x, y)
                let p = (y * width + x) * 4
                // Premultiply into context (premultipliedLast)
                let af = Double(a) / 255.0
                bytes[p] = UInt8((Double(r) * af).rounded())
                bytes[p + 1] = UInt8((Double(g) * af).rounded())
                bytes[p + 2] = UInt8((Double(b) * af).rounded())
                bytes[p + 3] = a
            }
        }
        return try #require(context.makeImage())
    }

    @Test func tacLookupHighlightsOverLimitBlackAndKeepsWhiteSafe() throws {
        let profile = try profile()
        // Low limit (200%) ensures rich black triggers the red alert cleanly on Generic CMYK.
        let cube = try #require(PODPrint.tacLookup(profile, limit: 200))
        let n = CMYK.dimension
        func entry(r: Int, g: Int, b: Int) -> [Float] {
            cube.withUnsafeBytes { raw in
                let floats = raw.bindMemory(to: Float.self)
                let i = ((b * n + g) * n + r) * 4
                return [floats[i], floats[i + 1], floats[i + 2]]
            }
        }
        let black = entry(r: 0, g: 0, b: 0)
        #expect(black[0] > 0.9 && black[1] < 0.2 && black[2] < 0.2, "rich black exceeds 200% TAC and lights up red: \(black)")
        let white = entry(r: n - 1, g: n - 1, b: n - 1)
        #expect(abs(white[0] - white[1]) < 0.02 && abs(white[1] - white[2]) < 0.02, "white stays neutral grayscale: \(white)")
    }

    @Test func alphaHazardOverlayFlagsOnlySemiTransparentPixels() throws {
        // 3 pixels wide: x=0 transparent (a=0), x=1 semi-transparent (a=128), x=2 opaque (a=255).
        let image = try makeRGBA(width: 3, height: 1) { x, _ in
            if x == 0 { return (255, 255, 255, 0) }
            if x == 1 { return (255, 255, 255, 128) }
            return (255, 255, 255, 255)
        }
        let overlay = PODPrint.alphaHazardOverlay(CIImage(cgImage: image))
        let ciContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        let rendered = try #require(ciContext.createCGImage(overlay, from: CGRect(x: 0, y: 0, width: 3, height: 1)))
        let copy = try BrushRaster.copy(rendered)
        let bytes = try #require(copy.data).assumingMemoryBound(to: UInt8.self)
        // x=0 transparent -> untouched (alpha == 0)
        #expect(bytes[3] == 0, "fully transparent pixel must not trigger hazard")
        // x=1 semi-transparent -> vivid magenta alert
        #expect(bytes[4] > 180 && bytes[5] < 30 && bytes[6] > 140 && bytes[7] > 180, "semi-transparent pixel must glow magenta")
        // x=2 opaque -> untouched (alpha == 0)
        #expect(bytes[11] == 0, "fully opaque pixel must not trigger hazard")
    }

    @Test func cmykTACCapAndPureBlackLockEnforcePressLimits() throws {
        let profile = try profile()
        // Left half pure black (0,0,0), right half deep rich shadow (20,25,30)
        let image = try makeRGBA(width: 8, height: 4) { x, _ in
            x < 4 ? (0, 0, 0, 255) : (20, 25, 30, 255)
        }
        let cmyk = try PODPrint.convertCMYK(
            image, to: profile, over: CGColor(gray: 1, alpha: 1),
            options: PODCMYKOptions(tacLimit: 240, lockPureBlack: true)
        )
        #expect(cmyk.colorSpace?.model == .cmyk)
        let data = try #require(cmyk.dataProvider?.data as Data?)
        let bpp = cmyk.bitsPerPixel / 8
        data.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: UInt8.self)
            // Pixel (0, 0) was pure black -> locked to C=0, M=0, Y=0, K=255
            #expect(ptr[0] == 0 && ptr[1] == 0 && ptr[2] == 0 && ptr[3] == 255, "pure black locked to 100% K only")
            // Every pixel must obey TAC <= 240% (+1% rounding tolerance)
            for i in 0..<(8 * 4) {
                let p = i * bpp
                let tac = (Double(ptr[p]) + Double(ptr[p + 1]) + Double(ptr[p + 2]) + Double(ptr[p + 3])) / 2.55
                #expect(tac <= 241.0, "pixel \(i) exceeded 240% TAC: \(tac)")
            }
        }
    }

    @Test func dtgHardEdgeAndHalftoneEliminateSemiTransparentPixels() throws {
        // 64×64 patch with uniform 50% alpha (a=128)
        let semi = try makeRGBA(width: 64, height: 64) { _, _ in (255, 140, 20, 128) }
        for mode in [PODAlphaMode.hardEdge, .halftone45] {
            let processed = try PODPrint.applyAlphaMode(semi, mode: mode, dpi: 300, lpi: 45)
            let copy = try BrushRaster.copy(processed)
            let bytes = try #require(copy.data).assumingMemoryBound(to: UInt8.self)
            var opaque = 0, semiCount = 0
            for i in 0..<(64 * 64) {
                let a = bytes[i * 4 + 3]
                if a == 255 { opaque += 1 }
                else if a > 0 { semiCount += 1 }
            }
            #expect(semiCount == 0, "\(mode.rawValue) must eliminate every semi-transparent pixel")
            if mode == .halftone45 {
                let ratio = Double(opaque) / Double(64 * 64)
                #expect(ratio > 0.30 && ratio < 0.70, "45° halftone at 50% alpha should cover ~50% area, got \(ratio)")
            } else {
                #expect(opaque == 64 * 64, "hard edge keeps a=128 pixels fully solid")
            }
        }
    }

    @Test func preflightAnalysisAnd300DPIExportReportAccurately() async throws {
        let profile = try profile()
        // Half saturated blue (out-of-gamut), half semi-transparent red (DTG hazard)
        let image = try makeRGBA(width: 40, height: 20) { x, _ in
            x < 20 ? (0, 0, 255, 255) : (255, 0, 0, 128)
        }
        let report = PODPrint.analyze(image, profile: profile, tacLimit: 280)
        #expect(report.outOfGamutPercent > 20.0, "saturated blue triggers out-of-gamut detection")
        #expect(report.semiAlphaPercent > 45.0, "half-image semi-alpha detected accurately")
        #expect(report.hasGamutWarning && report.hasAlphaHazard)

        // Export PNG with 45° halftone at 300 DPI and verify DPI metadata + zero remaining semi-alpha
        let raster = ExportRaster(image: image, resolution: 300)
        let png = try await ImageExporter.shared.pngData(raster, alphaMode: .halftone45, halftoneLPI: 45)
        let src = try #require(CGImageSourceCreateWithData(png.data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        #expect((props[kCGImagePropertyDPIWidth] as? Double ?? 0) >= 299)
        let postReport = PODPrint.analyze(png.preview, profile: profile, tacLimit: 280)
        #expect(postReport.semiAlphaPixelCount == 0, "halftone export leaves zero semi-alpha hazards")
    }
}
