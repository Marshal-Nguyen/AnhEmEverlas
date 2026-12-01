import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Compositor

/// Comprehensive tests for Universal Dynamic Clipart Engine v2, Multi-Subject Scene Composer,
/// Anti-Explosion Batch Guardrails, and Lark Catalog NAS→Drive Stream resolution across all 6 real folder archetypes.
struct DynamicClipartKitTests {

    // MARK: - Synthetic Fixture Helpers

    private func makeTestPNG(at url: URL, width: Int = 200, height: Int = 200, rect: CGRect, rgba: (UInt8, UInt8, UInt8, UInt8) = (220, 80, 60, 255)) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw NSError(domain: "TestPNG", code: 1) }
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(
            srgbRed: CGFloat(rgba.0) / 255, green: CGFloat(rgba.1) / 255,
            blue: CGFloat(rgba.2) / 255, alpha: CGFloat(rgba.3) / 255
        ))
        // Convert top-left rect into CG bottom-left rect
        let cgRect = CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height)
        ctx.fill(cgRect)
        guard let cg = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "TestPNG", code: 2)
        }
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
    }

    private func tempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CompositorDynamicTests_\(name)_\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Archetype 1: Multi-Edition Alphabet-Bucket Catalog (`2D SNOOPY DOG`)

    @Test func archetype1_CatalogBucketsConsolidateAndAutoLineup() throws {
        let root = try tempDir("SnoopyDog")
        defer { try? FileManager.default.removeItem(at: root) }

        try makeTestPNG(at: root.appendingPathComponent("preview.png"), rect: CGRect(x: 10, y: 10, width: 180, height: 180))
        for edition in ["CÙNG TỶ LỆ", "TỶ LỆ THỰC", "XMAS/CÙNG TỶ LỆ", "XMAS/TỶ LỆ THỰC"] {
            for (bucket, breeds) in [("A", ["Afghan 001", "Akita 001"]), ("B", ["Basset 001", "Beagle 001"]), ("D-F", ["Dalmatian 001"])] {
                for b in breeds {
                    let h: CGFloat = b.hasPrefix("Basset") ? 130 : 160
                    try makeTestPNG(at: root.appendingPathComponent("\(edition)/\(bucket)/\(b).png"),
                                    rect: CGRect(x: 40, y: 190 - h, width: 110, height: h))
                }
            }
        }
        // Artist clutter that MUST be ignored
        try makeTestPNG(at: root.appendingPathComponent("1. PSD/demo.png"), rect: CGRect(x: 0, y: 0, width: 20, height: 20))
        try makeTestPNG(at: root.appendingPathComponent("Thumbnail dogs/thumb.png"), rect: CGRect(x: 0, y: 0, width: 20, height: 20))

        let lib = try DynamicClipartKit.scan(root: root)
        #expect(lib.variants.count == 4, "Expected 4 editions, got \(lib.variants.map(\.name))")
        #expect(lib.referencePreviews.count == 1)
        #expect(lib.recommendedLayout == .autoLineup)
        for v in lib.variants {
            #expect(v.slots.count == 1, "Edition \(v.name) must collapse A/B/D-F into 1 Breed slot, got \(v.slots.map(\.name))")
            #expect(v.slots[0].isCatalogBucket)
            #expect(v.slots[0].groups.count == 3)
        }

        // Build 4-subject Lineup (2 Normal + 2 XMAS) and verify horizontal wide layout + bottom baseline alignment!
        let normalVar = try #require(lib.variants.first(where: { $0.name == "TỶ LỆ THỰC" }))
        let xmasVar = try #require(lib.variants.first(where: { $0.name.contains("XMAS") && $0.name.contains("TỶ LỆ THỰC") }))
        let subjects = [
            ClipartSceneKit.makeSubject(label: "Dog 1", variant: xmasVar),
            ClipartSceneKit.makeSubject(label: "Dog 2", variant: normalVar),
            ClipartSceneKit.makeSubject(label: "Dog 3", variant: normalVar),
            ClipartSceneKit.makeSubject(label: "Dog 4", variant: xmasVar),
        ]
        var layout = ClipartSceneLayoutSettings()
        layout.mode = .autoLineup
        layout.verticalAlign = .bottomBaseline
        layout.spacingPx = 20
        layout.framePreset = .autoTight

        let combo = try #require(ClipartSceneKit.buildSceneCombination(library: lib, subjects: subjects, layout: layout))
        #expect(combo.layers.count == 4)
        #expect(combo.canvasWidth > combo.canvasHeight, "4-dog lineup must expand canvas width: \(combo.canvasWidth)x\(combo.canvasHeight)")
        let groupNames = Set(combo.layers.compactMap(\.subjectGroupName))
        #expect(groupNames.count == 4)

        // Anti-Explosion Batch: 4 subjects × 5 breeds = 625 Cartesian space, capped strictly to 8 unique diverse scenes!
        let batchCfg = ClipartSceneBatchConfig(strategy: .stratifiedSample, targetCount: 8, seed: 123, uniqueSubjectsInScene: true)
        let est = ClipartSceneKit.estimateSceneBatch(library: lib, subjects: subjects, batchConfig: batchCfg)
        #expect(est.totalSpace == 625)
        #expect(est.plannedExports == 8)

        let run1 = ClipartSceneKit.generateSceneBatchCombinations(library: lib, subjects: subjects, layout: layout, batchConfig: batchCfg)
        let run2 = ClipartSceneKit.generateSceneBatchCombinations(library: lib, subjects: subjects, layout: layout, batchConfig: batchCfg)
        #expect(run1.count == 8)
        #expect(run1.map(\.filenameStem) == run2.map(\.filenameStem), "Seeded stratified sampling must be 100% reproducible")
        // Verify zero duplicate breeds within the same 4-dog scene
        for scene in run1 {
            let names = scene.layers.map { $0.asset.name.lowercased() }
            #expect(Set(names).count == 4, "Unique-per-scene must prevent duplicate dogs in \(names)")
        }
    }

    // MARK: - Archetype 2: Shape-Locked Multi-Part (`GEMSTONE CAT` & `DOLL`)

    @Test func archetype2_ShapeLockedCatAndDollPairCleanly() throws {
        // Test Cat shape-lock with typo `scottidh fold` + combined `Short hair - Scottish`
        let catRoot = try tempDir("GemstoneCat")
        defer { try? FileManager.default.removeItem(at: catRoot) }

        for shape in ["Long hair", "Persian", "Scottish Fold", "Short hair", "Sphynx"] {
            try makeTestPNG(at: catRoot.appendingPathComponent("2000/\(shape)/\(shape) 001.png"), rect: CGRect(x: 40, y: 40, width: 120, height: 140))
            try makeTestPNG(at: catRoot.appendingPathComponent("2000/\(shape)/\(shape) 002.png"), rect: CGRect(x: 40, y: 40, width: 120, height: 140))
        }
        try makeTestPNG(at: catRoot.appendingPathComponent("EYES/Long hair/eyes 001.png"), rect: CGRect(x: 70, y: 70, width: 60, height: 20))
        try makeTestPNG(at: catRoot.appendingPathComponent("EYES/Persian/eyes 001.png"), rect: CGRect(x: 70, y: 70, width: 60, height: 20))
        try makeTestPNG(at: catRoot.appendingPathComponent("EYES/scottidh fold/eyes 001.png"), rect: CGRect(x: 70, y: 70, width: 60, height: 20))
        try makeTestPNG(at: catRoot.appendingPathComponent("EYES/Short hair/eyes 001.png"), rect: CGRect(x: 70, y: 70, width: 60, height: 20))
        try makeTestPNG(at: catRoot.appendingPathComponent("EYES/Sphynx/eyes 001.png"), rect: CGRect(x: 70, y: 70, width: 60, height: 20))
        try makeTestPNG(at: catRoot.appendingPathComponent("Thumbnail eyes/thumb 001.png"), rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        try makeTestPNG(at: catRoot.appendingPathComponent("PSD/cat.png"), rect: CGRect(x: 0, y: 0, width: 10, height: 10))

        let catLib = try DynamicClipartKit.scan(root: catRoot)
        #expect(catLib.variants.count == 1)
        let catVar = try #require(catLib.variants.first)
        #expect(catVar.shapeOptions.count == 5)
        #expect(catVar.slots.count == 2, "Must pair 2000 + EYES into 2 shape-locked slots, got \(catVar.slots.map(\.name))")

        // Verify fuzzy typo match for `scottidh fold` -> `scottish fold`!
        let eyesSlot = try #require(catVar.slots.first(where: { $0.name.lowercased().contains("eye") }))
        let scottishGroups = eyesSlot.groupsMatching(shapeKey: "scottish fold")
        #expect(scottishGroups.count == 1 && scottishGroups[0].name.lowercased().contains("scottidh"))

        // Test DOLL: `body/{heavy, muscle}` + `underwear/{heavy, muscle}`
        let dollRoot = try tempDir("Doll")
        defer { try? FileManager.default.removeItem(at: dollRoot) }
        for bType in ["heavy", "muscle"] {
            try makeTestPNG(at: dollRoot.appendingPathComponent("body/\(bType)/\(bType) 001.png"), rect: CGRect(x: 30, y: 20, width: 140, height: 160))
            try makeTestPNG(at: dollRoot.appendingPathComponent("underwear/\(bType)/underwear 001.png"), rect: CGRect(x: 50, y: 110, width: 100, height: 40))
        }
        let dollLib = try DynamicClipartKit.scan(root: dollRoot)
        #expect(dollLib.variants.count == 1)
        #expect(dollLib.variants[0].shapeOptions.map(\.id) == ["heavy", "muscle"])
        #expect(dollLib.variants[0].slots.count == 2)
    }

    // MARK: - Archetype 3: Role-Scoped Shared Library + Intra-Folder Semantic Splitting (`2D HUMAN SNOOPY FAMILY`)

    @Test func archetype3_FamilyRoleScopedHairAndSemanticOutfitSplit() throws {
        let root = try tempDir("SnoopyFamily")
        defer { try? FileManager.default.removeItem(at: root) }

        // Numbered shared Hair + ignored PSD
        try makeTestPNG(at: root.appendingPathComponent("1. PSD/ignored.png"), rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        try makeTestPNG(at: root.appendingPathComponent("2. HAIR/MAN/black/hair 001.png"), rect: CGRect(x: 50, y: 10, width: 100, height: 60))
        try makeTestPNG(at: root.appendingPathComponent("2. HAIR/BEARDS/black/beard 001.png"), rect: CGRect(x: 60, y: 50, width: 80, height: 40))
        try makeTestPNG(at: root.appendingPathComponent("2. HAIR/WOMAN/blonde/hair 001.png"), rect: CGRect(x: 40, y: 10, width: 120, height: 90))

        // MAN with mixed `pant` + `tshirt` in `outfit/`, plus `glasses.png` + `shoes.png` at root, plus `XMAS outfit/`
        try makeTestPNG(at: root.appendingPathComponent("MAN/body/body 001.png"), rect: CGRect(x: 50, y: 30, width: 100, height: 150))
        try makeTestPNG(at: root.appendingPathComponent("MAN/outfit/pant 001.png"), rect: CGRect(x: 50, y: 120, width: 100, height: 60))
        try makeTestPNG(at: root.appendingPathComponent("MAN/outfit/tshirt 001.png"), rect: CGRect(x: 50, y: 70, width: 100, height: 60))
        try makeTestPNG(at: root.appendingPathComponent("MAN/XMAS outfit/sweater 001.png"), rect: CGRect(x: 50, y: 70, width: 100, height: 60))
        try makeTestPNG(at: root.appendingPathComponent("MAN/glasses.png"), rect: CGRect(x: 70, y: 40, width: 60, height: 20))
        try makeTestPNG(at: root.appendingPathComponent("MAN/shoes.png"), rect: CGRect(x: 50, y: 165, width: 100, height: 20))

        // WOMAN
        try makeTestPNG(at: root.appendingPathComponent("WOMAN/body/body 001.png"), rect: CGRect(x: 55, y: 35, width: 90, height: 145))
        try makeTestPNG(at: root.appendingPathComponent("WOMAN/outfit/tshirt 001.png"), rect: CGRect(x: 55, y: 75, width: 90, height: 55))

        let lib = try DynamicClipartKit.scan(root: root)
        let man = try #require(lib.variants.first(where: { $0.name == "MAN" }))
        let woman = try #require(lib.variants.first(where: { $0.name == "WOMAN" }))

        let manSlotNames = man.slots.map(\.name)
        // MAN must have split Pants + Top/Shirt + Shoes + Glasses + Role-scoped Hair + Beards!
        #expect(manSlotNames.contains(where: { $0.contains("Pants") }))
        #expect(manSlotNames.contains(where: { $0.contains("Top / Shirt") }))
        #expect(manSlotNames.contains(where: { $0.contains("Glasses") }))
        #expect(manSlotNames.contains(where: { $0.contains("Shoes") }))
        #expect(manSlotNames.contains(where: { $0.lowercased().contains("hair") }))
        #expect(manSlotNames.contains(where: { $0.lowercased().contains("beard") }))

        // WOMAN must NOT receive BEARDS!
        #expect(!woman.slots.contains(where: { $0.name.lowercased().contains("beard") }))
        #expect(woman.slots.contains(where: { $0.name.lowercased().contains("hair") }))
    }

    // MARK: - Archetype 4: Fixed-Coord Numbered Multi-Parts (`FAMILY HAND`)

    @Test func archetype4_FamilyHandExpandsSimultaneousHandsWithSkinSync() throws {
        let root = try tempDir("FamilyHand")
        defer { try? FileManager.default.removeItem(at: root) }

        for skin in ["001", "002", "003", "004"] {
            try makeTestPNG(at: root.appendingPathComponent("DAD/\(skin).png"), rect: CGRect(x: 70, y: 30, width: 100, height: 120))
            try makeTestPNG(at: root.appendingPathComponent("MOM/\(skin).png"), rect: CGRect(x: 30, y: 30, width: 100, height: 120))
            for h in 1...5 {
                try makeTestPNG(at: root.appendingPathComponent("CHILD/hand \(h)/\(skin).png"), rect: CGRect(x: 30 + h * 25, y: 100, width: 25, height: 70))
            }
        }

        let lib = try DynamicClipartKit.scan(root: root)
        #expect(lib.variants.count == 1)
        #expect(lib.recommendedLayout == .fixedOverlap)
        let v = lib.variants[0]
        #expect(v.slots.count == 7, "Must expose DAD + MOM + 5 independent child hands, got \(v.slots.map(\.name))")

        let subj = ClipartSceneKit.makeSubject(label: "Hands", variant: v)
        let activeLayers = subj.slotStates.filter { $0.isEnabled && $0.selectedAssetID != nil }
        #expect(activeLayers.count == 7, "All 7 hands should be simultaneously active on load")
        #expect(subj.slotStates.allSatisfy { $0.syncGroup == "A" })
    }

    // MARK: - Archetype 5 & 6: Balanced Grid (2+3), Whitelist Guardrail, POD Frame (4500×5400), External Mount & FlipX

    @Test func balancedGridWhitelistExternalMountAndFixedPODFrame() throws {
        let root = try tempDir("GridAndExt")
        let extHair = try tempDir("ExtHair")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: extHair)
        }

        for i in 1...6 {
            try makeTestPNG(at: root.appendingPathComponent("Item \(String(format: "%03d", i)).png"),
                            rect: CGRect(x: 40, y: 30, width: 120, height: 150))
        }
        try makeTestPNG(at: extHair.appendingPathComponent("black/hair 001.png"),
                        rect: CGRect(x: 50, y: 10, width: 100, height: 60), rgba: (20, 20, 20, 255))

        let lib = try DynamicClipartKit.scan(root: root)
        let extSlot = try DynamicClipartKit.makeExternalSlot(from: extHair)
        #expect(extSlot.isExternal)
        #expect(extSlot.allAssets.count == 1)

        // Mount external folder on Subject 1 and build 5-subject Balanced Grid (2 top + 3 bottom) inside 4500×5400 POD Tee frame!
        let v = try #require(lib.variants.first)
        var s1 = ClipartSceneKit.makeSubject(label: "S1", variant: v, externalSlots: [extSlot], externalPaths: [extHair.path])
        // Whitelist strictly 2 items out of 6 on Subject 1!
        s1.slotStates[0].varyInBatch = true
        s1.slotStates[0].whitelistedAssetIDs = Array(v.slots[0].allAssets.prefix(2).map(\.id))

        let subjects = [
            s1,
            ClipartSceneKit.makeSubject(label: "S2", variant: v),
            ClipartSceneKit.makeSubject(label: "S3", variant: v),
            ClipartSceneKit.makeSubject(label: "S4", variant: v),
            ClipartSceneKit.makeSubject(label: "S5", variant: v),
        ]
        var layout = ClipartSceneLayoutSettings()
        layout.mode = .balancedGrid
        layout.facingRule = .faceInward
        layout.framePreset = .tee4500x5400

        let combo = try #require(ClipartSceneKit.buildSceneCombination(
            library: lib, subjects: subjects, layout: layout, externalSlotsByPath: [extHair.path: extSlot]
        ))
        #expect(combo.canvasWidth == 4500 && combo.canvasHeight == 5400)
        // Verify faceInward mirrored the right-side subjects non-destructively
        #expect(combo.layers.contains(where: { $0.placement.flipX == true }))
        // Render composite preview cleanly with flipX + rectangular aspect
        let rendered = try ClipartKit.composite(combo, pixelSize: 360, documentSize: lib.canvasSize)
        #expect(rendered.width == 300 && rendered.height == 360)

        // Verify Whitelist reduced Subject 1 choices from 6 -> 2 in multiplication breakdown!
        let batchCfg = ClipartSceneBatchConfig(strategy: .stratifiedSample, targetCount: 10, seed: 7, uniqueSubjectsInScene: true)
        let est = ClipartSceneKit.estimateSceneBatch(library: lib, subjects: subjects, batchConfig: batchCfg, externalSlotsByPath: [extHair.path: extSlot])
        let s1Factor = try #require(est.factors.first(where: { $0.isWhitelisted }))
        #expect(s1Factor.choices == 2)
    }

    // MARK: - Real AT - 2026 Integration & Visual QA Test (Runs Automatically When Drive Stream Is Accessible)

    @Test func realAT2026DriveFoldersScanCleanlyWhenMounted() throws {
        guard let snoopyURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT DOG\2D SNOOPY DOG"#
        ) else {
            return // Skip cleanly in sandboxed CI or machines without Everlastify Google Drive Stream mounted
        }

        let qaDir: URL? = ProcessInfo.processInfo.environment["CLIPART_QA_OUT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let qaDir { try? FileManager.default.createDirectory(at: qaDir, withIntermediateDirectories: true) }

        func saveQA(_ combo: ClipartCombination, name: String, docSize: Int) throws {
            guard let qaDir else { return }
            let cg = try ClipartKit.composite(combo, pixelSize: 1200, documentSize: docSize)
            let outURL = qaDir.appendingPathComponent("\(name).png")
            guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, cg, nil)
            CGImageDestinationFinalize(dest)
        }

        // 1. 2D SNOOPY DOG — 4 editions, 1 Breed slot each, 4-dog lineup (2 XMAS + 2 Normal)
        let snoopy = try DynamicClipartKit.scan(root: snoopyURL)
        #expect(snoopy.variants.count == 4, "Snoopy variants: \(snoopy.variants.map(\.name))")
        #expect(snoopy.variants.allSatisfy { $0.slots.count == 1 && $0.slots[0].isCatalogBucket })
        #expect(!snoopy.referencePreviews.isEmpty)
        if let normalVar = snoopy.variants.first(where: { $0.name.localizedCaseInsensitiveContains("TỶ LỆ THỰC") && !$0.name.localizedCaseInsensitiveContains("XMAS") }) ?? snoopy.variants.first,
           let xmasVar = snoopy.variants.first(where: { $0.name.localizedCaseInsensitiveContains("XMAS") && $0.name.localizedCaseInsensitiveContains("TỶ LỆ THỰC") }) ?? snoopy.variants.last {
            func pickDog(_ v: DynamicVariantPack, matching query: String, label: String) -> ClipartSceneSubject {
                var s = ClipartSceneKit.makeSubject(label: label, variant: v)
                if let asset = v.slots[0].allAssets.first(where: { $0.name.localizedCaseInsensitiveContains(query) }) {
                    s.slotStates[0].selectedAssetID = asset.id
                }
                return s
            }
            let dogs = [
                pickDog(xmasVar, matching: "Basset Hound 001", label: "Basset XMAS"),
                pickDog(normalVar, matching: "Dalmatian 001", label: "Dalmatian"),
                pickDog(normalVar, matching: "Labrador", label: "Labrador"),
                pickDog(xmasVar, matching: "Borzoi", label: "Borzoi XMAS"),
            ]
            let layout = ClipartSceneLayoutSettings(mode: .autoLineup, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 24, marginPercent: 4, framePreset: .autoTight)
            let dogCombo = try #require(ClipartSceneKit.buildSceneCombination(library: snoopy, subjects: dogs, layout: layout))
            #expect(dogCombo.layers.count == 4)
            #expect(dogCombo.canvasWidth > dogCombo.canvasHeight)
            try saveQA(dogCombo, name: "01_snoopy_4dog_lineup", docSize: snoopy.canvasSize)
        }

        // 2. GEMSTONE CAT — 5 shapes locked with Eyes, 5-cat 2+3 Balanced Grid
        if let catURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT CAT\GEMSTONE CAT"#
        ) {
            let cat = try DynamicClipartKit.scan(root: catURL)
            #expect(cat.variants.count == 1)
            #expect(cat.variants[0].shapeOptions.count == 5)
            #expect(cat.variants[0].slots.count == 2)
            let v = cat.variants[0]
            let cats: [ClipartSceneSubject] = v.shapeOptions.map { opt in
                var s = ClipartSceneKit.makeSubject(label: opt.displayName, variant: v)
                s.selectedShapeKey = opt.id
                DynamicClipartKit.applyShapeLock(shapeKey: opt.id, in: v, states: &s.slotStates)
                return s
            }
            let gridLayout = ClipartSceneLayoutSettings(mode: .balancedGrid, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 50, rowSpacingPx: 60, marginPercent: 5, framePreset: .square2000)
            let catCombo = try #require(ClipartSceneKit.buildSceneCombination(library: cat, subjects: cats, layout: gridLayout))
            #expect(catCombo.layers.count == 10, "5 cats × (Body + Eyes) = 10 layers, got \(catCombo.layers.count)")
            try saveQA(catCombo, name: "02_gemstone_cat_5grid", docSize: cat.canvasSize)
        }

        // 3. 2D HUMAN SNOOPY FAMILY — Role-scoped 2. HAIR + split Pant/Tshirt + 4-member lineup
        if let famURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT HUMAN\2D HUMAN SNOOPY FAMILY"#
        ) {
            let fam = try DynamicClipartKit.scan(root: famURL)
            let manVar = try #require(fam.variants.first(where: { $0.name.caseInsensitiveCompare("MAN") == .orderedSame }))
            let womanVar = try #require(fam.variants.first(where: { $0.name.caseInsensitiveCompare("WOMAN") == .orderedSame }))
            let toddlerVar = try #require(fam.variants.first(where: { $0.name.caseInsensitiveCompare("TODDLER") == .orderedSame }))
            let babyVar = try #require(fam.variants.first(where: { $0.name.caseInsensitiveCompare("BABY") == .orderedSame }))
            #expect(manVar.slots.contains(where: { $0.name.localizedCaseInsensitiveContains("hair") }))
            #expect(manVar.slots.contains(where: { $0.name.localizedCaseInsensitiveContains("beard") }))
            #expect(!womanVar.slots.contains(where: { $0.name.localizedCaseInsensitiveContains("beard") }))
            let members = [
                ClipartSceneKit.makeSubject(label: "Dad", variant: manVar),
                ClipartSceneKit.makeSubject(label: "Toddler", variant: toddlerVar),
                ClipartSceneKit.makeSubject(label: "Mom", variant: womanVar),
                ClipartSceneKit.makeSubject(label: "Baby", variant: babyVar),
            ]
            let famLayout = ClipartSceneLayoutSettings(mode: .autoLineup, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 28, marginPercent: 4, framePreset: .autoTight)
            let famCombo = try #require(ClipartSceneKit.buildSceneCombination(library: fam, subjects: members, layout: famLayout))
            try saveQA(famCombo, name: "03_snoopy_family_4lineup", docSize: fam.canvasSize)
        }

        // 4. FAMILY HAND — 7 simultaneous fixed-coord hands with Skin Sync A
        if let handURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT OTHER\FAMILY HAND"#
        ) {
            let hand = try DynamicClipartKit.scan(root: handURL)
            #expect(hand.variants.count == 1)
            #expect(hand.variants[0].slots.count == 7)
            #expect(hand.recommendedLayout == .fixedOverlap)
            let s = ClipartSceneKit.makeSubject(label: "Hands", variant: hand.variants[0])
            let handLayout = ClipartSceneLayoutSettings(mode: .fixedOverlap, marginPercent: 0, framePreset: .square2000)
            let handCombo = try #require(ClipartSceneKit.buildSceneCombination(library: hand, subjects: [s], layout: handLayout))
            #expect(handCombo.layers.count == 7)
            try saveQA(handCombo, name: "04_family_hand_7layers", docSize: hand.canvasSize)
        }

        // 5. DOLL — body/{heavy, muscle} paired with underwear/{heavy, muscle}
        if let dollURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT OTHER\DOLL"#
        ) {
            let doll = try DynamicClipartKit.scan(root: dollURL)
            #expect(doll.variants.count == 1)
            #expect(doll.variants[0].shapeOptions.count == 2)
            #expect(doll.variants[0].slots.count == 2)
        }

        // 6. CHUNKY CAT 3D — NEW VER + EMOJI + CHUNKY CAT XMAS shape-locked (OLD VER + Thumbnail* ignored)
        if let chunkyURL = ClipartCatalogKit.resolveMountedDrivePath(
            from: #"\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT CAT\CHUNKY CAT 3D"#
        ) {
            let chunky = try DynamicClipartKit.scan(root: chunkyURL)
            #expect(chunky.variants.count == 1, "Chunky Cat should unify into 1 shape-locked pack, got \(chunky.variants.map(\.name))")
            #expect(chunky.variants[0].shapeOptions.count == 4)
            #expect(chunky.variants[0].slots.count >= 3, "Expected Body + Emoji + Xmas slots, got \(chunky.variants[0].slots.map(\.name))")
        }
    }
}
