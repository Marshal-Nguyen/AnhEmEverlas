import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A single PNG part discovered inside a clipart character library.
nonisolated struct ClipartAsset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let url: URL
    /// Trailing numeric index if present (e.g. "001" -> 1), used for Skin Tone Lock and Uniform-Hat color matching.
    let indexCode: Int?
    /// Short clean filename token (spaces replaced with hyphens) for deterministic batch export names.
    var slug: String {
        name.replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "--", with: "-")
    }

    static func parseIndex(from name: String) -> Int? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var digits = ""
        for ch in trimmed.reversed() {
            if ch.isNumber { digits.insert(ch, at: digits.startIndex) }
            else { break }
        }
        return digits.isEmpty ? nil : Int(digits)
    }
}

/// Non-destructive placement transform in document pixel coordinates (top-left origin, matching Compositor `LayerTransform`).
nonisolated struct ClipartPlacement: Equatable, Hashable, Sendable {
    var originX: Double
    var originY: Double
    var width: Double
    var height: Double
    var scale: Double
    var flipX: Bool

    init(originX: Double, originY: Double, width: Double, height: Double, scale: Double, flipX: Bool = false) {
        self.originX = originX
        self.originY = originY
        self.width = width
        self.height = height
        self.scale = scale
        self.flipX = flipX
    }

    static func identity(size: Int) -> ClipartPlacement {
        ClipartPlacement(originX: 0, originY: 0, width: Double(size), height: Double(size), scale: 1.0, flipX: false)
    }
}

/// User-adjustable anatomical fitting & cleanup controls for Clipart Variant Studio.
nonisolated struct ClipartFitOptions: Equatable, Hashable, Sendable {
    /// Automatically scales and seats hats/helmets (and mismatched external outfits) to the character's measured head/body landmarks.
    var autoFit: Bool = true
    /// Fine-tune multiplier on top of Auto-Fit hat scale (e.g. 0.85...1.15).
    var hatScaleMultiplier: Double = 1.0
    /// Fine-tune vertical offset in document pixels (+ moves down, - moves up).
    var hatOffsetY: Double = 0.0
    /// Removes isolated stray dust pixels above the torso on outfit layers (e.g. forehead artifacts in raw exports).
    var cleanStrayPixels: Bool = true
}

/// Cached alpha-mask anatomical measurements for a clipart PNG.
nonisolated struct ClipartPartMetrics: Sendable {
    let pixelWidth: Int
    let pixelHeight: Int
    let x0: Int
    let y0: Int
    let x1: Int
    let y1: Int
    let craniumWidth: Double
    let brimCenterY: Double
    var width: Double { Double(max(1, x1 - x0)) }
    var height: Double { Double(max(1, y1 - y0)) }
    var centerX: Double { Double(x0 + x1) * 0.5 }
}

/// An age-specific face set (`Young` or `Old`) with skin-indexed faces and matching eye styles.
nonisolated struct ClipartAgeGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let facesBySkin: [Int: ClipartAsset]
    let eyes: [ClipartAsset]
}

/// A single career / outfit folder parsed into semantic Z-order slots.
nonisolated struct ClipartJob: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let baseOutfits: [ClipartAsset]
    let outerLayers: [ClipartAsset]
    let accessories: [ClipartAsset]
    let handsBySkin: [Int: ClipartAsset]
    let hats: [ClipartAsset]
    /// True when this job has outer layers (e.g. overalls / safety vest) but no internal base shirts of its own
    /// and therefore borrows base shirts from Casual / Truck Driver so outfits never render bare-chested.
    let borrowsBaseOutfits: Bool
}

/// All parsed parts for one gender (e.g. `Man` or `Woman`).
nonisolated struct ClipartGenderPack: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let bodiesBySkin: [Int: ClipartAsset]
    let skinCodes: [Int]
    let ageGroups: [ClipartAgeGroup]
    let hairs: [ClipartAsset]
    let jobs: [ClipartJob]
}

/// A complete scanned clipart library.
nonisolated struct ClipartLibrary: Sendable {
    let rootURL: URL
    let genders: [ClipartGenderPack]
    let canvasSize: Int
    let totalFiles: Int
}

/// One resolved layer inside a character combination with its exact Z-order slot, anatomical placement, and optional stray-pixel clip.
nonisolated struct ClipartResolvedLayer: Equatable, Hashable, Sendable {
    let slot: String
    let asset: ClipartAsset
    let placement: ClipartPlacement
    /// When non-nil, pixels strictly above this Y coordinate (in source pixel space) are scrubbed transparent to remove stray dust.
    let scrubAboveY: Int?
    /// Optional subject group name for Multi-Subject Scenes (creates a real Compositor Layer Group per subject).
    let subjectGroupName: String?

    init(slot: String, asset: ClipartAsset, placement: ClipartPlacement, scrubAboveY: Int?, subjectGroupName: String? = nil) {
        self.slot = slot
        self.asset = asset
        self.placement = placement
        self.scrubAboveY = scrubAboveY
        self.subjectGroupName = subjectGroupName
    }
}

/// One concrete, rule-validated combination of layers ready to preview, load into Compositor, or export.
nonisolated struct ClipartCombination: Identifiable, Sendable {
    let id: String
    let filenameStem: String
    let gender: String
    let skinCode: Int
    let age: String
    let eyeName: String
    let job: String
    let baseOutfitName: String
    let outerLayerName: String
    let accessoryName: String
    let hatName: String
    let hairName: String
    /// Ordered bottom-to-top in exact physical Z-order with anatomical transforms.
    let layers: [ClipartResolvedLayer]
    let warnings: [String]
    /// When non-empty, drives dynamic CSV columns and custom subfolder path for Universal Dynamic packs.
    let dynamicMetadata: [String: String]
    let dynamicSlotOrder: [String]
    let dynamicSubfolder: String?
    /// Explicit document dimensions (`0` = fall back to square library `canvasSize`).
    let canvasWidth: Int
    let canvasHeight: Int

    init(
        id: String,
        filenameStem: String,
        gender: String,
        skinCode: Int,
        age: String,
        eyeName: String,
        job: String,
        baseOutfitName: String,
        outerLayerName: String,
        accessoryName: String,
        hatName: String,
        hairName: String,
        layers: [ClipartResolvedLayer],
        warnings: [String],
        dynamicMetadata: [String: String] = [:],
        dynamicSlotOrder: [String] = [],
        dynamicSubfolder: String? = nil,
        canvasWidth: Int = 0,
        canvasHeight: Int = 0
    ) {
        self.id = id
        self.filenameStem = filenameStem
        self.gender = gender
        self.skinCode = skinCode
        self.age = age
        self.eyeName = eyeName
        self.job = job
        self.baseOutfitName = baseOutfitName
        self.outerLayerName = outerLayerName
        self.accessoryName = accessoryName
        self.hatName = hatName
        self.hairName = hairName
        self.layers = layers
        self.warnings = warnings
        self.dynamicMetadata = dynamicMetadata
        self.dynamicSlotOrder = dynamicSlotOrder
        self.dynamicSubfolder = dynamicSubfolder
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
    }
}

/// Scope of combinations included in a batch export.
nonisolated enum ClipartBatchScope: String, CaseIterable, Identifiable, Sendable {
    case currentJob = "Current Job"
    case currentGender = "All Jobs (This Gender)"
    case allLibrary = "All Genders & All Jobs"
    var id: String { rawValue }
}

