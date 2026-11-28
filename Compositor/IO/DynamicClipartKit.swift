import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

// MARK: - Universal Schema-Free Dynamic Clipart Engine
//
// Zero hardcoded folder names or fixed slot counts: discovers arbitrary folder trees
// (1 to 30+ slots, nested sub-categories, multi-variant/pose branches, shared sibling folders,
// English/Vietnamese names) and adapts UI, Z-order, per-slot transforms, sync links, and batch export dynamically.

/// A sub-group of assets inside a dynamic slot (e.g. `Outfit -> Tshirt / Jacket / Pant` or `Dog -> A / B / C`).
nonisolated struct DynamicAssetGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let assets: [ClipartAsset]
}

/// One dynamically discovered layer slot (attribute) in an art pack.
nonisolated struct DynamicSlot: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let groups: [DynamicAssetGroup]
    let defaultZRank: Int
    let defaultOptional: Bool
    let isSharedSibling: Bool

    var allAssets: [ClipartAsset] {
        groups.flatMap(\.assets)
    }

    var hasMultipleGroups: Bool {
        groups.count > 1
    }

    /// True if assets inside this slot carry numeric index codes (e.g. `001`, `002`, `003`) suitable for Sync Linking.
    var hasNumericIndices: Bool {
        Set(allAssets.compactMap(\.indexCode)).count >= 2
    }
}

/// Per-slot user configuration (visibility, active selection, transform, sync link, batch rules).
nonisolated struct DynamicSlotState: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { slotID }
    let slotID: String
    var isEnabled: Bool
    var selectedGroupID: String
    var selectedAssetID: String?
    /// Relative scale multiplier (`1.0` = native fit to canvas).
    var scale: Double
    /// Horizontal offset in canvas pixels (`+` right, `-` left).
    var offsetX: Double
    /// Vertical offset in canvas pixels (`+` down, `-` up).
    var offsetY: Double
    /// Optional index-sync group label (`nil` = independent, `"A"` / `"B"` = synced by trailing index code).
    var syncGroup: String?
    /// Whether this slot varies across combinations during Batch Export (false = locked to current selection).
    var varyInBatch: Bool
    /// When `varyInBatch` is true, also emit a combination with this slot turned off (`None`).
    var includeNoneInBatch: Bool

    static func defaultState(for slot: DynamicSlot, totalSlots: Int, isFirstAtZRank: Bool = true) -> DynamicSlotState {
        let firstGroup = slot.groups.first
        let firstAsset = firstGroup?.assets.first
        // Pre-select the first slot at each Z-rank (avoid stacking 3 shirts or 2 hairs on initial load),
        // and leave auxiliary optional slots off by default when the pack has many slots.
        let shouldPreselect = isFirstAtZRank && !(slot.defaultOptional && totalSlots >= 5)
        let startSelected: String? = shouldPreselect ? firstAsset?.id : nil
        return DynamicSlotState(
            slotID: slot.id,
            isEnabled: true,
            selectedGroupID: firstGroup?.id ?? "",
            selectedAssetID: startSelected,
            scale: 1.0,
            offsetX: 0.0,
            offsetY: 0.0,
            syncGroup: nil,
            varyInBatch: shouldPreselect && (!slot.defaultOptional || totalSlots <= 3),
            includeNoneInBatch: slot.defaultOptional && totalSlots > 1
        )
    }

    static func defaultStates(for slots: [DynamicSlot]) -> [DynamicSlotState] {
        var seenRanks = Set<Int>()
        return slots.map { slot in
            let isFirst = seenRanks.insert(slot.defaultZRank).inserted
            return defaultState(for: slot, totalSlots: slots.count, isFirstAtZRank: isFirst)
        }
    }
}

/// Persisted preset saved per folder path (stored inside app support — never dirties Google Drive).
nonisolated struct DynamicPackPreset: Codable, Equatable, Sendable {
    var variantID: String
    /// Ordered bottom-to-top slot IDs representing custom Z-order.
    var slotOrder: [String]
    var slotStates: [DynamicSlotState]
}

/// One selectable top-level branch/variant discovered inside a pack (e.g. `Left` / `Right`, `Man` / `Woman`, `Normal` / `Mixed`).
nonisolated struct DynamicVariantPack: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let slots: [DynamicSlot]
    let totalFiles: Int
}

/// Complete schema-free dynamic library discovered from ANY local or Google Drive folder.
nonisolated struct DynamicClipartLibrary: Sendable {
    let rootURL: URL
    let variants: [DynamicVariantPack]
    let canvasSize: Int
    let totalFiles: Int
    /// True when the specialized Pixar Character engine ALSO recognizes this pack cleanly.
    let supportsSpecializedCharacterMode: Bool
}

