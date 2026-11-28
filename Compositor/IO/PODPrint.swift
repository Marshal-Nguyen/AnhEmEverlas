import AppKit
import CoreGraphics
import CoreImage
import Foundation

/// How transparent and semi-transparent edges are prepared for DTG / DTF garment printing.
nonisolated enum PODAlphaMode: String, CaseIterable, Identifiable, Sendable {
    case smooth = "Keep Smooth"
    case hardEdge = "Hard Edge (DTG Safe)"
    case halftone45 = "45° Halftone Dots"
    var id: String { rawValue }
}

/// Optional press-protection rules applied during CMYK ink separation.
nonisolated struct PODCMYKOptions: Equatable, Sendable {
    /// Maximum Total Area Coverage (C + M + Y + K) in percent (e.g. 280 or 300), or nil to leave the ICC table as-is.
    var tacLimit: Int? = nil
    /// Snap near-black RGB pixels to pure K ink (C=0, M=0, Y=0, K=100%) to prevent registration blur on type and linework.
    var lockPureBlack: Bool = false
    var isActive: Bool { tacLimit != nil || lockPureBlack }
}

/// Pre-flight metrics computed on the flattened export raster before writing print files.
nonisolated struct PODPreflightReport: Equatable, Sendable {
    let outOfGamutPercent: Double
    let maxTACPercent: Double
    let overTACPercent: Double
    let tacLimit: Int
    let semiAlphaPercent: Double
    let semiAlphaPixelCount: Int
    let totalPixels: Int

    var hasGamutWarning: Bool { outOfGamutPercent >= 0.5 }
    var hasTACHazard: Bool { overTACPercent >= 0.1 }
    var hasAlphaHazard: Bool { semiAlphaPercent >= 0.25 }
}