/// Output file format for Clipart batch export.
nonisolated enum ClipartExportFormat: String, CaseIterable, Identifiable, Sendable {
    case png = "PNG"
    case tiff = "TIFF"
    case pdf = "PDF"
    case jpeg = "JPEG"
    var id: String { rawValue }
    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .tiff: return "tif"
        case .pdf: return "pdf"
        case .jpeg: return "jpg"
        }
    }
    var supportsCMYK: Bool { self == .tiff || self == .pdf || self == .jpeg }
    var supportsTransparency: Bool { self == .png || self == .tiff || self == .pdf }
}

/// Color mode for Clipart batch export.
nonisolated enum ClipartColorMode: String, CaseIterable, Identifiable, Sendable {
    case srgb = "sRGB"
    case cmyk = "CMYK (Print)"
    var id: String { rawValue }
}

/// Matte background color for flattened outputs (JPEG or CMYK).
nonisolated enum ClipartMattePreset: String, CaseIterable, Identifiable, Sendable {
    case white = "White"
    case black = "Black"
    var id: String { rawValue }
    var cgColor: CGColor {
        switch self {
        case .white: return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }
}

/// Complete customizable export settings for batch rendering clipart combinations.
nonisolated struct ClipartBatchExportSettings: Equatable, Sendable {
    var format: ClipartExportFormat = .png
    var colorMode: ClipartColorMode = .srgb
    var dpi: Double = 300
    /// Target output width/height in pixels (0 = native canvasSize).
    var outputSizePx: Int = 0
    var jpegQuality: Double = 0.92
    var matte: ClipartMattePreset = .white
    var alphaMode: PODAlphaMode = .smooth
    var halftoneLPI: Double = 45
    var cmykProfile: CMYKProfile? = nil
    var podCMYK: PODCMYKOptions = PODCMYKOptions(tacLimit: 300, lockPureBlack: true)
    var organizeSubfolders: Bool = true
    var writeManifest: Bool = true
}

/// Filter specification for estimating or generating combinations across 1 job, 1 gender, or the entire library.
nonisolated struct ClipartBatchFilter: Equatable, Sendable {
    var scope: ClipartBatchScope = .currentJob
    var genderID: String = ""
    var jobID: String = ""
    var skinCodes: Set<Int> = []
    var ageIDs: Set<String> = []
    var allEyes: Bool = true
    var singleEyeID: String = ""
    var allBaseOutfits: Bool = true
    var singleBaseOutfitID: String = ""
    var includeNoOuter: Bool = true
    var includeAllOuters: Bool = true
    var includeNoAccessory: Bool = true
    var includeAllAccessories: Bool = true
    var includeNoHat: Bool = true
    var includeAllHats: Bool = true
    var matchUniformHatColor: Bool = true
    var hairID: String? = nil
    var randomize: Bool = false
    /// 0 = All combinations (no cap).
    var maxCount: Int = 0
    var fit: ClipartFitOptions = ClipartFitOptions()
}

/// Smart scanner, Anatomical Auto-Fit engine, rule validator, Z-order compositor, and batch POD exporter for modular clipart packs.
nonisolated enum ClipartKit {
    static let lastFolderKey = "podClipartLastFolder"
    static let recentFoldersKey = "podClipartRecentFolders"
    static var defaultKnownFolder: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Art", isDirectory: true).path
    }

    /// Up to 8 recently opened clipart library folders for quick switching between art packs.
    static func recentFolders() -> [URL] {
        let paths = UserDefaults.standard.stringArray(forKey: recentFoldersKey) ?? []
        return paths.compactMap { path in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
    }

    static func recordRecentFolder(_ url: URL) {
        var paths = (UserDefaults.standard.stringArray(forKey: recentFoldersKey) ?? []).filter { $0 != url.path }
        paths.insert(url.path, at: 0)
        if paths.count > 8 { paths = Array(paths.prefix(8)) }
        UserDefaults.standard.set(paths, forKey: recentFoldersKey)
        UserDefaults.standard.set(url.path, forKey: lastFolderKey)
    }

    static func clearLastFolder() {
        UserDefaults.standard.set("", forKey: lastFolderKey)
    }

    private static let metricsLock = NSLock()
    nonisolated(unsafe) private static var metricsCache: [String: ClipartPartMetrics] = [:]

    /// Scans `root` recursively and classifies gender, skin-locked bodies/faces/hands, age-locked eyes,
    /// optional hair, and multi-layer job outfits in one pass.
    static func scan(root: URL) throws -> ClipartLibrary {
        let fm = FileManager.default
        let topDirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]))?
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } ?? []

        let genderDirs = topDirs.filter { dir in
            let subNames = Set(((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .map { $0.lastPathComponent.lowercased() })
            return subNames.contains("body") || subNames.contains("outfit")
        }
        let targets = genderDirs.isEmpty ? [root] : genderDirs

        var packs: [ClipartGenderPack] = []
        var totalFiles = 0
        var detectedSize = 2000

        for gDir in targets {
            let genderName = genderDirs.isEmpty ? root.lastPathComponent : gDir.lastPathComponent
            let bodyRoot = findSubdirectory(in: gDir, matching: "body") ?? gDir
            let outfitRoot = findSubdirectory(in: gDir, matching: "outfit")

            let bodyFolder = findSubdirectory(in: bodyRoot, matching: "body") ?? bodyRoot
            let bodyAssets = pngAssets(in: bodyFolder)
            totalFiles += bodyAssets.count
            if let first = bodyAssets.first, let sz = imagePixelWidth(first.url) { detectedSize = sz }
            var bodiesBySkin: [Int: ClipartAsset] = [:]
            for (idx, asset) in bodyAssets.enumerated() {
                bodiesBySkin[asset.indexCode ?? (idx + 1)] = asset
            }
            let skinCodes = bodiesBySkin.keys.sorted()

            var ageGroups: [ClipartAgeGroup] = []
            for sub in subdirectories(in: bodyRoot) {
                let lower = sub.lastPathComponent.lowercased()
                if lower == "body" || lower == "hair" { continue }
                if lower.contains("face") {
                    let faces = pngAssets(in: sub)
                    totalFiles += faces.count
                    var facesBySkin: [Int: ClipartAsset] = [:]
                    for (idx, f) in faces.enumerated() {
                        facesBySkin[f.indexCode ?? (idx + 1)] = f
                    }
                    let eyesDir = findSubdirectory(in: sub, matching: "eyes")
                    let eyes = eyesDir.map { pngAssets(in: $0) } ?? []
                    totalFiles += eyes.count
                    let cleanName = sub.lastPathComponent
                        .replacingOccurrences(of: " face", with: "", options: .caseInsensitive)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    ageGroups.append(ClipartAgeGroup(id: sub.lastPathComponent, name: cleanName.isEmpty ? sub.lastPathComponent : cleanName,
                                                     facesBySkin: facesBySkin, eyes: eyes))
                }
            }
            ageGroups.sort { lhs, rhs in
                if lhs.name.lowercased().contains("young") != rhs.name.lowercased().contains("young") {
                    return lhs.name.lowercased().contains("young")
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }

            let hairDir = findSubdirectory(in: bodyRoot, matching: "hair") ?? findSubdirectory(in: gDir, matching: "hair")
            let hairs = hairDir.map { pngAssets(in: $0) } ?? []
            totalFiles += hairs.count

            var rawJobs: [(name: String, base: [ClipartAsset], outer: [ClipartAsset], acc: [ClipartAsset], hands: [Int: ClipartAsset], hats: [ClipartAsset])] = []
            if let outfitRoot {
                for jobDir in subdirectories(in: outfitRoot) {
                    let allFiles = pngAssets(in: jobDir)
                    totalFiles += allFiles.count
                    var base: [ClipartAsset] = []
                    var outer: [ClipartAsset] = []
                    var acc: [ClipartAsset] = []
                    var hats: [ClipartAsset] = []

                    for asset in allFiles {
                        let low = asset.name.lowercased()
                        if low.contains("hat") || low.contains("helmet") || low.contains("construction") || low.contains("cap") {
                            hats.append(asset)
                        } else if low.contains("stethoscope") || low.contains("glasses") || low.contains("badge") {
                            acc.append(asset)
                        } else if low.contains("overalls") || low.contains("safety") || low.contains("reflective")
                                    || low.contains("gile") || low.contains("vest") || low.contains("blouse")
                                    || low == "doctor" || low == "suit" || low == "blazer" {
                            outer.append(asset)
                        } else {
                            base.append(asset)
                        }
                    }

                    var handsBySkin: [Int: ClipartAsset] = [:]
                    if let handDir = findSubdirectory(in: jobDir, matching: "hand") {
                        let hands = pngAssets(in: handDir)
                        totalFiles += hands.count
                        for (idx, h) in hands.enumerated() {
                            handsBySkin[h.indexCode ?? (idx + 1)] = h
                        }
                    }
                    rawJobs.append((jobDir.lastPathComponent, base, outer, acc, handsBySkin, hats))
                }
            }

            let fallbackBaseShirts: [ClipartAsset] = rawJobs
                .filter { let l = $0.name.lowercased(); return l.contains("casual") || l.contains("truck") }
                .flatMap(\.base)

            let jobs: [ClipartJob] = rawJobs.map { raw in
                let needsBorrow = raw.base.isEmpty && !raw.outer.isEmpty && !fallbackBaseShirts.isEmpty
                return ClipartJob(
                    id: "\(genderName)/\(raw.name)",
                    name: raw.name,
                    baseOutfits: needsBorrow ? fallbackBaseShirts : raw.base,
                    outerLayers: raw.outer,
                    accessories: raw.acc,
                    handsBySkin: raw.hands,
                    hats: raw.hats,
                    borrowsBaseOutfits: needsBorrow
                )
            }

            if !skinCodes.isEmpty {
                packs.append(ClipartGenderPack(
                    id: genderName, name: genderName,
                    bodiesBySkin: bodiesBySkin, skinCodes: skinCodes,
                    ageGroups: ageGroups, hairs: hairs, jobs: jobs
                ))
            }
        }

        return ClipartLibrary(rootURL: root, genders: packs, canvasSize: detectedSize, totalFiles: totalFiles)
    }

    // MARK: Anatomical Landmark Measurement & Auto-Fit Engine

    /// Measures and caches alpha-mask geometry of a PNG at 500×500 analysis resolution (scaled back to native pixels)
    /// so landmark lookups take < 1 ms and never stall the UI thread.
    static func partMetrics(for url: URL) -> ClipartPartMetrics? {
        if let cached = metricsLock.withLock({ metricsCache[url.path] }) { return cached }
        let measured: ClipartPartMetrics? = autoreleasepool {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let origW = cg.width, origH = cg.height
            let sampleSize = 500
            let scaleX = Double(origW) / Double(sampleSize)
            let scaleY = Double(origH) / Double(sampleSize)
            guard let ctx = CGContext(data: nil, width: sampleSize, height: sampleSize, bitsPerComponent: 8,
                                      bytesPerRow: sampleSize * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let rect = CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize)
            ctx.clear(rect)
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: rect)
            guard let raw = ctx.data else { return nil }
            let bytes = raw.assumingMemoryBound(to: UInt8.self)

            var minX = sampleSize, maxX = -1, minY = sampleSize, maxY = -1
            for y in 0..<sampleSize {
                let rowOff = y * sampleSize * 4
                for x in 0..<sampleSize {
                    if bytes[rowOff + x * 4 + 3] > 20 {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }

            // Measure cranium width at 30% down from top of bbox (temple-to-temple, excluding ears).
            let y30 = min(sampleSize - 1, max(0, minY + Int(Double(maxY - minY) * 0.30)))
            var l30 = sampleSize, r30 = -1
            for x in 0..<sampleSize {
                if bytes[(y30 * sampleSize + x) * 4 + 3] > 20 {
                    if x < l30 { l30 = x }
                    if x > r30 { r30 = x }
                }
            }
            let cranW = r30 >= l30 ? Double(r30 - l30) * scaleX : Double(maxX - minX) * scaleX

            // Measure center vertical brim edge along horizontal strip centered on bbox.
            let cxSample = (minX + maxX) / 2
            let stripL = max(0, cxSample - 12), stripR = min(sampleSize - 1, cxSample + 12)
            var brimSampleY = minY
            for y in minY...maxY {
                let rowOff = y * sampleSize * 4
                var hit = false
                for x in stripL...stripR {
                    if bytes[rowOff + x * 4 + 3] > 20 { hit = true; break }
                }
                if hit { brimSampleY = y }
            }

            return ClipartPartMetrics(
                pixelWidth: origW, pixelHeight: origH,
                x0: Int((Double(minX) * scaleX).rounded()),
                y0: Int((Double(minY) * scaleY).rounded()),
                x1: Int((Double(maxX + 1) * scaleX).rounded()),
                y1: Int((Double(maxY + 1) * scaleY).rounded()),
                craniumWidth: cranW,
                brimCenterY: Double(brimSampleY) * scaleY
            )
        }
        if let measured {
            metricsLock.withLock { metricsCache[url.path] = measured }
        }
        return measured
    }

    /// Computes calibrated anatomical placement for a hat/helmet based on actual measured cranium, brow, and chin landmarks.
    static func computeHatPlacement(
        hat: ClipartAsset,
        face: ClipartAsset?,
        eye: ClipartAsset?,
        canvasSize: Int,
        fit: ClipartFitOptions
    ) -> ClipartPlacement {
        let base = ClipartPlacement.identity(size: canvasSize)
        guard fit.autoFit,
              let face, let fM = partMetrics(for: face.url),
              let hM = partMetrics(for: hat.url) else {
            if abs(fit.hatScaleMultiplier - 1.0) < 0.001 && abs(fit.hatOffsetY) < 0.5 { return base }
            let s = fit.hatScaleMultiplier
            let sz = Double(canvasSize) * s
            let cx = Double(canvasSize) * 0.5
            return ClipartPlacement(originX: cx - sz * 0.5, originY: cx - sz * 0.5 + fit.hatOffsetY, width: sz, height: sz, scale: s)
        }

        let craniumW = fM.craniumWidth
        let headCX = fM.centerX
        let headTop = Double(fM.y0)
        let chinY = Double(fM.y1)
        let headH = fM.height
        let eyeTop = eye.flatMap { partMetrics(for: $0.url) }.map { Double($0.y0) } ?? (headTop + headH * 0.38)
        let browY = min(eyeTop - headH * 0.055, headTop + headH * 0.36)

        let low = hat.name.lowercased()
        let targetWidthRatio: Double
        let targetY: Double
        let pivotY: Double
        let minScale: Double

        if low.contains("firefighter") {
            targetWidthRatio = 1.56
            targetY = headTop + headH * 0.19
            pivotY = hM.brimCenterY
            minScale = 0.70
        } else if low.contains("construction") || low.contains("hard") {
            targetWidthRatio = 1.44
            targetY = browY - headH * 0.025
            pivotY = hM.brimCenterY
            minScale = 0.70
        } else if low.contains("police") {
            targetWidthRatio = 1.54
            targetY = browY - headH * 0.012
            pivotY = hM.brimCenterY
            minScale = 0.70
        } else if low.contains("army") || low.contains("helmet") || (hM.height > hM.width * 0.90) {
            targetWidthRatio = 1.58
            targetY = chinY + headH * 0.030
            pivotY = Double(hM.y1)
            minScale = 0.78
        } else {
            targetWidthRatio = 1.45
            targetY = browY - headH * 0.020
            pivotY = hM.brimCenterY
            minScale = 0.70
        }

        let rawScale = (craniumW * targetWidthRatio) / max(1, hM.width)
        let fittedScale = min(1.08, max(minScale, rawScale)) * fit.hatScaleMultiplier
        let tx = headCX - hM.centerX * fittedScale
        let ty = (targetY - pivotY * fittedScale) + fit.hatOffsetY
        let w = Double(hM.pixelWidth) * fittedScale
        let h = Double(hM.pixelHeight) * fittedScale
        return ClipartPlacement(originX: tx, originY: ty, width: w, height: h, scale: fittedScale)
    }

    /// Computes anatomical placement for an outfit/outer garment: keeps native artist alignment when already tailored to `body`,
    /// and auto-scales external/mismatched garments cleanly onto the character's torso.
    static func computeOutfitPlacement(
        outfit: ClipartAsset,
        body: ClipartAsset?,
        isOuter: Bool,
        canvasSize: Int,
        fit: ClipartFitOptions
    ) -> ClipartPlacement {
        let base = ClipartPlacement.identity(size: canvasSize)
        guard fit.autoFit, let body, let bM = partMetrics(for: body.url), let oM = partMetrics(for: outfit.url) else {
            return base
        }
        // Native tailored pieces fall cleanly inside expected torso proportions; only auto-fit mismatched external assets.
        let ratio = oM.width / max(1, bM.width)
        let normalRange: ClosedRange<Double> = isOuter ? 0.45...1.20 : 0.82...1.20
        if normalRange.contains(ratio) && oM.pixelWidth == canvasSize && oM.pixelHeight == canvasSize {
            return base
        }
        let targetRatio = isOuter ? 0.95 : 1.04
        let scale = min(1.5, max(0.4, (bM.width * targetRatio) / max(1, oM.width)))
        let tx = bM.centerX - oM.centerX * scale
        let ty = Double(bM.y0) - Double(oM.y0) * scale
        return ClipartPlacement(originX: tx, originY: ty, width: Double(oM.pixelWidth) * scale,
                                height: Double(oM.pixelHeight) * scale, scale: scale)
    }

    /// Resolves one character combination in exact verified physical Z-order with automatic Skin-Tone Lock & Anatomical Auto-Fit.
    static func buildCombination(
        gender: ClipartGenderPack,
        skinCode: Int,
        ageGroup: ClipartAgeGroup?,
        eye: ClipartAsset?,
        hair: ClipartAsset?,
        job: ClipartJob?,
        baseOutfit: ClipartAsset?,
        outerLayer: ClipartAsset?,
        accessory: ClipartAsset?,
        hat: ClipartAsset?,
        canvasSize: Int = 2000,
        fit: ClipartFitOptions = ClipartFitOptions()
    ) -> ClipartCombination {
        var layers: [ClipartResolvedLayer] = []
        var warnings: [String] = []
        let idPlacement = ClipartPlacement.identity(size: canvasSize)

        let bodyAsset = gender.bodiesBySkin[skinCode]
        let faceAsset = ageGroup?.facesBySkin[skinCode]
        let bodyTopY = bodyAsset.flatMap { partMetrics(for: $0.url)?.y0 }
        let outfitScrubY: Int? = (fit.cleanStrayPixels && bodyTopY != nil) ? max(0, bodyTopY! - 120) : nil

        if let bodyAsset {
            layers.append(ClipartResolvedLayer(slot: "Body", asset: bodyAsset, placement: idPlacement, scrubAboveY: nil))
        } else {
            warnings.append("Missing body for Skin \(skinCode)")
        }
        if let ageGroup {
            if let faceAsset {
                layers.append(ClipartResolvedLayer(slot: "Face", asset: faceAsset, placement: idPlacement, scrubAboveY: nil))
            } else {
                warnings.append("Missing \(ageGroup.name) face for Skin \(skinCode)")
            }
        }
        if let eye {
            layers.append(ClipartResolvedLayer(slot: "Eyes", asset: eye, placement: idPlacement, scrubAboveY: nil))
        }
        if let hair {
            layers.append(ClipartResolvedLayer(slot: "Hair", asset: hair, placement: idPlacement, scrubAboveY: nil))
        }

        if let baseOutfit {
            let p = computeOutfitPlacement(outfit: baseOutfit, body: bodyAsset, isOuter: false, canvasSize: canvasSize, fit: fit)
            layers.append(ClipartResolvedLayer(slot: "Outfit", asset: baseOutfit, placement: p, scrubAboveY: outfitScrubY))
        } else if outerLayer != nil {
            warnings.append("Outer layer selected without base shirt")
        }
        if let outerLayer {
            let p = computeOutfitPlacement(outfit: outerLayer, body: bodyAsset, isOuter: true, canvasSize: canvasSize, fit: fit)
            layers.append(ClipartResolvedLayer(slot: "Outer", asset: outerLayer, placement: p, scrubAboveY: outfitScrubY))
        }
        if let accessory {
            layers.append(ClipartResolvedLayer(slot: "Accessory", asset: accessory, placement: idPlacement, scrubAboveY: outfitScrubY))
        }

        if let job, !job.handsBySkin.isEmpty {
            if let hand = job.handsBySkin[skinCode] {
                layers.append(ClipartResolvedLayer(slot: "Hand", asset: hand, placement: idPlacement, scrubAboveY: nil))
            } else {
                warnings.append("Missing hand overlay for Skin \(skinCode)")
            }
        }
        if let hat {
            let p = computeHatPlacement(hat: hat, face: faceAsset, eye: eye, canvasSize: canvasSize, fit: fit)
            layers.append(ClipartResolvedLayer(slot: "Hat", asset: hat, placement: p, scrubAboveY: nil))
        }

        let skinToken = String(format: "Skin%02d", skinCode)
        var parts = [gender.name, skinToken]
        if let ageGroup { parts.append(ageGroup.name.replacingOccurrences(of: " ", with: "")) }
        if let eye { parts.append(eye.slug) }
        if let hair { parts.append(hair.slug) }
        if let job { parts.append(job.name.replacingOccurrences(of: " ", with: "-")) }
        if let baseOutfit { parts.append(baseOutfit.slug) }
        if let outerLayer { parts.append(outerLayer.slug) }
        if let accessory { parts.append(accessory.slug) }
        if let hat { parts.append(hat.slug) }
        let stem = parts.joined(separator: "_")

        return ClipartCombination(
            id: stem,
            filenameStem: stem,
            gender: gender.name,
            skinCode: skinCode,
            age: ageGroup?.name ?? "",
            eyeName: eye?.name ?? "",
            job: job?.name ?? "",
            baseOutfitName: baseOutfit?.name ?? "",
            outerLayerName: outerLayer?.name ?? "",
            accessoryName: accessory?.name ?? "",
            hatName: hat?.name ?? "",
            hairName: hair?.name ?? "",
            layers: layers,
            warnings: warnings
        )
    }

    /// Fast O(1)-style combination count across current job, current gender, or entire library (zero image/metric I/O).
    static func estimateCombinationCount(library: ClipartLibrary, filter: ClipartBatchFilter) -> (total: Int, capped: Int) {
        let genders: [ClipartGenderPack]
        switch filter.scope {
        case .allLibrary:
            genders = library.genders
        case .currentGender, .currentJob:
            genders = library.genders.filter { $0.id == filter.genderID }
        }
        var total = 0
        for gender in genders {
            let skins = gender.skinCodes.filter { filter.skinCodes.isEmpty || filter.skinCodes.contains($0) }
            let ages = gender.ageGroups.filter { filter.scope == .allLibrary || filter.ageIDs.isEmpty || filter.ageIDs.contains($0.id) }
            let jobs: [ClipartJob] = filter.scope == .currentJob
                ? gender.jobs.filter { $0.id == filter.jobID }
                : gender.jobs
            for job in jobs {
                let bases: [ClipartAsset] = (filter.scope == .currentJob && !filter.allBaseOutfits)
                    ? job.baseOutfits.filter { $0.id == filter.singleBaseOutfitID }
                    : job.baseOutfits
                let effectiveBases = bases.isEmpty ? Array(job.baseOutfits.prefix(1)) : bases

                var outerCount = 0
                if filter.includeNoOuter && !(job.borrowsBaseOutfits && filter.includeAllOuters && !job.outerLayers.isEmpty) { outerCount += 1 }
                if filter.includeAllOuters { outerCount += job.outerLayers.count }
                outerCount = max(1, outerCount)

                var accCount = 0
                if filter.includeNoAccessory { accCount += 1 }
                if filter.includeAllAccessories { accCount += job.accessories.count }
                accCount = max(1, accCount)

                var hats: [ClipartAsset?] = []
                if filter.includeNoHat { hats.append(nil) }
                if filter.includeAllHats { hats.append(contentsOf: job.hats.map { Optional($0) }) }
                if hats.isEmpty { hats = [nil] }
                let hatCodes = Set(job.hats.compactMap(\.indexCode))

                var baseHatPairs = 0
                for b in effectiveBases {
                    for h in hats {
                        if filter.matchUniformHatColor, let h, let bIdx = b.indexCode, let hIdx = h.indexCode,
                           hatCodes.contains(bIdx) && bIdx != hIdx { continue }
                        baseHatPairs += 1
                    }
                }

                var ageEyeCount = 0
                for age in ages {
                    if filter.allEyes || filter.scope != .currentJob {
                        ageEyeCount += max(1, age.eyes.count)
                    } else {
                        let matched = age.eyes.filter { $0.id == filter.singleEyeID }.count
                        ageEyeCount += max(1, matched)
                    }
                }
                total += skins.count * ageEyeCount * baseHatPairs * outerCount * accCount
            }
        }
        let capped = (filter.maxCount > 0 && total > filter.maxCount) ? filter.maxCount : total
        return (total, capped)
    }

    /// Generates all rule-valid combinations across the chosen scope (current job, current gender, or full library).
    static func generateBatchCombinations(library: ClipartLibrary, filter: ClipartBatchFilter) -> [ClipartCombination] {
        let genders: [ClipartGenderPack] = filter.scope == .allLibrary
            ? library.genders
            : library.genders.filter { $0.id == filter.genderID }

        var all: [ClipartCombination] = []
        for gender in genders {
            let skins = gender.skinCodes.filter { filter.skinCodes.isEmpty || filter.skinCodes.contains($0) }
            let ages = gender.ageGroups.filter { filter.scope == .allLibrary || filter.ageIDs.isEmpty || filter.ageIDs.contains($0.id) }
            let jobs: [ClipartJob] = filter.scope == .currentJob
                ? gender.jobs.filter { $0.id == filter.jobID }
                : gender.jobs
            for job in jobs {
                let bases: [ClipartAsset] = (filter.scope == .currentJob && !filter.allBaseOutfits)
                    ? job.baseOutfits.filter { $0.id == filter.singleBaseOutfitID }
                    : job.baseOutfits
                let effectiveBases = bases.isEmpty ? Array(job.baseOutfits.prefix(1)) : bases

                var outers: [ClipartAsset?] = []
                if filter.includeNoOuter { outers.append(nil) }
                if filter.includeAllOuters { outers.append(contentsOf: job.outerLayers.map { Optional($0) }) }
                if outers.isEmpty { outers = [nil] }

                var accs: [ClipartAsset?] = []
                if filter.includeNoAccessory { accs.append(nil) }
                if filter.includeAllAccessories { accs.append(contentsOf: job.accessories.map { Optional($0) }) }
                if accs.isEmpty { accs = [nil] }

                var hats: [ClipartAsset?] = []
                if filter.includeNoHat { hats.append(nil) }
                if filter.includeAllHats { hats.append(contentsOf: job.hats.map { Optional($0) }) }
                if hats.isEmpty { hats = [nil] }

                let eyeIDs: Set<String> = (filter.allEyes || filter.scope != .currentJob)
                    ? []
                    : Set([filter.singleEyeID].filter { !$0.isEmpty })

                all.append(contentsOf: generateCombinations(
                    gender: gender, skinCodes: skins, ageGroups: ages,
                    selectedEyeIDs: eyeIDs, selectedHairIDs: [filter.hairID],
                    job: job, baseOutfits: effectiveBases,
                    outerLayers: outers, accessories: accs, hats: hats,
                    matchUniformHatColor: filter.matchUniformHatColor,
                    randomize: false, maxCount: nil,
                    canvasSize: library.canvasSize, fit: filter.fit
                ))
            }
        }
        if filter.randomize { all.shuffle() }
        if filter.maxCount > 0 && all.count > filter.maxCount {
            return Array(all.prefix(filter.maxCount))
        }
        return all
    }

    /// Generates all rule-valid combinations for one job's selected trait subsets.
    static func generateCombinations(
        gender: ClipartGenderPack,
        skinCodes: [Int],
        ageGroups: [ClipartAgeGroup],
        selectedEyeIDs: Set<String>,
        selectedHairIDs: Set<String?>,
        job: ClipartJob,
        baseOutfits: [ClipartAsset],
        outerLayers: [ClipartAsset?],
        accessories: [ClipartAsset?],
        hats: [ClipartAsset?],
        matchUniformHatColor: Bool,
        randomize: Bool,
        maxCount: Int?,
        canvasSize: Int = 2000,
        fit: ClipartFitOptions = ClipartFitOptions()
    ) -> [ClipartCombination] {
        let hairChoices: [ClipartAsset?] = selectedHairIDs.isEmpty
            ? [nil]
            : selectedHairIDs.compactMap { id in id == nil ? Optional<ClipartAsset>.none : gender.hairs.first { $0.id == id } }
        let effectiveHairs: [ClipartAsset?] = hairChoices.isEmpty ? [nil] : hairChoices
        let effectiveOuters: [ClipartAsset?] = outerLayers.isEmpty ? [nil] : outerLayers
        let effectiveAccessories: [ClipartAsset?] = accessories.isEmpty ? [nil] : accessories
        let effectiveHats: [ClipartAsset?] = hats.isEmpty ? [nil] : hats

        var results: [ClipartCombination] = []
        for skin in skinCodes {
            for age in ageGroups {
                let eyesForAge = age.eyes.filter { selectedEyeIDs.isEmpty || selectedEyeIDs.contains($0.id) }
                let eyeList = eyesForAge.isEmpty ? Array(age.eyes.prefix(1)) : eyesForAge
                for eye in eyeList {
                    for hair in effectiveHairs {
                        for base in baseOutfits {
                            for outer in effectiveOuters {
                                if job.borrowsBaseOutfits && outer == nil && effectiveOuters.contains(where: { $0 != nil }) {
                                    continue
                                }
                                for acc in effectiveAccessories {
                                    for hat in effectiveHats {
                                        if matchUniformHatColor, let hat, let bIdx = base.indexCode, let hIdx = hat.indexCode {
                                            let jobHatCodes = Set(job.hats.compactMap(\.indexCode))
                                            if jobHatCodes.contains(bIdx) && bIdx != hIdx { continue }
                                        }
                                        results.append(buildCombination(
                                            gender: gender, skinCode: skin, ageGroup: age, eye: eye,
                                            hair: hair, job: job, baseOutfit: base,
                                            outerLayer: outer, accessory: acc, hat: hat,
                                            canvasSize: canvasSize, fit: fit
                                        ))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if randomize { results.shuffle() }
        if let maxCount, maxCount > 0, results.count > maxCount {
            return Array(results.prefix(maxCount))
        }
        return results
    }

    /// Loads `url` as a `CGImage`, optionally scrubbing isolated stray dust pixels strictly above `scrubAboveY` (top-down px).
    static func loadLayerImage(_ url: URL, scrubAboveY: Int?) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        guard let scrubAboveY, scrubAboveY > 0, scrubAboveY < cg.height else { return cg }
        // Fast check via cached metrics: only copy & scrub if actual pixels exist above `scrubAboveY`.
        if let m = partMetrics(for: url), m.y0 >= scrubAboveY { return cg }
        return autoreleasepool {
            let w = cg.width, h = cg.height
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return cg }
            let full = CGRect(x: 0, y: 0, width: w, height: h)
            ctx.clear(full)
            ctx.draw(cg, in: full)
            // Core Graphics origin is bottom-left, so top-down y in [0..scrubAboveY] maps to CG y in [h - scrubAboveY .. h].
            ctx.clear(CGRect(x: 0, y: CGFloat(h - scrubAboveY), width: CGFloat(w), height: CGFloat(scrubAboveY)))
            return ctx.makeImage() ?? cg
        }
    }

    /// Renders a single combination to a `CGImage` fitting inside `pixelSize` max edge (preserving rectangular aspect ratio for multi-subject lineups).
    static func composite(_ combination: ClipartCombination, pixelSize: Int, documentSize: Int = 2000) throws -> CGImage {
        let docW = combination.canvasWidth > 0 ? combination.canvasWidth : max(1, documentSize)
        let docH = combination.canvasHeight > 0 ? combination.canvasHeight : max(1, documentSize)
        let scale = Double(max(1, pixelSize)) / Double(max(docW, docH))
        let outW = max(1, Int((Double(docW) * scale).rounded()))
        let outH = max(1, Int((Double(docH) * scale).rounded()))
        return try composite(combination, outputWidth: outW, outputHeight: outH, documentWidth: docW, documentHeight: docH)
    }

    /// Renders a combination to an exact `outputWidth × outputHeight` `CGImage`, applying non-destructive placements and horizontal flips.
    static func composite(
        _ combination: ClipartCombination,
        outputWidth: Int,
        outputHeight: Int,
        documentWidth: Int,
        documentHeight: Int
    ) throws -> CGImage {
        try autoreleasepool {
            guard let context = CGContext(
                data: nil, width: outputWidth, height: outputHeight,
                bitsPerComponent: 8, bytesPerRow: outputWidth * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { throw ExportError.render }
            let fullRect = CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight)
            context.clear(fullRect)
            context.interpolationQuality = .high
            let ratioX = Double(outputWidth) / Double(max(1, documentWidth))
            let ratioY = Double(outputHeight) / Double(max(1, documentHeight))

            for item in combination.layers {
                guard let img = loadLayerImage(item.asset.url, scrubAboveY: item.scrubAboveY) else { continue }
                let p = item.placement
                let drawW = p.width * ratioX
                let drawH = p.height * ratioY
                let drawX = p.originX * ratioX
                let drawY = Double(outputHeight) - (p.originY * ratioY + drawH)
                if p.flipX {
                    context.saveGState()
                    context.translateBy(x: drawX + drawW, y: drawY)
                    context.scaleBy(x: -1, y: 1)
                    context.draw(img, in: CGRect(x: 0, y: 0, width: drawW, height: drawH))
                    context.restoreGState()
                } else {
                    context.draw(img, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
                }
            }
            guard let output = context.makeImage() else { throw ExportError.render }
            return output
        }
    }

    /// Batch exports all `combinations` into `destination` with full customizable format (PNG/TIFF/PDF/JPEG),
    /// color space (sRGB or CMYK + ICC + TAC + Pure Black Lock), DPI, pixel resolution, DTG alpha mode,
    /// optional Gender/Job subfolder organization, bounded parallel workers, and POD-ready `manifest.csv`.
    static func batchExport(
        combinations: [ClipartCombination],
        to destination: URL,
        canvasSize: Int,
        settings: ClipartBatchExportSettings,
        progress: @Sendable @escaping (Int, Int, String) -> Void
    ) async throws -> Int {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let useCMYK = settings.colorMode == .cmyk && settings.format.supportsCMYK
        let activeProfile: CMYKProfile? = useCMYK ? (settings.cmykProfile ?? CMYK.chosen) : nil
        if useCMYK && activeProfile == nil { throw CMYKError.notCMYK }

        let total = combinations.count
        let isDynamicBatch = !(combinations.first?.dynamicSlotOrder.isEmpty ?? true)
        let dynamicCols: [String] = combinations.first?.dynamicSlotOrder ?? []
        let header: String
        if isDynamicBatch {
            header = (["filename", "subfolder"] + dynamicCols + ["size_px", "dpi", "format", "color_space", "icc_profile"])
                .map(csvEscape).joined(separator: ",")
        } else {
            header = "filename,subfolder,gender,skin,age,eyes,hair,job,base_outfit,outer_layer,accessory,hat,hat_scale,size_px,dpi,format,color_space,icc_profile"
        }
        var rows = [String](repeating: "", count: total)
        let concurrency = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))

        // Pre-create destination subfolders to avoid concurrent mkdir races.
        if settings.organizeSubfolders {
            var uniqueDirs = Set<URL>()
            for combo in combinations {
                if let dynSub = combo.dynamicSubfolder {
                    if !dynSub.isEmpty {
                        uniqueDirs.insert(destination.appendingPathComponent(dynSub, isDirectory: true))
                    }
                } else {
                    let jobClean = combo.job.replacingOccurrences(of: "/", with: "-")
                    uniqueDirs.insert(destination.appendingPathComponent(combo.gender, isDirectory: true)
                        .appendingPathComponent(jobClean, isDirectory: true))
                }
            }
            for dir in uniqueDirs {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }

        let completedCount = ManagedCounter()

        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var nextIndex = 0
            func enqueue(_ idx: Int) {
                let combo = combinations[idx]
                group.addTask(priority: .userInitiated) {
                    try Task.checkCancellation()
                    let ext = settings.format.fileExtension
                    let fileName = "\(combo.filenameStem).\(ext)"
                    let subRel: String
                    let outDir: URL
                    if settings.organizeSubfolders {
                        if let dynSub = combo.dynamicSubfolder {
                            subRel = dynSub
                            outDir = dynSub.isEmpty ? destination : destination.appendingPathComponent(dynSub, isDirectory: true)
                        } else {
                            let jobClean = combo.job.replacingOccurrences(of: "/", with: "-")
                            subRel = "\(combo.gender)/\(jobClean)"
                            outDir = destination.appendingPathComponent(combo.gender, isDirectory: true)
                                .appendingPathComponent(jobClean, isDirectory: true)
                        }
                    } else {
                        subRel = ""
                        outDir = destination
                    }
                    let outURL = outDir.appendingPathComponent(fileName)

                    let docW = combo.canvasWidth > 0 ? combo.canvasWidth : canvasSize
                    let docH = combo.canvasHeight > 0 ? combo.canvasHeight : canvasSize
                    let outW: Int
                    let outH: Int
                    if settings.outputSizePx > 0 {
                        let scale = Double(settings.outputSizePx) / Double(max(docW, docH))
                        outW = max(1, Int((Double(docW) * scale).rounded()))
                        outH = max(1, Int((Double(docH) * scale).rounded()))
                    } else {
                        outW = docW
                        outH = docH
                    }

                    try autoreleasepool {
                        let composited = try composite(combo, outputWidth: outW, outputHeight: outH, documentWidth: docW, documentHeight: docH)
                        let data = try encodeBatchOutput(composited, settings: settings, cmykProfile: activeProfile)
                        try data.write(to: outURL, options: .atomic)
                    }

                    let done = completedCount.increment()
                    progress(done, total, fileName)

                    let row: String
                    if isDynamicBatch {
                        let slotVals = dynamicCols.map { combo.dynamicMetadata[$0] ?? "" }
                        row = ([fileName, subRel] + slotVals + [
                            "\(outW)x\(outH)",
                            "\(Int(settings.dpi.rounded()))",
                            settings.format.rawValue,
                            useCMYK ? "CMYK" : "sRGB",
                            activeProfile?.name ?? ""
                        ]).map(csvEscape).joined(separator: ",")
                    } else {
                        let hatScale = combo.layers.first(where: { $0.slot == "Hat" })?.placement.scale ?? 1.0
                        row = [
                            fileName, subRel, combo.gender, String(format: "%03d", combo.skinCode), combo.age,
                            combo.eyeName, combo.hairName, combo.job, combo.baseOutfitName,
                            combo.outerLayerName, combo.accessoryName, combo.hatName,
                            String(format: "%.2f", hatScale),
                            "\(outW)x\(outH)",
                            "\(Int(settings.dpi.rounded()))",
                            settings.format.rawValue,
                            useCMYK ? "CMYK" : "sRGB",
                            activeProfile?.name ?? ""
                        ].map(csvEscape).joined(separator: ",")
                    }
                    return (idx, row)
                }
            }

            while nextIndex < min(concurrency, total) {
                enqueue(nextIndex)
                nextIndex += 1
            }
            for try await (idx, row) in group {
                rows[idx] = row
                if nextIndex < total {
                    enqueue(nextIndex)
                    nextIndex += 1
                }
            }
        }

        if settings.writeManifest {
            let csvURL = destination.appendingPathComponent("manifest.csv")
            try ([header] + rows).joined(separator: "\n").write(to: csvURL, atomically: true, encoding: .utf8)
        }
        progress(total, total, "Done")
        return total
    }

    private final class ManagedCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() -> Int {
            lock.withLock { value += 1; return value }
        }
    }

    private static func encodeBatchOutput(_ image: CGImage, settings: ClipartBatchExportSettings, cmykProfile: CMYKProfile?) throws -> Data {
        let dpi = settings.dpi > 0 ? settings.dpi : 300
        let matte = settings.matte.cgColor
        switch settings.format {
        case .png:
            let processed = try PODPrint.applyAlphaMode(image, mode: settings.alphaMode, dpi: dpi, lpi: settings.halftoneLPI)
            return try encodeImage(processed, type: .png, dpi: dpi, lzw: false, jpegQuality: nil)
        case .tiff:
            let outImg = try cmykProfile.map { try PODPrint.convertCMYK(image, to: $0, over: matte, options: settings.podCMYK) } ?? image
            return try encodeImage(outImg, type: .tiff, dpi: dpi, lzw: true, jpegQuality: nil)
        case .jpeg:
            let outImg: CGImage
            if let cmykProfile {
                outImg = try PODPrint.convertCMYK(image, to: cmykProfile, over: matte, options: settings.podCMYK)
            } else {
                outImg = try flattenOverMatte(image, matte: matte)
            }
            return try encodeImage(outImg, type: .jpeg, dpi: dpi, lzw: false, jpegQuality: settings.jpegQuality)
        case .pdf:
            let pointsPerPx = 72.0 / dpi
            var page = CGRect(x: 0, y: 0, width: CGFloat(image.width) * pointsPerPx, height: CGFloat(image.height) * pointsPerPx)
            let data = NSMutableData()
            guard let consumer = CGDataConsumer(data: data),
                  let ctx = CGContext(consumer: consumer, mediaBox: &page, nil) else { throw ExportError.encode }
            ctx.beginPDFPage(nil)
            if let cmykProfile {
                let cmykImg = try PODPrint.convertCMYK(image, to: cmykProfile, over: matte, options: settings.podCMYK)
                ctx.draw(cmykImg, in: page)
            } else {
                ctx.draw(image, in: page)
            }
            ctx.endPDFPage()
            ctx.closePDF()
            return data as Data
        }
    }

    private static func flattenOverMatte(_ image: CGImage, matte: CGColor) throws -> CGImage {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ExportError.render }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(matte)
        ctx.fill(bounds)
        ctx.draw(image, in: bounds)
        guard let out = ctx.makeImage() else { throw ExportError.render }
        return out
    }

    // MARK: Helpers

    private static func encodeImage(_ image: CGImage, type: UTType, dpi: Double, lzw: Bool, jpegQuality: Double?) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw ExportError.encode
        }
        var props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        if lzw {
            props[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5]
        }
        if let q = jpegQuality {
            props[kCGImageDestinationLossyCompressionQuality] = min(1.0, max(0.1, q))
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ExportError.encode }
        return data as Data
    }

    private static func csvEscape(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    private static func subdirectories(in folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func findSubdirectory(in folder: URL, matching name: String) -> URL? {
        let lower = name.lowercased()
        return subdirectories(in: folder).first { $0.lastPathComponent.lowercased() == lower }
    }

    private static func pngAssets(in folder: URL) -> [ClipartAsset] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { url in
                let stem = url.deletingPathExtension().lastPathComponent
                return ClipartAsset(id: url.path, name: stem, url: url, indexCode: ClipartAsset.parseIndex(from: stem))
            }
    }

    private static func imagePixelWidth(_ url: URL) -> Int? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        return props[kCGImagePropertyPixelWidth] as? Int
    }

    // MARK: Google Drive Stream & Direct Drive Link Cache

    static var driveCacheRoot: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("CompositorClipart", isDirectory: true)
    }

    private static var studioPodRoot: URL {
        if let override = ProcessInfo.processInfo.environment["COMPOSITOR_STUDIO_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override).appendingPathComponent("pod", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects/Compositor-Studio/pod", isDirectory: true)
    }

    static var driveSyncScriptPath: String {
        studioPodRoot.appendingPathComponent("drive_sync.py").path
    }

    static var drivePipelineScriptPath: String {
        studioPodRoot.appendingPathComponent("drive_batch_pipeline.py").path
    }

    /// One queued task in the visual Drive Pipeline tab.
    struct PipelineTaskItem: Identifiable, Equatable, Sendable {
        let id: UUID
        var name: String
        var sourceURL: String
        var outputDriveURL: String
        var gender: String
        var job: String
        var dtgMode: String
        var limit: Int
        var status: String

        init(id: UUID = UUID(), name: String = "Task_01", sourceURL: String = "", outputDriveURL: String = "",
             gender: String = "all", job: String = "all", dtgMode: String = "smooth", limit: Int = 50, status: String = "PENDING") {
            self.id = id; self.name = name; self.sourceURL = sourceURL; self.outputDriveURL = outputDriveURL
            self.gender = gender; self.job = job; self.dtgMode = dtgMode; self.limit = limit; self.status = status
        }
    }

    /// Runs a single Drive Pipeline task via `drive_batch_pipeline.py` (download -> Auto-Fit render -> upload -> auto-clean cache).
    static func runPipelineTask(
        _ task: PipelineTaskItem,
        localFallbackRoot: URL?,
        onLog: @Sendable @escaping (String) -> Void
    ) async throws -> String {
        guard FileManager.default.fileExists(atPath: drivePipelineScriptPath) else {
            throw NSError(domain: "ClipartPipeline", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Missing pipeline script at \(drivePipelineScriptPath)"])
        }
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let py = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
            process.executableURL = URL(fileURLWithPath: py)
            var args = [
                drivePipelineScriptPath,
                "--task-name", task.name.isEmpty ? "Task" : task.name,
                "--source-drive", task.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines),
                "--gender", task.gender.isEmpty ? "all" : task.gender,
                "--job", task.job.isEmpty ? "all" : task.job,
                "--dpi", "300",
                "--dtg-mode", task.dtgMode.isEmpty ? "smooth" : task.dtgMode,
                "--limit", "\(max(0, task.limit))",
                "--shuffle",
            ]
            let outDrive = task.outputDriveURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !outDrive.isEmpty {
                args.append(contentsOf: ["--output-drive", outDrive])
            } else if let localFallbackRoot {
                args.append(contentsOf: ["--local-out", localFallbackRoot.appendingPathComponent(task.name).path, "--keep-local"])
            }
            process.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = (env["PATH"].map { $0 + ":" } ?? "") + "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            final class LastLine: @unchecked Sendable {
                private let lock = NSLock()
                var text = ""
                func set(_ s: String) { lock.withLock { text = s } }
                func get() -> String { lock.withLock { text } }
            }
            let last = LastLine()
            outPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                guard !d.isEmpty, let chunk = String(data: d, encoding: .utf8) else { return }
                for raw in chunk.split(separator: "\n") {
                    let s = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty {
                        last.set(s)
                        onLog(s)
                    }
                }
            }
            try process.run()
            process.waitUntilExit()
            outPipe.fileHandleForReading.readabilityHandler = nil
            let errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus != 0 {
                throw NSError(domain: "ClipartPipeline", code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? last.get() : errText])
            }
            return last.get()
        }.value
    }

    /// One mounted Google Drive for Desktop account discovered in `~/Library/CloudStorage/`.
    struct DriveStreamAccount: Identifiable, Hashable, Sendable {
        let id: String
        let email: String
        let rootURL: URL
        let preferredStartURL: URL
    }

    /// Discovers ALL mounted Google Drive for Desktop Stream accounts (supports up to 4 concurrent accounts
    /// and both English "My Drive" and Vietnamese "Drive của tôi" locales).
    static func googleDriveStreamAccounts() -> [DriveStreamAccount] {
        let cloud = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let entries = (try? FileManager.default.contentsOfDirectory(at: cloud, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return entries
            .filter { $0.lastPathComponent.hasPrefix("GoogleDrive-") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { dir in
                let email = dir.lastPathComponent.replacingOccurrences(of: "GoogleDrive-", with: "")
                // Detect localized Drive root ("My Drive", "Drive của tôi", etc.) or fall back to account root
                let subs = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
                let myDrive = subs.first { sub in
                    let low = sub.lastPathComponent.lowercased()
                    return low == "my drive" || low.contains("drive của tôi") || low.contains("drive cua toi")
                }
                return DriveStreamAccount(id: dir.path, email: email, rootURL: dir, preferredStartURL: myDrive ?? dir)
            }
    }

    /// Auto-detects first mounted Google Drive for Desktop Stream folder (backward-compatible helper).
    static func googleDriveStreamFolder() -> URL? {
        googleDriveStreamAccounts().first?.preferredStartURL
    }

    /// Computes total disk bytes used by temporary Google Drive clipart caches.
    static func driveCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: driveCacheRoot.path),
              let enumerator = fm.enumerator(at: driveCacheRoot, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    /// Deletes all downloaded Google Drive clipart caches to reclaim SSD space immediately.
    static func clearDriveCache() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: driveCacheRoot.path) {
            try fm.removeItem(at: driveCacheRoot)
        }
    }

    /// Extracts a Google Drive Folder ID from a full URL or bare ID string.
    static func extractDriveFolderID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let range = trimmed.range(of: #"/folders/([A-Za-z0-9_-]{10,})"#, options: .regularExpression) {
            return String(trimmed[range]).replacingOccurrences(of: "/folders/", with: "")
        }
        if let range = trimmed.range(of: #"[?&]id=([A-Za-z0-9_-]{10,})"#, options: .regularExpression) {
            let match = String(trimmed[range])
            if let eq = match.firstIndex(of: "=") { return String(match[match.index(after: eq)...]) }
        }
        if trimmed.range(of: #"^[A-Za-z0-9_-]{10,}$"#, options: .regularExpression) != nil {
            return trimmed
        }
        return nil
    }

    /// Fetches a Google Drive folder (via `drive_sync.py`: authenticated `gdrive` CLI or public `gdown`) into `driveCacheRoot`.
    static func fetchDriveFolder(
        _ urlOrID: String,
        statusUpdate: @Sendable @escaping (String) -> Void
    ) async throws -> URL {
        guard let folderID = extractDriveFolderID(from: urlOrID) else {
            throw NSError(domain: "ClipartDrive", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid Google Drive folder link or ID. Paste a link like https://drive.google.com/drive/folders/..."])
        }
        guard FileManager.default.fileExists(atPath: driveSyncScriptPath) else {
            throw NSError(domain: "ClipartDrive", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Missing helper script at \(driveSyncScriptPath)"])
        }
        let dest = driveCacheRoot.appendingPathComponent(folderID, isDirectory: true)
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let py = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
            process.executableURL = URL(fileURLWithPath: py)
            process.arguments = [driveSyncScriptPath, "download", urlOrID, "--out", dest.path]
            var env = ProcessInfo.processInfo.environment
            let extraPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            env["PATH"] = (env["PATH"].map { $0 + ":" } ?? "") + extraPath
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            final class Box: @unchecked Sendable {
                private let lock = NSLock()
                var path: String
                init(_ path: String) { self.path = path }
                func set(_ v: String) { lock.withLock { path = v } }
                func get() -> String { lock.withLock { path } }
            }
            let resolvedBox = Box(dest.path)
            var stderrText = ""

            let outHandle = outPipe.fileHandleForReading
            outHandle.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                for rawLine in chunk.split(separator: "\n") {
                    let line = String(rawLine)
                    if line.hasPrefix("PROGRESS ") {
                        let parts = line.dropFirst(9).split(separator: " ", maxSplits: 2)
                        if parts.count >= 2 {
                            let label = parts.count == 3 ? String(parts[2]) : ""
                            statusUpdate("Downloading from Drive (\(parts[0])/\(parts[1])) \(label)")
                        }
                    } else if line.hasPrefix("STATUS ") {
                        statusUpdate(String(line.dropFirst(7)))
                    } else if line.hasPrefix("READY ") {
                        resolvedBox.set(String(line.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }

            try process.run()
            process.waitUntilExit()
            outHandle.readabilityHandler = nil
            if let errData = try? errPipe.fileHandleForReading.readToEnd(), let text = String(data: errData, encoding: .utf8) {
                stderrText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if process.terminationStatus != 0 {
                throw NSError(domain: "ClipartDrive", code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: stderrText.isEmpty ? "Google Drive download failed." : stderrText])
            }
            return URL(fileURLWithPath: resolvedBox.get())
        }.value
    }
}