nonisolated enum DynamicClipartKit {
    private static let ignoredDirNames: Set<String> = [
        "psd", "ai", "eps", "raw", "ref", "reference", "references",
        "mock", "mockup", "mockups", "preview", "previews", "thumb", "thumbs",
        "thumbnail", "thumbnails", "unused", "backup", "old", "temp", "tmp",
        "__macosx", ".git", "không dùng", "khong dung", "kho\u{0302}ng du\u{0300}ng"
    ]

    private static let primaryImageExts: Set<String> = ["png", "webp", "tif", "tiff"]
    private static let fallbackImageExts: Set<String> = ["jpg", "jpeg"]

    /// Scans ANY folder recursively and builds a schema-free `DynamicClipartLibrary` with zero hardcoded structure.
    static func scan(root: URL) throws -> DynamicClipartLibrary {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else {
            throw NSError(domain: "DynamicClipart", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Folder does not exist: \(root.path)"])
        }

        // Recursive node representing folders containing images.
        final class DirNode {
            let url: URL
            let name: String
            let directImages: [ClipartAsset]
            let children: [DirNode]
            let totalImages: Int

            init(url: URL, directImages: [ClipartAsset], children: [DirNode]) {
                self.url = url
                self.name = url.lastPathComponent
                self.directImages = directImages
                self.children = children
                self.totalImages = directImages.count + children.reduce(0) { $0 + $1.totalImages }
            }

            var isLeafWithImages: Bool { !directImages.isEmpty && children.isEmpty }
        }

        func shouldExpandSlotContainer(_ node: DirNode) -> Bool {
            guard node.children.count >= 2 else { return false }
            var ranks: Set<Int> = []
            for ch in node.children {
                ranks.insert(heuristicZRank(for: ch.name))
            }
            return ranks.count >= 2
        }

        func isSharedPartCategory(_ name: String) -> Bool {
            let s = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let sharedNames: Set<String> = [
                "hair", "hairs", "toc", "accessory", "accessories", "phu kien",
                "prop", "props", "item", "items", "background", "backgrounds", "bg",
                "hat", "hats", "glasses", "kinh", "beard", "beards", "drinks", "pets", "effects"
            ]
            return sharedNames.contains(s)
        }

        func isPreviewImage(_ url: URL) -> Bool {
            let stem = url.deletingPathExtension().lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if stem == "pre" || stem == "preview" || stem == "demo" || stem == "cover" || stem == "thumb" {
                return true
            }
            if stem.hasSuffix(" pre") || stem.hasSuffix("_pre") || stem.hasSuffix("-pre") || stem.hasPrefix("preview ") {
                return true
            }
            return false
        }

        func scanImages(in dir: URL, hasImageSubdirs: Bool) -> [ClipartAsset] {
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            let primary = items.filter { primaryImageExts.contains($0.pathExtension.lowercased()) }
            let chosen = primary.isEmpty && !hasImageSubdirs
                ? items.filter { fallbackImageExts.contains($0.pathExtension.lowercased()) }
                : primary
            let filtered = hasImageSubdirs ? chosen.filter { !isPreviewImage($0) } : chosen
            return filtered
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { url in
                    let stem = url.deletingPathExtension().lastPathComponent
                    return ClipartAsset(id: url.path, name: stem, url: url, indexCode: ClipartAsset.parseIndex(from: stem))
                }
        }

        func buildTree(_ dir: URL, depth: Int) -> DirNode? {
            if depth > 6 { return nil }
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let subdirs = items
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .filter { !ignoredDirNames.contains($0.lastPathComponent.lowercased()) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

            var childNodes: [DirNode] = []
            for sub in subdirs {
                if let node = buildTree(sub, depth: depth + 1) {
                    childNodes.append(node)
                }
            }
            let imgs = scanImages(in: dir, hasImageSubdirs: !childNodes.isEmpty)
            if imgs.isEmpty && childNodes.isEmpty { return nil }
            // Unwrap transparent single-child wrapper folders like `hair/2000/*.png` -> keep parent name `hair`!
            if imgs.isEmpty && childNodes.count == 1 && childNodes[0].children.isEmpty {
                let only = childNodes[0]
                let childLower = only.name.lowercased()
                if Int(childLower) != nil || childLower == "png" || childLower == "files" || childLower == "images" || childLower == "export" {
                    return DirNode(url: dir, directImages: only.directImages, children: [])
                }
            }
            return DirNode(url: dir, directImages: imgs, children: childNodes)
        }

        guard let tree = buildTree(root, depth: 0), tree.totalImages > 0 else {
            throw NSError(domain: "DynamicClipart", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "No PNG/WebP/JPG clipart images found inside \(root.lastPathComponent)."])
        }

        // Convert a subtree rooted at `slotNode` into one `DynamicSlot` (flattening deep nested categories into AssetGroups).
        func makeSlot(from node: DirNode, idPrefix: String, isShared: Bool = false) -> DynamicSlot {
            var groups: [DynamicAssetGroup] = []
            func collectGroups(_ cur: DirNode, relPath: String) {
                if !cur.directImages.isEmpty {
                    let gName = relPath.isEmpty ? "All" : relPath
                    groups.append(DynamicAssetGroup(id: cur.url.path, name: gName, assets: cur.directImages))
                }
                for ch in cur.children {
                    let nextRel = relPath.isEmpty ? ch.name : "\(relPath) / \(ch.name)"
                    collectGroups(ch, relPath: nextRel)
                }
            }
            collectGroups(node, relPath: "")
            let slotID = idPrefix.isEmpty ? node.name : "\(idPrefix)/\(node.name)"
            let rank = heuristicZRank(for: node.name)
            return DynamicSlot(
                id: slotID,
                name: node.name,
                groups: groups,
                defaultZRank: rank,
                defaultOptional: isLikelyOptional(name: node.name, zRank: rank),
                isSharedSibling: isShared
            )
        }

        /// Builds slots from a variant node whose children represent individual layer slots.
        func buildSlots(from variantNode: DirNode, sharedSlots: [DynamicSlot]) -> [DynamicSlot] {
            var slots: [DynamicSlot] = []
            if !variantNode.directImages.isEmpty {
                let rank = heuristicZRank(for: variantNode.name)
                slots.append(DynamicSlot(
                    id: "\(variantNode.name)/_direct",
                    name: variantNode.children.isEmpty ? variantNode.name : "\(variantNode.name) (Base)",
                    groups: [DynamicAssetGroup(id: variantNode.url.path, name: "All", assets: variantNode.directImages)],
                    defaultZRank: rank,
                    defaultOptional: false,
                    isSharedSibling: false
                ))
            }
            for child in variantNode.children {
                // If a child folder itself is a category wrapper containing distinct semantic slots
                // (e.g., `Body/{Body, Young face, Old face}`), expand one level so each becomes its own slot;
                // otherwise keep it as one grouped slot (e.g., `Outfit/{Tshirt, Jacket, Pant}` or `Hair/{brown, silver}`).
                if shouldExpandSlotContainer(child) {
                    if !child.directImages.isEmpty {
                        slots.append(DynamicSlot(
                            id: "\(child.name)/_root",
                            name: child.name,
                            groups: [DynamicAssetGroup(id: child.url.path, name: "All", assets: child.directImages)],
                            defaultZRank: heuristicZRank(for: child.name),
                            defaultOptional: false,
                            isSharedSibling: false
                        ))
                    }
                    for grand in child.children {
                        slots.append(makeSlot(from: grand, idPrefix: child.name))
                    }
                } else {
                    slots.append(makeSlot(from: child, idPrefix: ""))
                }
            }
            // Attach shared sibling slots (e.g. root-level `Hair/` alongside `Man/` & `Woman/` or `Dáng người 1/`)
            // only if this variant doesn't already have a same-named non-trivial slot.
            let existingNames = Set(slots.filter { $0.allAssets.count > 1 }.map { $0.name.lowercased() })
            for shared in sharedSlots {
                if !existingNames.contains(shared.name.lowercased()) {
                    slots.append(shared)
                }
            }
            // Sort bottom-to-top by heuristic Z-rank, then natural name.
            slots.sort { lhs, rhs in
                if lhs.defaultZRank != rhs.defaultZRank { return lhs.defaultZRank < rhs.defaultZRank }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            // If only 1 slot exists (catalog/alphabet/breed pack), make sure it's non-optional.
            if slots.count == 1, let only = slots.first, only.defaultOptional {
                slots = [DynamicSlot(id: only.id, name: only.name, groups: only.groups,
                                     defaultZRank: only.defaultZRank, defaultOptional: false, isSharedSibling: only.isSharedSibling)]
            }
            return slots
        }

        // Detect whether top-level children represent multiple selectable Variant/Pose/Character branches
        // vs direct layer slots of a single character/catalog.
        func isMultiSlotBranch(_ node: DirNode) -> Bool {
            node.children.count >= 2 && node.children.contains(where: { !$0.directImages.isEmpty || !$0.children.isEmpty })
        }

        /// Recursively flattens variant branches like `Dáng người 1/{Left, Right}` into selectable variant packs
        /// while collecting shared leaf folders at root (like `hair/2000` or `Pumpkin.png`).
        var variants: [DynamicVariantPack] = []

        if tree.children.isEmpty {
            // Flat folder of images (e.g. `HANUKKAH ALPHABET 2/Normal`)
            let slot = DynamicSlot(
                id: tree.name,
                name: tree.name,
                groups: [DynamicAssetGroup(id: tree.url.path, name: "All", assets: tree.directImages)],
                defaultZRank: 50,
                defaultOptional: false,
                isSharedSibling: false
            )
            variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: [slot], totalFiles: tree.totalImages))
        } else {
            let branchCandidates = tree.children.filter { isMultiSlotBranch($0) && !isSharedPartCategory($0.name) }
            let leafSiblings = tree.children.filter { !isMultiSlotBranch($0) || isSharedPartCategory($0.name) }

            // Check if all children are pure leaf folders with similar catalog/category structure (e.g. Dog `A, B, C, D-F` or `Body, Hair, Outfit, Drinks`)
            if branchCandidates.count >= 2 {
                // Shared root-level siblings (e.g., `hair/2000` or `Hair/{hair man, beard, hair woman}` next to `Man` & `Woman`)
                var sharedSlots: [DynamicSlot] = []
                for sib in leafSiblings {
                    if shouldExpandSlotContainer(sib) {
                        for grand in sib.children {
                            sharedSlots.append(makeSlot(from: grand, idPrefix: "Shared/\(sib.name)", isShared: true))
                        }
                    } else {
                        sharedSlots.append(makeSlot(from: sib, idPrefix: "Shared", isShared: true))
                    }
                }
                if !tree.directImages.isEmpty {
                    sharedSlots.append(DynamicSlot(
                        id: "Shared/_root",
                        name: "Props / Root",
                        groups: [DynamicAssetGroup(id: tree.url.path, name: "All", assets: tree.directImages)],
                        defaultZRank: 130,
                        defaultOptional: true,
                        isSharedSibling: true
                    ))
                }

                // Expand 1 nested variant level ONLY when sub-branches are sibling poses/angles (same Z-rank, e.g. `Left` / `Right`),
                // NOT when they are distinct layer categories like `Body` (rank 30) + `Outfit` (rank 80).
                for branch in branchCandidates {
                    let subBranches = branch.children.filter { isMultiSlotBranch($0) && !isSharedPartCategory($0.name) }
                    let distinctSubRanks = Set(subBranches.map { heuristicZRank(for: $0.name) })
                    if subBranches.count >= 2 && subBranches.count == branch.children.count && distinctSubRanks.count == 1 {
                        for sub in subBranches {
                            let slots = buildSlots(from: sub, sharedSlots: sharedSlots)
                            let count = slots.reduce(0) { $0 + $1.allAssets.count }
                            variants.append(DynamicVariantPack(
                                id: sub.url.path,
                                name: "\(branch.name) › \(sub.name)",
                                slots: slots,
                                totalFiles: count
                            ))
                        }
                    } else {
                        let slots = buildSlots(from: branch, sharedSlots: sharedSlots)
                        let count = slots.reduce(0) { $0 + $1.allAssets.count }
                        variants.append(DynamicVariantPack(
                            id: branch.url.path,
                            name: branch.name,
                            slots: slots,
                            totalFiles: count
                        ))
                    }
                }

                // Also synthesize an "All Combined" multi-subject variant (e.g., Couple Man + Woman + Props on one canvas!)
                if variants.count >= 2 && variants.count <= 6 {
                    var combinedSlots: [DynamicSlot] = []
                    var seenIDs = Set<String>()
                    for v in variants {
                        for sl in v.slots {
                            let prefixedID = sl.isSharedSibling ? sl.id : "\(v.name)/\(sl.id)"
                            let prefixedName = sl.isSharedSibling ? sl.name : "\(v.name) · \(sl.name)"
                            if seenIDs.insert(prefixedID).inserted {
                                combinedSlots.append(DynamicSlot(
                                    id: prefixedID,
                                    name: prefixedName,
                                    groups: sl.groups,
                                    defaultZRank: sl.defaultZRank,
                                    defaultOptional: sl.defaultOptional,
                                    isSharedSibling: sl.isSharedSibling
                                ))
                            }
                        }
                    }
                    combinedSlots.sort { lhs, rhs in
                        if lhs.defaultZRank != rhs.defaultZRank { return lhs.defaultZRank < rhs.defaultZRank }
                        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    }
                    let totalCombined = combinedSlots.reduce(0) { $0 + $1.allAssets.count }
                    variants.append(DynamicVariantPack(
                        id: "\(root.path)#ALL_COMBINED",
                        name: "All Combined (Multi-Subject)",
                        slots: combinedSlots,
                        totalFiles: totalCombined
                    ))
                }
            } else if tree.children.allSatisfy({ $0.isLeafWithImages }) && looksLikeAlphabetOrCatalogBuckets(tree.children.map(\.name)) {
                // Single catalog slot with groups (e.g., `CÙNG TỶ LỆ / {A, B, C, D-F, G-K...}` or `Mixed / {Left, Right, Standard}`)
                let slot = makeSlot(from: tree, idPrefix: "")
                let cleanSlot = DynamicSlot(id: slot.id, name: slot.name, groups: slot.groups,
                                            defaultZRank: 50, defaultOptional: false, isSharedSibling: false)
                variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: [cleanSlot], totalFiles: tree.totalImages))
            } else {
                // Standard single-pack multi-slot folder (e.g. `Right/{body, hair, outfit, drinks}` or `Man/{Body, Outfit, Boots}`)
                let slots = buildSlots(from: tree, sharedSlots: [])
                let count = slots.reduce(0) { $0 + $1.allAssets.count }
                variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: slots, totalFiles: count))
            }
        }

        // Detect canvas size from first available asset
        var detectedSize = 2000
        if let firstURL = variants.first?.slots.first?.allAssets.first?.url,
           let px = imageMaxDimension(firstURL), px > 0 {
            detectedSize = px
        }

        // Check if specialized Pixar character mode ALSO recognizes full face/eye/job anatomy
        let supportsSpecialized = (try? ClipartKit.scan(root: root))?.genders.contains(where: {
            !$0.bodiesBySkin.isEmpty && !$0.ageGroups.isEmpty && !$0.jobs.isEmpty
        }) ?? false

        return DynamicClipartLibrary(
            rootURL: root,
            variants: variants,
            canvasSize: detectedSize,
            totalFiles: tree.totalImages,
            supportsSpecializedCharacterMode: supportsSpecialized
        )
    }

    // MARK: - Heuristic Z-Order & Structural Helpers

    /// Detects catalog buckets like `A`, `B`, `C`, `D-F`, `G-K`, `L-O`, `1-10`, `Left/Right/Standard`.
    private static func looksLikeAlphabetOrCatalogBuckets(_ names: [String]) -> Bool {
        guard names.count >= 2 else { return false }
        let bucketHits = names.filter { raw in
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count == 1 && s.first?.isLetter == true { return true }
            if s.range(of: #"^[A-Za-z]\s*[-–]\s*[A-Za-z]$"#, options: .regularExpression) != nil { return true }
            if s.range(of: #"^\d+\s*[-–]\s*\d+$"#, options: .regularExpression) != nil { return true }
            return false
        }
        return Double(bucketHits.count) / Double(names.count) >= 0.6
    }

    /// Intelligent Z-order heuristic (bottom = low, top = high). Works for English & Vietnamese names;
    /// users can freely reorder any slot in the UI and persist their custom order.
    static func heuristicZRank(for rawName: String) -> Int {
        let s = rawName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if containsAny(s, ["background", "backdrop", "scene", "nen", "bg", "frame"]) { return 10 }
        if containsAny(s, ["hair back", "back hair", "tail", "wing", "cape", "canh"]) { return 20 }
        if containsAny(s, ["body", "base", "skin", "pose", "dang nguoi", "dog", "cat", "pet", "normal"]) { return 30 }
        if containsAny(s, ["face", "head", "mat", "dau", "mouth", "mieng", "nose"]) { return 40 }
        if containsAny(s, ["eye", "brow", "blush", "makeup"]) { return 50 }
        if containsAny(s, ["beard", "mustache", "rau"]) { return 60 }
        if containsAny(s, ["pant", "jean", "short", "skirt", "shoe", "boot", "sneaker", "sock", "quan", "giay"]) { return 70 }
        if containsAny(s, ["shirt", "tshirt", "t-shirt", "top", "turtleneck", "sweater", "hoodie", "dress", "outfit", "uniform", "suit", "clothe", "ao", "vay"]) { return 80 }
        if containsAny(s, ["jacket", "coat", "vest", "overall", "apron", "outer", "cardigan", "khoac"]) { return 90 }
        if containsAny(s, ["hair", "toc", "wig"]) { return 100 }
        if containsAny(s, ["glass", "kinh", "mask", "collar", "scarf", "tie", "bow", "necklace", "jewelry"]) { return 110 }
        if containsAny(s, ["hand", "arm", "tay"]) { return 120 }
        if containsAny(s, ["drink", "cup", "mug", "item", "prop", "tool", "bag", "accessory", "accessories", "phu kien", "pumpkin", "gift", "hold"]) { return 130 }
        if containsAny(s, ["hat", "helmet", "cap", "crown", "beanie", "mu", "non"]) { return 140 }
        if containsAny(s, ["sparkle", "star", "text", "quote", "overlay", "effect", "foreground"]) { return 150 }
        return 85
    }

    private static func isLikelyOptional(name: String, zRank: Int) -> Bool {
        if zRank <= 50 { return false } // Background, Body, Face, Eyes are primary
        if zRank == 80 { return false } // Primary Outfit
        return zRank >= 90 || zRank == 60 // Jackets, Hair extras, Glasses, Drinks, Items, Hats, Props
    }

    private static func containsAny(_ text: String, _ keywords: [String]) -> Bool {
        for kw in keywords where text.contains(kw) { return true }
        return false
    }

    private static func imageMaxDimension(_ url: URL) -> Int? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return max(w, h)
    }

    // MARK: - Combination Resolution, Sync Links & Placement

    /// Applies Sync Group index propagation: when `changedSlotID` switches to an asset with an `indexCode`,
    /// every other slot sharing the same non-nil `syncGroup` automatically switches to its matching `indexCode`.
    static func propagateSyncLink(
        changedSlotID: String,
        in variant: DynamicVariantPack,
        states: inout [DynamicSlotState]
    ) {
        guard let changedState = states.first(where: { $0.slotID == changedSlotID }),
              let group = changedState.syncGroup, !group.isEmpty,
              let changedSlot = variant.slots.first(where: { $0.id == changedSlotID }),
              let selectedID = changedState.selectedAssetID,
              let targetIndex = changedSlot.allAssets.first(where: { $0.id == selectedID })?.indexCode else {
            return
        }
        for i in states.indices {
            guard states[i].slotID != changedSlotID, states[i].syncGroup == group else { continue }
            guard let peerSlot = variant.slots.first(where: { $0.id == states[i].slotID }) else { continue }
            // Prefer match inside current group first, then across all groups of that slot.
            let currentGroupAssets = peerSlot.groups.first(where: { $0.id == states[i].selectedGroupID })?.assets ?? []
            if let match = currentGroupAssets.first(where: { $0.indexCode == targetIndex }) {
                states[i].selectedAssetID = match.id
            } else if let anyMatch = peerSlot.allAssets.first(where: { $0.indexCode == targetIndex }) {
                states[i].selectedAssetID = anyMatch.id
                if let g = peerSlot.groups.first(where: { $0.assets.contains(anyMatch) }) {
                    states[i].selectedGroupID = g.id
                }
            }
        }
    }

    /// Computes a centered, non-destructive placement for an arbitrary asset inside `canvasSize × canvasSize`.
    static func placement(for asset: ClipartAsset, state: DynamicSlotState, canvasSize: Int) -> ClipartPlacement {
        let doc = Double(max(1, canvasSize))
        // Preserve aspect ratio if an external asset is non-square or different native dimensions.
        let srcW: Double
        let srcH: Double
        if let src = CGImageSourceCreateWithURL(asset.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let pw = props[kCGImagePropertyPixelWidth] as? Int,
           let ph = props[kCGImagePropertyPixelHeight] as? Int, pw > 0, ph > 0 {
            let fitScale = min(doc / Double(pw), doc / Double(ph))
            srcW = Double(pw) * fitScale
            srcH = Double(ph) * fitScale
        } else {
            srcW = doc
            srcH = doc
        }
        let s = max(0.1, min(4.0, state.scale))
        let w = srcW * s
        let h = srcH * s
        let ox = (doc - w) * 0.5 + state.offsetX
        let oy = (doc - h) * 0.5 + state.offsetY
        return ClipartPlacement(originX: ox, originY: oy, width: w, height: h, scale: s)
    }

    /// Resolves current Dynamic Slot states (in user's Z-order) into a standard `ClipartCombination`
    /// that seamlessly plugs into `ClipartKit.composite`, `ClipartKit.batchExport`, and `ProjectController`.
    static func buildCombination(
        variant: DynamicVariantPack,
        slotOrder: [String],
        states: [DynamicSlotState],
        canvasSize: Int
    ) -> ClipartCombination? {
        let slotMap = Dictionary(uniqueKeysWithValues: variant.slots.map { ($0.id, $0) })
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })

        let orderedIDs = slotOrder.filter { slotMap[$0] != nil }
            + variant.slots.map(\.id).filter { !slotOrder.contains($0) }

        var layers: [ClipartResolvedLayer] = []
        var stemParts: [String] = []
        var meta: [String: String] = [:]
        var orderedNames: [String] = []

        for sid in orderedIDs {
            guard let slot = slotMap[sid], let st = stateMap[sid] else { continue }
            orderedNames.append(slot.name)
            guard st.isEnabled, let assetID = st.selectedAssetID,
                  let asset = slot.allAssets.first(where: { $0.id == assetID }) else {
                meta[slot.name] = ""
                continue
            }
            let p = placement(for: asset, state: st, canvasSize: canvasSize)
            layers.append(ClipartResolvedLayer(slot: slot.name, asset: asset, placement: p, scrubAboveY: nil))
            meta[slot.name] = asset.name
            stemParts.append(asset.slug)
        }

        guard !layers.isEmpty else { return nil }
        let varSlug = variant.name
            .replacingOccurrences(of: " › ", with: "_")
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let stem = ([varSlug] + stemParts).joined(separator: "_")
            .prefix(140)
        return ClipartCombination(
            id: stem + "_\(layers.count)",
            filenameStem: String(stem),
            gender: variant.name,
            skinCode: 0,
            age: "",
            eyeName: "",
            job: variant.name,
            baseOutfitName: "",
            outerLayerName: "",
            accessoryName: "",
            hatName: "",
            hairName: "",
            layers: layers,
            warnings: [],
            dynamicMetadata: meta,
            dynamicSlotOrder: orderedNames,
            dynamicSubfolder: varSlug
        )
    }

    // MARK: - Overflow-Safe O(1) Batch Estimator & Dynamic Generator

    /// O(1) overflow-safe combination count estimate for any number of dynamic slots.
    static func estimateBatchCount(
        variant: DynamicVariantPack,
        states: [DynamicSlotState],
        maxCount: Int
    ) -> (total: Int, capped: Int, overflowed: Bool) {
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })
        var total: Int64 = 1
        var overflowed = false
        var activeAny = false
        var seenSyncGroups = Set<String>()

        for slot in variant.slots {
            guard let st = stateMap[slot.id], st.isEnabled else { continue }
            let choices: Int
            if st.varyInBatch {
                // If synced to a group already counted, it multiplies by 1 (locked to leader's index).
                if let g = st.syncGroup, !g.isEmpty {
                    if seenSyncGroups.contains(g) {
                        choices = 1
                    } else {
                        seenSyncGroups.insert(g)
                        let groupAssets = slot.groups.first(where: { $0.id == st.selectedGroupID })?.assets ?? slot.allAssets
                        choices = max(1, groupAssets.count + (st.includeNoneInBatch ? 1 : 0))
                    }
                } else {
                    let groupAssets = slot.hasMultipleGroups
                        ? (slot.groups.first(where: { $0.id == st.selectedGroupID })?.assets ?? slot.allAssets)
                        : slot.allAssets
                    choices = max(1, groupAssets.count + (st.includeNoneInBatch ? 1 : 0))
                }
                activeAny = true
            } else if st.selectedAssetID != nil {
                choices = 1
                activeAny = true
            } else {
                choices = 1
            }

            let (next, didOverflow) = total.multipliedReportingOverflow(by: Int64(choices))
            if didOverflow || next > 10_000_000 {
                total = 10_000_000
                overflowed = true
            } else {
                total = next
            }
        }
        guard activeAny else { return (0, 0, false) }
        let totalInt = Int(total)
        let capped = maxCount > 0 ? min(totalInt, maxCount) : totalInt
        return (totalInt, capped, overflowed)
    }

    /// Generates combinations dynamically across all enabled slots respecting Lock/Vary, Sync Links, Randomize, and Max Cap.
    static func generateBatchCombinations(
        variant: DynamicVariantPack,
        slotOrder: [String],
        states: [DynamicSlotState],
        canvasSize: Int,
        randomize: Bool,
        maxCount: Int
    ) -> [ClipartCombination] {
        let slotMap = Dictionary(uniqueKeysWithValues: variant.slots.map { ($0.id, $0) })
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })
        let orderedIDs = slotOrder.filter { slotMap[$0] != nil }
            + variant.slots.map(\.id).filter { !slotOrder.contains($0) }

        // Build per-slot choice lists
        struct SlotChoices {
            let slot: DynamicSlot
            let baseState: DynamicSlotState
            let options: [ClipartAsset?] // nil = None
        }

        var choiceList: [SlotChoices] = []
        var syncLeaders: [String: String] = [:] // syncGroup -> leader slotID

        for sid in orderedIDs {
            guard let slot = slotMap[sid], let st = stateMap[sid] else { continue }
            guard st.isEnabled else {
                choiceList.append(SlotChoices(slot: slot, baseState: st, options: [nil]))
                continue
            }
            if st.varyInBatch {
                if let g = st.syncGroup, !g.isEmpty {
                    if syncLeaders[g] == nil {
                        syncLeaders[g] = sid
                    } else {
                        // Follower slot resolved dynamically from leader's indexCode during recursion
                        choiceList.append(SlotChoices(slot: slot, baseState: st, options: [nil]))
                        continue
                    }
                }
                let pool = slot.hasMultipleGroups
                    ? (slot.groups.first(where: { $0.id == st.selectedGroupID })?.assets ?? slot.allAssets)
                    : slot.allAssets
                var opts: [ClipartAsset?] = pool.map { Optional($0) }
                if st.includeNoneInBatch { opts.insert(nil, at: 0) }
                if opts.isEmpty { opts = [nil] }
                choiceList.append(SlotChoices(slot: slot, baseState: st, options: opts))
            } else {
                let single = st.selectedAssetID.flatMap { id in slot.allAssets.first(where: { $0.id == id }) }
                choiceList.append(SlotChoices(slot: slot, baseState: st, options: [single]))
            }
        }

        let hardCap = maxCount > 0 ? maxCount : 50_000

        // Fast reservoir/random sampling when randomize is ON and total space is large
        if randomize && maxCount > 0 {
            let est = estimateBatchCount(variant: variant, states: states, maxCount: maxCount)
            if est.overflowed || est.total > maxCount * 4 {
                var seen = Set<String>()
                var sampled: [ClipartCombination] = []
                var attempts = 0
                let maxAttempts = maxCount * 12
                while sampled.count < maxCount && attempts < maxAttempts {
                    attempts += 1
                    var curStates = states
                    var leaderIdxByGroup: [String: Int] = [:]
                    for ch in choiceList {
                        guard let idx = curStates.firstIndex(where: { $0.slotID == ch.slot.id }) else { continue }
                        if let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] != ch.slot.id {
                            if let targetIdx = leaderIdxByGroup[g] {
                                let pool = ch.slot.groups.first(where: { $0.id == ch.baseState.selectedGroupID })?.assets ?? ch.slot.allAssets
                                curStates[idx].selectedAssetID = (pool.first(where: { $0.indexCode == targetIdx })
                                    ?? ch.slot.allAssets.first(where: { $0.indexCode == targetIdx }))?.id
                            }
                            continue
                        }
                        let pick = ch.options.randomElement() ?? nil
                        curStates[idx].selectedAssetID = pick?.id
                        if let g = ch.baseState.syncGroup, !g.isEmpty, let code = pick?.indexCode {
                            leaderIdxByGroup[g] = code
                        }
                    }
                    if let combo = buildCombination(variant: variant, slotOrder: orderedIDs, states: curStates, canvasSize: canvasSize),
                       seen.insert(combo.filenameStem).inserted {
                        sampled.append(combo)
                    }
                }
                return sampled
            }
        }

        // Deterministic Cartesian walk with sync follower resolution & hard cap
        var results: [ClipartCombination] = []
        var workingStates = states
        var leaderIdxByGroup: [String: Int] = [:]

        func walk(_ depth: Int) {
            if !randomize && results.count >= hardCap { return }
            if randomize && results.count >= max(hardCap * 4, 2000) { return }
            if depth == choiceList.count {
                if let combo = buildCombination(variant: variant, slotOrder: orderedIDs, states: workingStates, canvasSize: canvasSize) {
                    results.append(combo)
                }
                return
            }
            let ch = choiceList[depth]
            guard let stIdx = workingStates.firstIndex(where: { $0.slotID == ch.slot.id }) else {
                walk(depth + 1)
                return
            }
            // Follower in sync group
            if ch.baseState.isEnabled, ch.baseState.varyInBatch,
               let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] != ch.slot.id {
                let prev = workingStates[stIdx].selectedAssetID
                if let targetIdx = leaderIdxByGroup[g] {
                    let pool = ch.slot.groups.first(where: { $0.id == ch.baseState.selectedGroupID })?.assets ?? ch.slot.allAssets
                    workingStates[stIdx].selectedAssetID = (pool.first(where: { $0.indexCode == targetIdx })
                        ?? ch.slot.allAssets.first(where: { $0.indexCode == targetIdx }))?.id
                }
                walk(depth + 1)
                workingStates[stIdx].selectedAssetID = prev
                return
            }

            let prev = workingStates[stIdx].selectedAssetID
            for opt in ch.options {
                workingStates[stIdx].selectedAssetID = opt?.id
                let prevCode = ch.baseState.syncGroup.flatMap { leaderIdxByGroup[$0] }
                if let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] == ch.slot.id {
                    if let c = opt?.indexCode { leaderIdxByGroup[g] = c } else { leaderIdxByGroup.removeValue(forKey: g) }
                }
                walk(depth + 1)
                if let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] == ch.slot.id {
                    if let prevCode { leaderIdxByGroup[g] = prevCode } else { leaderIdxByGroup.removeValue(forKey: g) }
                }
                if !randomize && results.count >= hardCap { break }
            }
            workingStates[stIdx].selectedAssetID = prev
        }

        walk(0)
        if randomize { results.shuffle() }
        if maxCount > 0 && results.count > maxCount {
            return Array(results.prefix(maxCount))
        }
        return results
    }

    // MARK: - Local Preset Persistence (Zero Drive Pollution)

    private static var presetsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Compositor/ClipartPresets", isDirectory: true)
    }

    private static func presetURL(for rootURL: URL) -> URL {
        let hash = SHA256.hash(data: Data(rootURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return presetsDirectory.appendingPathComponent("\(hash.prefix(24)).json")
    }

    static func loadPreset(for rootURL: URL) -> DynamicPackPreset? {
        let url = presetURL(for: rootURL)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DynamicPackPreset.self, from: data)
    }

    static func savePreset(_ preset: DynamicPackPreset, for rootURL: URL) {
        try? FileManager.default.createDirectory(at: presetsDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(preset) {
            try? data.write(to: presetURL(for: rootURL), options: .atomic)
        }
    }

    static func clearPreset(for rootURL: URL) {
        try? FileManager.default.removeItem(at: presetURL(for: rootURL))
    }
}