/// Print-on-demand (POD) pre-flight analysis, real-time GPU inspection overlays (TAC % & semi-alpha hazards),
/// and production CMYK / DTG-halftone export transformations.
nonisolated enum PODPrint {
    static let tacLimitPresets = [260, 280, 300, 320]
    static let halftoneLPIPresets: [Double] = [35, 45, 55]
    static let dpiPresets: [Double] = [72, 150, 300]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var tacLookups: [String: Data] = [:]

    /// Compact label for the window bar's ICC profile pill while preserving the full name in menus.
    static func shortProfileName(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("fogra39") { return name.contains("300") ? "FOGRA39 300%" : "FOGRA39" }
        if lower.contains("fogra52") || lower.contains("psouncoated") { return "PSO Uncoated" }
        if lower.contains("psocoated") || lower.contains("fogra51") { return "PSO Coated v3" }
        if lower.contains("gracol") { return lower.contains("unc") ? "GRACoL Uncoated" : "GRACoL 2013" }
        if lower.contains("swop") { return "SWOP 2013" }
        if lower.contains("generic cmyk") { return "Generic CMYK" }
        if name.count > 18 { return String(name.prefix(16)) + "…" }
        return name
    }

    // MARK: Real-time GPU inspection overlays

    /// A 33×33×33 color-cube lookup visualizing Total Area Coverage (C + M + Y + K) for `profile` against `limit`%.
    /// Safe ink areas render as dimmed grayscale so composition remains clear; approaching-limit areas glow amber;
    /// pixels exceeding `limit`% highlight vivid red.
    static func tacLookup(_ profile: CMYKProfile, limit: Int) -> Data? {
        let key = "\(profile.name)#\(limit)"
        if let cached = lock.withLock({ tacLookups[key] }) { return cached }
        let n = CMYK.dimension, count = n * n * n
        var lattice = [UInt8](repeating: 255, count: count * 4)
        func level(_ i: Int) -> UInt8 { UInt8((Double(i) * 255 / Double(n - 1)).rounded()) }
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let i = ((b * n + g) * n + r) * 4
            lattice[i] = level(r); lattice[i + 1] = level(g); lattice[i + 2] = level(b)
        } } }
        guard let provider = CGDataProvider(data: Data(lattice) as CFData),
              let colors = CGImage(width: count, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: count * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                                   decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let cmykImage = try? CMYK.convert(colors, to: profile, over: CGColor(gray: 1, alpha: 1)),
              let cmykData = cmykImage.dataProvider?.data as Data? else { return nil }
        let bytesPerPixel = max(4, cmykImage.bitsPerPixel / 8)
        let warnLow = Double(max(0, limit - 40))
        let limitD = Double(limit)
        var cube = [Float](repeating: 1, count: count * 4)
        cmykData.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self), raw.count >= count * bytesPerPixel else { return }
            for i in 0..<count {
                let p = i * bytesPerPixel
                let tac = (Double(ptr[p]) + Double(ptr[p + 1]) + Double(ptr[p + 2]) + Double(ptr[p + 3])) / 2.55
                let r = Float(lattice[i * 4]) / 255
                let g = Float(lattice[i * 4 + 1]) / 255
                let b = Float(lattice[i * 4 + 2]) / 255
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let out = i * 4
                if tac > limitD {
                    let severity = Float(min(1, (tac - limitD) / 60))
                    cube[out] = 0.92 + 0.08 * severity
                    cube[out + 1] = 0.14 * (1 - severity)
                    cube[out + 2] = 0.16 * (1 - severity)
                } else if tac > warnLow {
                    let t = Float((tac - warnLow) / max(1, limitD - warnLow))
                    cube[out] = 0.35 + 0.62 * t
                    cube[out + 1] = 0.35 + 0.42 * t
                    cube[out + 2] = 0.35 * (1 - 0.8 * t)
                } else {
                    let base = 0.16 + 0.52 * luma
                    cube[out] = base
                    cube[out + 1] = base
                    cube[out + 2] = base
                }
            }
        }
        let packed = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        lock.withLock { tacLookups[key] = packed }
        return packed
    }

    /// 256×1 RGBA gradient lookup for `CIColorMap`: marks semi-transparent pixels (`5 <= alpha <= 250`, i.e. 2%–98%)
    /// in vivid magenta so DTG/DTF white-underbase hazards stand out immediately over the live canvas.
    private static let alphaHazardGradient: CIImage = {
        var bytes = [UInt8](repeating: 0, count: 256 * 4)
        for i in 5...250 {
            let offset = i * 4
            // Premultiplied RGBA: vivid magenta (#FF00D4) at ~88% opacity.
            let alpha: UInt8 = 224
            bytes[offset] = 224
            bytes[offset + 1] = 0
            bytes[offset + 2] = 186
            bytes[offset + 3] = alpha
        }
        let data = Data(bytes)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        return CIImage(bitmapData: data, bytesPerRow: 256 * 4, size: CGSize(width: 256, height: 1),
                       format: .RGBA8, colorSpace: colorSpace)
    }()

    /// GPU-accelerated overlay highlighting every semi-transparent pixel (`2% <= alpha <= 98%`) in `image` as magenta
    /// while leaving fully transparent and fully opaque pixels untouched.
    static func alphaHazardOverlay(_ image: CIImage) -> CIImage {
        let alphaAsGray = image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        return alphaAsGray.applyingFilter("CIColorMap", parameters: [
            "inputGradientImage": alphaHazardGradient,
        ]).cropped(to: image.extent)
    }

    // MARK: Production CMYK & DTG / DTF Export Transforms

    /// Converts `image` into `profile`'s CMYK inks and optionally enforces Total Area Coverage (`tacLimit`)
    /// and pure K black locking (`lockPureBlack`) for crisp press output.
    static func convertCMYK(_ image: CGImage, to profile: CMYKProfile, over matte: CGColor,
                            options: PODCMYKOptions) throws -> CGImage {
        guard options.isActive else { return try CMYK.convert(image, to: profile, over: matte) }
        return try autoreleasepool {
        let width = image.width, height = image.height
        // Flatten in sRGB first so we know which pixels are true near-black for pure-K locking.
        guard let flat = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let ink = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: profile.space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw ExportError.render
        }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        flat.setFillColor(matte)
        flat.fill(bounds)
        flat.draw(image, in: bounds)
        guard let flattened = flat.makeImage(), let rgbRaw = flat.data else { throw ExportError.render }
        ink.setRenderingIntent(.relativeColorimetric)
        ink.draw(flattened, in: bounds)
        guard let inkRaw = ink.data else { throw ExportError.render }

        let rgb = rgbRaw.assumingMemoryBound(to: UInt8.self)
        let cmyk = inkRaw.assumingMemoryBound(to: UInt8.self)
        let pixelCount = width * height
        let tacMaxSum = options.tacLimit.map { Double($0) * 2.55 }
        let lockBlack = options.lockPureBlack

        for i in 0..<pixelCount {
            let p = i * 4
            if lockBlack, rgb[p] <= 14, rgb[p + 1] <= 14, rgb[p + 2] <= 14 {
                cmyk[p] = 0
                cmyk[p + 1] = 0
                cmyk[p + 2] = 0
                cmyk[p + 3] = 255
                continue
            }
            if let limitSum = tacMaxSum {
                let c = Double(cmyk[p]), m = Double(cmyk[p + 1]), y = Double(cmyk[p + 2]), k = Double(cmyk[p + 3])
                let sum = c + m + y + k
                if sum > limitSum {
                    // Preserve K ink first (UCR priority), scaling C/M/Y down; only scale K if K alone exceeds limit.
                    let cmy = c + m + y
                    let allowedCMY = max(0, limitSum - k)
                    if cmy > 0, allowedCMY > 0 {
                        let scale = allowedCMY / cmy
                        cmyk[p] = UInt8(max(0, min(255, (c * scale).rounded(.down))))
                        cmyk[p + 1] = UInt8(max(0, min(255, (m * scale).rounded(.down))))
                        cmyk[p + 2] = UInt8(max(0, min(255, (y * scale).rounded(.down))))
                    } else {
                        let scale = limitSum / sum
                        cmyk[p] = UInt8(max(0, min(255, (c * scale).rounded(.down))))
                        cmyk[p + 1] = UInt8(max(0, min(255, (m * scale).rounded(.down))))
                        cmyk[p + 2] = UInt8(max(0, min(255, (y * scale).rounded(.down))))
                        cmyk[p + 3] = UInt8(max(0, min(255, (k * scale).rounded(.down))))
                    }
                }
            }
        }
        guard let result = ink.makeImage() else { throw ExportError.render }
        return result
        }
    }

    /// Processes transparent / semi-transparent pixels for DTG / DTF printing:
    /// - `.smooth`: untouched RGBA.
    /// - `.hardEdge`: crisp binary alpha at 50% threshold with unpremultiplied RGB color recovery.
    /// - `.halftone45`: converts semi-transparent glows/shadows into crisp 45° halftone circular dots (`0` or `255` alpha)
    ///   so dark garments never suffer white-underbase fog.
    static func applyAlphaMode(_ image: CGImage, mode: PODAlphaMode, dpi: Double, lpi: Double = 45) throws -> CGImage {
        guard mode != .smooth else { return image }
        return try autoreleasepool {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ExportError.render
        }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(bounds)
        context.draw(image, in: bounds)
        guard let raw = context.data else { throw ExportError.render }
        let bytes = raw.assumingMemoryBound(to: UInt8.self)

        let effectiveDPI = dpi > 0 ? dpi : 300
        let cell = max(3.0, effectiveDPI / max(10.0, lpi))
        let cos45 = 0.7071067811865476
        let sin45 = 0.7071067811865476

        for y in 0..<height {
            let fy = Double(y)
            for x in 0..<width {
                let p = (y * width + x) * 4
                let a = bytes[p + 3]
                if a == 0 { continue }
                if a == 255 { continue }

                let keep: Bool
                switch mode {
                case .smooth:
                    keep = true
                case .hardEdge:
                    keep = a >= 128
                case .halftone45:
                    if a < 10 {
                        keep = false
                    } else if a > 245 {
                        keep = true
                    } else {
                        let fx = Double(x)
                        let rx = (fx * cos45 - fy * sin45) / cell
                        let ry = (fx * sin45 + fy * cos45) / cell
                        let dx = rx - floor(rx) - 0.5
                        let dy = ry - floor(ry) - 0.5
                        // Euclidean dot area matches target alpha fraction cleanly (radius^2 * pi == alpha).
                        let distSq = dx * dx + dy * dy
                        let radiusSq = (Double(a) / 255.0) / Double.pi
                        keep = distSq <= radiusSq
                    }
                }

                if keep {
                    // Unpremultiply so retained edge/dot pixels stay vibrant instead of dark-fringed.
                    let inv = 255.0 / Double(a)
                    bytes[p] = UInt8(min(255, (Double(bytes[p]) * inv).rounded()))
                    bytes[p + 1] = UInt8(min(255, (Double(bytes[p + 1]) * inv).rounded()))
                    bytes[p + 2] = UInt8(min(255, (Double(bytes[p + 2]) * inv).rounded()))
                    bytes[p + 3] = 255
                } else {
                    bytes[p] = 0
                    bytes[p + 1] = 0
                    bytes[p + 2] = 0
                    bytes[p + 3] = 0
                }
            }
        }
        guard let result = context.makeImage() else { throw ExportError.render }
        return result
        }
    }

    // MARK: Pre-flight Telemetry Analysis

    /// Fast print pre-flight metrics on `image` (downsampled to <= 1024 px long side for instant UI responsiveness).
    static func analyze(_ image: CGImage, profile: CMYKProfile?, tacLimit: Int = 300,
                        matte: CGColor = CGColor(gray: 1, alpha: 1)) -> PODPreflightReport {
        autoreleasepool {
        let maxSide = 1024
        let scale = min(1.0, Double(maxSide) / Double(max(1, max(image.width, image.height))))
        let w = max(1, Int((Double(image.width) * scale).rounded()))
        let h = max(1, Int((Double(image.height) * scale).rounded()))
        let total = w * h

        guard let rgba = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return PODPreflightReport(outOfGamutPercent: 0, maxTACPercent: 0, overTACPercent: 0, tacLimit: tacLimit,
                                      semiAlphaPercent: 0, semiAlphaPixelCount: 0, totalPixels: total)
        }
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        rgba.clear(bounds)
        // Nearest-neighbor subsampling preserves true unblended pixel colors and binary 0/255 halftone dots
        // without inventing synthetic semi-transparent edge pixels during downsampling.
        rgba.interpolationQuality = .none
        rgba.draw(image, in: bounds)

        var semiAlpha = 0
        if let raw = rgba.data {
            let ptr = raw.assumingMemoryBound(to: UInt8.self)
            for i in 0..<total {
                let a = ptr[i * 4 + 3]
                if a >= 5 && a <= 250 { semiAlpha += 1 }
            }
        }

        var outOfGamut = 0
        var maxTAC = 0.0
        var overTAC = 0

        if let profile, let sample = rgba.makeImage(),
           let flat = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
           let ink = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                               space: profile.space, bitmapInfo: CGImageAlphaInfo.none.rawValue),
           let back = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            flat.setFillColor(matte)
            flat.fill(bounds)
            flat.draw(sample, in: bounds)
            if let flattened = flat.makeImage() {
                ink.setRenderingIntent(.relativeColorimetric)
                ink.draw(flattened, in: bounds)
                if let cmykImage = ink.makeImage() {
                    back.setRenderingIntent(.relativeColorimetric)
                    back.draw(cmykImage, in: bounds)
                    if let origRaw = flat.data, let inkRaw = ink.data, let backRaw = back.data {
                        let orig = origRaw.assumingMemoryBound(to: UInt8.self)
                        let cmyk = inkRaw.assumingMemoryBound(to: UInt8.self)
                        let roundtrip = backRaw.assumingMemoryBound(to: UInt8.self)
                        let limitD = Double(tacLimit)
                        for i in 0..<total {
                            let p = i * 4
                            let diff = max(abs(Int(orig[p]) - Int(roundtrip[p])),
                                           max(abs(Int(orig[p + 1]) - Int(roundtrip[p + 1])),
                                               abs(Int(orig[p + 2]) - Int(roundtrip[p + 2]))))
                            if diff > 10 { outOfGamut += 1 }
                            let tac = (Double(cmyk[p]) + Double(cmyk[p + 1]) + Double(cmyk[p + 2]) + Double(cmyk[p + 3])) / 2.55
                            if tac > maxTAC { maxTAC = tac }
                            if tac > limitD { overTAC += 1 }
                        }
                    }
                }
            }
        }

        let denom = Double(max(1, total))
        return PODPreflightReport(
            outOfGamutPercent: Double(outOfGamut) / denom * 100.0,
            maxTACPercent: maxTAC,
            overTACPercent: Double(overTAC) / denom * 100.0,
            tacLimit: tacLimit,
            semiAlphaPercent: Double(semiAlpha) / denom * 100.0,
            semiAlphaPixelCount: semiAlpha,
            totalPixels: total
        )
        }
    }
}
