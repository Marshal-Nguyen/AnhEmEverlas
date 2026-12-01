import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

// MARK: - Universal Schema-Free Dynamic Clipart Engine v2
//
// Zero hardcoded pack schemas or fixed slot counts: discovers arbitrary folder trees
// (1 to 30+ slots, alphabet-bucket catalogs, shape-locked multi-part packs, role-scoped
// shared libraries, intra-folder semantic splitting, fixed-coord numbered multi-parts,
// external mounted folders, English/Vietnamese names) and adapts UI, Z-order, transforms,
// shape locks, sync links, multi-subject scenes, and anti-explosion batch export dynamically.

/// Recommended initial scene layout detected from a pack's folder topology.
nonisolated enum DynamicRecommendedLayout: String, Codable, Hashable, Sendable {
    case single
    case autoLineup
    case fixedOverlap
}

/// A sub-group of assets inside a dynamic slot (e.g. `Outfit -> Tshirt / Jacket`, `Breed -> A / B / C`, or `Eyes -> Persian`).
nonisolated struct DynamicAssetGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let assets: [ClipartAsset]
    /// Optional normalized shape/body-type keys this group belongs to (e.g. `["persian"]` or `["short hair", "scottish fold"]`).
    let shapeKeys: [String]

    init(id: String, name: String, assets: [ClipartAsset], shapeKeys: [String] = []) {
        self.id = id
        self.name = name
        self.assets = assets
        self.shapeKeys = shapeKeys
    }
}

/// One dynamically discovered layer slot (attribute) in an art pack.
nonisolated struct DynamicSlot: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let groups: [DynamicAssetGroup]
    let defaultZRank: Int
    let defaultOptional: Bool
    let isSharedSibling: Bool
    /// True when this slot was mounted from an external folder (e.g. shared Hair Drive folder).
    let isExternal: Bool
    /// True when `groups` are alphabet/range catalog buckets (e.g. `A, B, C, D-F...`) of one selectable subject.
    let isCatalogBucket: Bool
    /// Optional exclusive group tag (e.g. `"outfit_edition"`): only one slot in the same exclusive group is active by default.
    let exclusiveGroup: String?
    /// True when this slot should be pre-selected even if another slot shares the same Z-rank (e.g. `CHILD · hand 1..5`).
    let allowSimultaneousAtRank: Bool
    /// Optional default Sync Group label (e.g. `"A"` for skin-indexed `Body`/`Face`/`Hand` or `DAD`/`MOM`/`hand 1..5`).
    let suggestedSyncGroup: String?

    init(
        id: String,
        name: String,
        groups: [DynamicAssetGroup],
        defaultZRank: Int,
        defaultOptional: Bool,
        isSharedSibling: Bool,
        isExternal: Bool = false,
        isCatalogBucket: Bool = false,
        exclusiveGroup: String? = nil,
        allowSimultaneousAtRank: Bool = false,
        suggestedSyncGroup: String? = nil
    ) {
        self.id = id
        self.name = name
        self.groups = groups
        self.defaultZRank = defaultZRank
        self.defaultOptional = defaultOptional
        self.isSharedSibling = isSharedSibling
        self.isExternal = isExternal
        self.isCatalogBucket = isCatalogBucket
        self.exclusiveGroup = exclusiveGroup
        self.allowSimultaneousAtRank = allowSimultaneousAtRank
        self.suggestedSyncGroup = suggestedSyncGroup
    }

    var allAssets: [ClipartAsset] {
        groups.flatMap(\.assets)
    }

    var hasMultipleGroups: Bool {
        groups.count > 1
    }

    /// True if this slot's groups are keyed to a pack-level Shape / Body-Type dimension.
    var isShapeLocked: Bool {
        groups.contains { !$0.shapeKeys.isEmpty }
    }

    /// True if assets inside this slot carry numeric index codes (e.g. `001`, `002`, `003`) suitable for Sync Linking.
    var hasNumericIndices: Bool {
        Set(allAssets.compactMap(\.indexCode)).count >= 2
    }

    /// Returns assets eligible for a given normalized `shapeKey` (or all groups if not shape-locked).
    func groupsMatching(shapeKey: String?) -> [DynamicAssetGroup] {
        guard let shapeKey, !shapeKey.isEmpty, isShapeLocked else { return groups }
        let matched = groups.filter { grp in
            grp.shapeKeys.isEmpty || grp.shapeKeys.contains(shapeKey)
        }
        return matched.isEmpty ? groups : matched
    }
}

/// Per-slot user configuration (visibility, active selection, transform, sync link, batch whitelist rules).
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
    /// Optional explicit whitelist of asset IDs for Batch Export (empty = all assets in active group/pool).
    var whitelistedAssetIDs: [String]

    init(
        slotID: String,
        isEnabled: Bool,
        selectedGroupID: String,
        selectedAssetID: String?,
        scale: Double,
        offsetX: Double,
        offsetY: Double,
        syncGroup: String?,
        varyInBatch: Bool,
        includeNoneInBatch: Bool,
        whitelistedAssetIDs: [String] = []
    ) {
        self.slotID = slotID
        self.isEnabled = isEnabled
        self.selectedGroupID = selectedGroupID
        self.selectedAssetID = selectedAssetID
        self.scale = scale
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.syncGroup = syncGroup
        self.varyInBatch = varyInBatch
        self.includeNoneInBatch = includeNoneInBatch
        self.whitelistedAssetIDs = whitelistedAssetIDs
    }

    enum CodingKeys: String, CodingKey {
        case slotID, isEnabled, selectedGroupID, selectedAssetID, scale, offsetX, offsetY
        case syncGroup, varyInBatch, includeNoneInBatch, whitelistedAssetIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slotID = try c.decode(String.self, forKey: .slotID)
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
        selectedGroupID = try c.decode(String.self, forKey: .selectedGroupID)
        selectedAssetID = try c.decodeIfPresent(String.self, forKey: .selectedAssetID)
        scale = try c.decode(Double.self, forKey: .scale)
        offsetX = try c.decode(Double.self, forKey: .offsetX)
        offsetY = try c.decode(Double.self, forKey: .offsetY)
        syncGroup = try c.decodeIfPresent(String.self, forKey: .syncGroup)
        varyInBatch = try c.decode(Bool.self, forKey: .varyInBatch)
        includeNoneInBatch = try c.decode(Bool.self, forKey: .includeNoneInBatch)
        whitelistedAssetIDs = try c.decodeIfPresent([String].self, forKey: .whitelistedAssetIDs) ?? []
    }

    static func defaultState(
        for slot: DynamicSlot,
        totalSlots: Int,
        isFirstAtZRank: Bool = true,
        isFirstInExclusiveGroup: Bool = true,
        initialShapeKey: String? = nil
    ) -> DynamicSlotState {
        let matchingGroups = slot.groupsMatching(shapeKey: initialShapeKey)
        let firstGroup = matchingGroups.first ?? slot.groups.first
        let firstAsset = firstGroup?.assets.first

        let rankAllows = isFirstAtZRank || slot.allowSimultaneousAtRank
        let exclusiveAllows = isFirstInExclusiveGroup
        let optionalAllows = !(slot.defaultOptional && totalSlots >= 4)
        let shouldPreselect = rankAllows && exclusiveAllows && optionalAllows
        let startSelected: String? = shouldPreselect ? firstAsset?.id : nil

        // Lock-by-default for secondary/auxiliary slots to prevent accidental combination explosions.
        let defaultVary: Bool = {
            if totalSlots == 1 { return true }
            if !shouldPreselect { return false }
            if slot.isCatalogBucket { return true }
            return !slot.defaultOptional && totalSlots <= 4
        }()

        return DynamicSlotState(
            slotID: slot.id,
            isEnabled: true,
            selectedGroupID: firstGroup?.id ?? "",
            selectedAssetID: startSelected,
            scale: 1.0,
            offsetX: 0.0,
            offsetY: 0.0,
            syncGroup: slot.suggestedSyncGroup,
            varyInBatch: defaultVary,
            includeNoneInBatch: false,
            whitelistedAssetIDs: []
        )
    }

    static func defaultStates(for slots: [DynamicSlot], initialShapeKey: String? = nil) -> [DynamicSlotState] {
        var seenRanks = Set<Int>()
        var seenExclusive = Set<String>()
        return slots.map { slot in
            let isFirstRank = seenRanks.insert(slot.defaultZRank).inserted
            let isFirstExcl: Bool
            if let ex = slot.exclusiveGroup, !ex.isEmpty {
                isFirstExcl = seenExclusive.insert(ex).inserted
            } else {
                isFirstExcl = true
            }
            return defaultState(
                for: slot,
                totalSlots: slots.count,
                isFirstAtZRank: isFirstRank,
                isFirstInExclusiveGroup: isFirstExcl,
                initialShapeKey: initialShapeKey
            )
        }
    }
}

/// Persisted preset saved per folder path (stored inside app support — never dirties Google Drive).
nonisolated struct DynamicPackPreset: Codable, Equatable, Sendable {
    var variantID: String
    /// Selected shape key for shape-locked packs (e.g. `GEMSTONE CAT` or `DOLL`).
    var selectedShapeKey: String?
    /// Ordered bottom-to-top slot IDs representing custom Z-order.
    var slotOrder: [String]
    var slotStates: [DynamicSlotState]
    /// External folders attached as extra slots (e.g. shared Hair folder from Lark `Detail (slide)`).
    var externalFolderPaths: [String]

    init(
        variantID: String,
        selectedShapeKey: String? = nil,
        slotOrder: [String],
        slotStates: [DynamicSlotState],
        externalFolderPaths: [String] = []
    ) {
        self.variantID = variantID
        self.selectedShapeKey = selectedShapeKey
        self.slotOrder = slotOrder
        self.slotStates = slotStates
        self.externalFolderPaths = externalFolderPaths
    }

    enum CodingKeys: String, CodingKey {
        case variantID, selectedShapeKey, slotOrder, slotStates, externalFolderPaths
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        variantID = try c.decode(String.self, forKey: .variantID)
        selectedShapeKey = try c.decodeIfPresent(String.self, forKey: .selectedShapeKey)
        slotOrder = try c.decode([String].self, forKey: .slotOrder)
        slotStates = try c.decode([DynamicSlotState].self, forKey: .slotStates)
        externalFolderPaths = try c.decodeIfPresent([String].self, forKey: .externalFolderPaths) ?? []
    }
}

/// One selectable shape/body-type choice discovered for a shape-locked variant pack.
nonisolated struct DynamicShapeOption: Identifiable, Hashable, Sendable {
    /// Normalized canonical key (e.g. `"scottish fold"`, `"heavy"`).
    let id: String
    /// Human-readable display name (e.g. `"Scottish Fold"`, `"Heavy"`).
    let displayName: String
}

/// One selectable top-level branch/variant discovered inside a pack (e.g. `TỶ LỆ THỰC`, `XMAS › TỶ LỆ THỰC`, `MAN`, `WOMAN`).
nonisolated struct DynamicVariantPack: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let slots: [DynamicSlot]
    let totalFiles: Int
    /// Non-empty when multiple slots are shape-locked to a shared shape/body-type axis (e.g. Cat shapes or Doll body types).
    let shapeOptions: [DynamicShapeOption]

    init(id: String, name: String, slots: [DynamicSlot], totalFiles: Int, shapeOptions: [DynamicShapeOption] = []) {
        self.id = id
        self.name = name
        self.slots = slots
        self.totalFiles = totalFiles
        self.shapeOptions = shapeOptions
    }
}

/// Complete schema-free dynamic library discovered from ANY local or Google Drive folder.
nonisolated struct DynamicClipartLibrary: Sendable {
    let rootURL: URL
    let variants: [DynamicVariantPack]
    let canvasSize: Int
    let totalFiles: Int
    /// True when the specialized Pixar Character engine ALSO recognizes this pack cleanly.
    let supportsSpecializedCharacterMode: Bool
    /// Preview/demo images discovered inside the pack (e.g. `preview.png`, `pre.png`) for 1:1 artist reference comparison.
    let referencePreviews: [URL]
    /// Auto-detected recommended scene composition mode (`autoLineup` for catalogs/families, `fixedOverlap` for hands/couples).
    let recommendedLayout: DynamicRecommendedLayout

    init(
        rootURL: URL,
        variants: [DynamicVariantPack],
        canvasSize: Int,
        totalFiles: Int,
        supportsSpecializedCharacterMode: Bool,
        referencePreviews: [URL] = [],
        recommendedLayout: DynamicRecommendedLayout = .single
    ) {
        self.rootURL = rootURL
        self.variants = variants
        self.canvasSize = canvasSize
        self.totalFiles = totalFiles
        self.supportsSpecializedCharacterMode = supportsSpecializedCharacterMode
        self.referencePreviews = referencePreviews
        self.recommendedLayout = recommendedLayout
    }
}

nonisolated enum DynamicClipartKit {
    private static let ignoredExactNames: Set<String> = [
        "psd", "1psd", "ai", "eps", "raw", "ref", "reference", "references",
        "mock", "mockup", "mockups", "preview", "previews", "thumb", "thumbs",
        "thumbnail", "thumbnails", "unused", "backup", "old", "old ver", "old version",
        "temp", "tmp", "check", "render", "300", "flip-300", "flip 300",
        "__macosx", ".git", "khong dung", "demo", "template", "templates"
    ]

    private static let primaryImageExts: Set<String> = ["png", "webp", "tif", "tiff"]
    private static let fallbackImageExts: Set<String> = ["jpg", "jpeg"]

    /// Strips leading numbering prefixes such as `"1. PSD"`, `"2. HAIR"`, `"01_Body"`.
    static func stripLeadingNumbering(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.replacingOccurrences(
            of: #"^\d+\s*[\.\-\)_:]+\s*"#,
            with: "",
            options: .regularExpression
        )
        return stripped.isEmpty ? trimmed : stripped
    }

    /// Normalizes text to ASCII lowercase with collapsed whitespace for diacritic-insensitive matching.
    static func normalizedKey(_ raw: String) -> String {
        let noNum = stripLeadingNumbering(raw)
        let folded = noNum.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let replaced = folded.replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
        return replaced.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True if a directory is artist working/reference clutter (`1. PSD`, `Thumbnail eyes`, `thumb drink`, `OLD VER`, `check`, `300`, `FLIP-300`).
    static func shouldIgnoreDirectory(_ rawName: String) -> Bool {
        let key = normalizedKey(rawName)
        if key.isEmpty { return true }
        if ignoredExactNames.contains(key) { return true }
        let tokens = Set(key.split(separator: " ").map(String.init))
        if tokens.contains("psd") || tokens.contains("1psd") || tokens.contains("thumb") || tokens.contains("thumbnail") || tokens.contains("thumbnails") {
            return true
        }
        if key.hasPrefix("old ver") || key.hasPrefix("old version") || key.hasPrefix("thumb ") || key.hasPrefix("thumbnail ") {
            return true
        }
        if key == "300" || key == "flip 300" || key == "thumb 300" || key == "1thumb 300 psd" {
            return true
        }
        if tokens.contains("mockup") || tokens.contains("mockups") || tokens.contains("backup") || tokens.contains("khong") && tokens.contains("dung") {
            return true
        }
        return false
    }

    /// True if an image file is a preview/reference sheet rather than a compositable layer part.
    static func isPreviewImage(_ url: URL) -> Bool {
        let key = normalizedKey(url.deletingPathExtension().lastPathComponent)
        if key.isEmpty { return false }
        let exact: Set<String> = ["pre", "pree", "preview", "review", "demo", "cover", "thumb", "thumbnail"]
        if exact.contains(key) { return true }
        if key.hasPrefix("pre ") || key.hasPrefix("preview ") || key.hasSuffix(" pre") || key.hasSuffix(" preview") {
            return true
        }
        if key.range(of: #"^pre\s*\d+$"#, options: .regularExpression) != nil { return true }
        if key.range(of: #"^preview\s*\d+$"#, options: .regularExpression) != nil { return true }
        return false
    }

    /// Scans ANY folder recursively and builds a schema-free `DynamicClipartLibrary` with zero hardcoded structure.
    static func scan(root: URL) throws -> DynamicClipartLibrary {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else {
            throw NSError(domain: "DynamicClipart", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Folder does not exist: \(root.path)"])
        }

        final class DirNode: @unchecked Sendable {
            let url: URL
            let name: String
            let directImages: [ClipartAsset]
            let previewImages: [URL]
            let children: [DirNode]
            let totalImages: Int

            init(url: URL, name: String? = nil, directImages: [ClipartAsset], previewImages: [URL] = [], children: [DirNode]) {
                self.url = url
                self.name = name ?? url.lastPathComponent
                self.directImages = directImages
                self.previewImages = previewImages
                self.children = children
                self.totalImages = directImages.count + children.reduce(0) { $0 + $1.totalImages }
            }

            var isLeafWithImages: Bool { !directImages.isEmpty && children.isEmpty }
        }

        @Sendable func isTransparentWrapperName(_ raw: String) -> Bool {
            let key = normalizedKey(raw)
            if Int(key) != nil && key != "300" { return true } // e.g. `2000`
            return key == "png" || key == "files" || key == "images" || key == "export" || key == "new ver" || key == "new version"
        }

        func isSharedPartCategory(_ name: String) -> Bool {
            let key = normalizedKey(name)
            let sharedNames: Set<String> = [
                "hair", "hairs", "toc", "hair and beard", "hair beard", "toc rau",
                "beard", "beards", "rau",
                "accessory", "accessories", "phu kien",
                "prop", "props", "item", "items",
                "background", "backgrounds", "bg",
                "hat", "hats", "glasses", "kinh", "drinks", "drink", "pets", "effects"
            ]
            if sharedNames.contains(key) { return true }
            if key.hasPrefix("hair ") || key.hasSuffix(" hair") { return true }
            return false
        }

        func isCatalogBucketContainer(_ node: DirNode) -> Bool {
            guard node.children.count >= 2 else { return false }
            guard node.children.allSatisfy({ $0.isLeafWithImages }) else { return false }
            return looksLikeAlphabetOrCatalogBuckets(node.children.map(\.name))
        }

        func isNumberedPartGroup(_ node: DirNode) -> Bool {
            guard node.children.count >= 2, node.children.allSatisfy({ $0.isLeafWithImages }) else { return false }
            let stems = node.children.compactMap { ch -> (stem: String, num: Int)? in
                let key = normalizedKey(ch.name)
                let parts = key.split(separator: " ")
                guard parts.count >= 2, let last = parts.last, let n = Int(last) else { return nil }
                return (parts.dropLast().joined(separator: " "), n)
            }
            guard stems.count == node.children.count else { return false }
            let uniqueStems = Set(stems.map(\.stem))
            guard uniqueStems.count == 1 else { return false }
            // Confirm they share numeric skin/index codes (e.g. `001..004` in `hand 1..5`).
            let firstIndices = Set(node.children[0].directImages.compactMap(\.indexCode))
            return firstIndices.count >= 2
        }

        func shouldExpandSlotContainer(_ node: DirNode) -> Bool {
            if isCatalogBucketContainer(node) { return false }
            if isNumberedPartGroup(node) { return true }
            guard node.children.count >= 2 else { return false }
            var ranks: Set<Int> = []
            for ch in node.children {
                ranks.insert(heuristicZRank(for: ch.name))
            }
            return ranks.count >= 2
        }

        @Sendable func scanImages(in dir: URL, hasImageSubdirs: Bool) -> (assets: [ClipartAsset], previews: [URL]) {
            let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            let primary = items.filter { primaryImageExts.contains($0.pathExtension.lowercased()) }
            let fallback = items.filter { fallbackImageExts.contains($0.pathExtension.lowercased()) }
            let chosen = primary.isEmpty && !hasImageSubdirs ? fallback : primary
            let allImages = (primary + fallback).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            let previews = allImages.filter { isPreviewImage($0) }
            let filtered = hasImageSubdirs ? chosen.filter { !isPreviewImage($0) } : chosen.filter { !isPreviewImage($0) || chosen.count == 1 }
            let assets = filtered
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { url in
                    let stem = url.deletingPathExtension().lastPathComponent
                    return ClipartAsset(id: url.path, name: stem, url: url, indexCode: ClipartAsset.parseIndex(from: stem))
                }
            return (assets, previews)
        }

        func buildTree(_ dir: URL, depth: Int) -> DirNode? {
            if depth > 6 { return nil }
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let subdirs = items
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .filter { !shouldIgnoreDirectory($0.lastPathComponent) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

            var childNodes: [DirNode] = []
            if depth == 0 && subdirs.count >= 2 {
                // Parallel top-level enumeration drastically reduces latency on Google Drive Stream mounts.
                let lock = NSLock()
                var indexed = [(Int, DirNode)]()
                DispatchQueue.concurrentPerform(iterations: subdirs.count) { i in
                    if let node = buildTree(subdirs[i], depth: depth + 1) {
                        lock.withLock { indexed.append((i, node)) }
                    }
                }
                childNodes = indexed.sorted { $0.0 < $1.0 }.map(\.1)
            } else {
                for sub in subdirs {
                    if let node = buildTree(sub, depth: depth + 1) {
                        childNodes.append(node)
                    }
                }
            }

            let scanned = scanImages(in: dir, hasImageSubdirs: !childNodes.isEmpty)
            if scanned.assets.isEmpty && childNodes.isEmpty { return nil }

            // Unwrap transparent single-child wrapper folders like `hair/2000/*.png` or `pack/NEW VER/{...}`.
            if scanned.assets.isEmpty && childNodes.count == 1 && isTransparentWrapperName(childNodes[0].name) {
                let only = childNodes[0]
                return DirNode(
                    url: dir,
                    name: dir.lastPathComponent,
                    directImages: only.directImages,
                    previewImages: scanned.previews + only.previewImages,
                    children: only.children
                )
            }
            return DirNode(url: dir, directImages: scanned.assets, previewImages: scanned.previews, children: childNodes)
        }

        guard let tree = buildTree(root, depth: 0), tree.totalImages > 0 else {
            throw NSError(domain: "DynamicClipart", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "No PNG/WebP/JPG clipart images found inside \(root.lastPathComponent)."])
        }

        // Collect all discovered reference preview images (root previews first).
        func collectPreviews(_ node: DirNode) -> [URL] {
            var out = node.previewImages
            for ch in node.children { out.append(contentsOf: collectPreviews(ch)) }
            return out
        }
        let allPreviews = collectPreviews(tree)

        // MARK: Intra-Folder Semantic Sub-Slot Splitting

        /// Splits mixed garment/accessory assets inside a single folder (e.g. `pant 001..` + `tshirt 001..`, or `glasses.png` + `shoes.png`)
        /// into independent slots so users can wear both simultaneously.
        func splitMixedAssetsIfSemantic(_ assets: [ClipartAsset], baseName: String, idPrefix: String, isShared: Bool, exclusiveGroup: String?) -> [DynamicSlot]? {
            guard assets.count >= 2 else { return nil }
            struct Bucket {
                let label: String
                let rank: Int
                var items: [ClipartAsset]
            }
            var byCategory: [String: Bucket] = [:]
            for asset in assets {
                guard let cat = semanticFileCategory(for: asset.name) else { return nil }
                if var b = byCategory[cat.key] {
                    b.items.append(asset)
                    byCategory[cat.key] = b
                } else {
                    byCategory[cat.key] = Bucket(label: cat.label, rank: cat.rank, items: [asset])
                }
            }
            let distinctRanks = Set(byCategory.values.map(\.rank))
            // Only split if there are ≥2 genuinely distinct semantic layers (different Z-ranks or distinct accessory items).
            guard byCategory.count >= 2, distinctRanks.count >= 2 || byCategory.values.allSatisfy({ $0.items.count <= 3 }) else {
                return nil
            }
            return byCategory.values
                .sorted { ($0.rank, $0.label) < ($1.rank, $1.label) }
                .map { bucket in
                    let cleanBase = stripLeadingNumbering(baseName)
                    let slotName = cleanBase.isEmpty ? bucket.label : "\(cleanBase) · \(bucket.label)"
                    let slotID = idPrefix.isEmpty ? "\(baseName)/\(bucket.label)" : "\(idPrefix)/\(baseName)/\(bucket.label)"
                    return DynamicSlot(
                        id: slotID,
                        name: slotName,
                        groups: [DynamicAssetGroup(id: "\(slotID)/all", name: "All", assets: bucket.items)],
                        defaultZRank: bucket.rank,
                        defaultOptional: isLikelyOptional(name: bucket.label, zRank: bucket.rank),
                        isSharedSibling: isShared,
                        isCatalogBucket: false,
                        exclusiveGroup: exclusiveGroup,
                        allowSimultaneousAtRank: true
                    )
                }
        }

        // MARK: Parallel Shape-Dimension Detection (Cat Shapes / Doll Body Types)

        /// Checks if a set of sibling folders share a common Shape / Body-Type vocabulary
        /// (e.g. `GEMSTONE CAT`: `2000/{Long hair, Persian, ...}` + `EYES/{Long hair, Persian, ...}`,
        /// `CHUNKY CAT 3D`: `NEW VER/{Long hair, Scottish Fold, Short hair, Sphynx, EMOJI/{...}}` + `CHUNKY CAT XMAS/{...}`,
        /// `DOLL`: `body/{heavy, muscle}` + `underwear/{heavy, muscle}`).
        func detectShapeLockedVariant(from rootNode: DirNode) -> DynamicVariantPack? {
            // Candidate layer containers: either direct children of rootNode, OR rootNode's unwrapped primary container + sibling attribute containers.
            struct AttrSource {
                let name: String
                let rank: Int
                let isOptional: Bool
                let shapeDirs: [DirNode]
            }

            func directShapeChildren(of node: DirNode) -> [DirNode] {
                node.children.filter { $0.isLeafWithImages && !isCatalogBucketContainer($0) }
            }

            func anyImageShapeChildren(of node: DirNode) -> [DirNode] {
                node.children.filter { $0.totalImages > 0 && !isCatalogBucketContainer($0) }
            }

            func flattenImages(of node: DirNode) -> [ClipartAsset] {
                var out = node.directImages
                for ch in node.children { out.append(contentsOf: flattenImages(of: ch)) }
                return out
            }

            var attrSources: [AttrSource] = []

            // Case 1: Root children themselves are parallel containers of leaf shape dirs (e.g. `2000/` + `EYES/`, or `body/` + `underwear/`).
            let pureShapeContainers = rootNode.children.filter { ch in
                let leaves = directShapeChildren(of: ch)
                return leaves.count >= 2 && leaves.count == ch.children.count && ch.directImages.isEmpty
            }

            // Case 2: One child (like `NEW VER`) contains leaf shape dirs PLUS nested attribute dirs (like `EMOJI/`),
            // alongside sibling attribute containers (like `CHUNKY CAT XMAS/`).
            let mixedContainers = rootNode.children.filter { ch in
                let leaves = directShapeChildren(of: ch)
                return leaves.count >= 2 && !ch.children.isEmpty && leaves.count < ch.children.count
            }

            if !mixedContainers.isEmpty {
                for mc in mixedContainers {
                    let baseLeaves = directShapeChildren(of: mc)
                    attrSources.append(AttrSource(
                        name: isTransparentWrapperName(mc.name) ? "Body / Fur" : stripLeadingNumbering(mc.name),
                        rank: 30,
                        isOptional: false,
                        shapeDirs: baseLeaves
                    ))
                    for nested in mc.children where !nested.isLeafWithImages {
                        let nestedShapes = anyImageShapeChildren(of: nested)
                        if nestedShapes.count >= 2 {
                            let r = heuristicZRank(for: nested.name)
                            attrSources.append(AttrSource(
                                name: stripLeadingNumbering(nested.name),
                                rank: r == 85 ? 55 : r,
                                isOptional: true,
                                shapeDirs: nestedShapes
                            ))
                        }
                    }
                }
                for pc in pureShapeContainers {
                    let clean = stripLeadingNumbering(pc.name)
                    let r = heuristicZRank(for: clean)
                    let isSeasonal = isSeasonalEditionName(clean)
                    attrSources.append(AttrSource(
                        name: clean,
                        rank: isSeasonal ? 135 : (r == 85 ? 55 : r),
                        isOptional: isSeasonal || isLikelyOptional(name: clean, zRank: r),
                        shapeDirs: directShapeChildren(of: pc)
                    ))
                }
            } else if pureShapeContainers.count >= 2 {
                // Ensure these aren't identical edition copies (like `CÙNG TỶ LỆ` vs `TỶ LỆ THỰC` where both have `A..V-Y`).
                let anyCatalog = pureShapeContainers.contains { isCatalogBucketContainer($0) }
                if anyCatalog { return nil }
                for (idx, pc) in pureShapeContainers.enumerated() {
                    let clean = stripLeadingNumbering(pc.name)
                    let isWrapper = isTransparentWrapperName(clean)
                    let rawRank = isWrapper ? 30 : heuristicZRank(for: clean)
                    let isSeasonal = isSeasonalEditionName(clean)
                    let effectiveRank = isSeasonal ? 135 : (idx == 0 && rawRank == 85 ? 30 : rawRank)
                    let label = isWrapper ? "Body / Base" : clean
                    attrSources.append(AttrSource(
                        name: label,
                        rank: effectiveRank,
                        isOptional: isSeasonal || (idx > 0 && effectiveRank >= 60 && !normalizedKey(clean).contains("underwear") && !normalizedKey(clean).contains("eye")),
                        shapeDirs: directShapeChildren(of: pc)
                    ))
                }
            }

            guard attrSources.count >= 2 else { return nil }

            // Verify at least 2 distinct Z-ranks (so we don't accidentally merge `Man/` + `Woman/` or `Normal/` + `Flip/`!).
            let distinctRanks = Set(attrSources.map(\.rank))
            guard distinctRanks.count >= 2 else { return nil }

            // Use the primary base source (lowest Z-rank, largest shape count) as canonical Shape Vocabulary.
            guard let primary = attrSources.min(by: { ($0.rank, -$0.shapeDirs.count) < ($1.rank, -$1.shapeDirs.count) }) else {
                return nil
            }
            let canonicalShapes: [DynamicShapeOption] = primary.shapeDirs.map { dir in
                DynamicShapeOption(id: normalizedKey(dir.name), displayName: stripLeadingNumbering(dir.name))
            }
            guard canonicalShapes.count >= 2 else { return nil }
            let canonicalKeys = canonicalShapes.map(\.id)

            // Every other source must match ≥60% of its children to the canonical shape vocabulary.
            for src in attrSources where src.name != primary.name {
                var hits = 0
                for d in src.shapeDirs {
                    if !matchShapeKeys(for: d.name, against: canonicalKeys).isEmpty { hits += 1 }
                }
                if Double(hits) / Double(max(1, src.shapeDirs.count)) < 0.6 {
                    return nil
                }
            }

            // Build unified shape-locked slots!
            var slots: [DynamicSlot] = []
            for src in attrSources.sorted(by: { ($0.rank, $0.name) < ($1.rank, $1.name) }) {
                let groups: [DynamicAssetGroup] = src.shapeDirs.map { dir in
                    let keys = matchShapeKeys(for: dir.name, against: canonicalKeys)
                    return DynamicAssetGroup(
                        id: dir.url.path,
                        name: stripLeadingNumbering(dir.name),
                        assets: flattenImages(of: dir),
                        shapeKeys: keys
                    )
                }
                slots.append(DynamicSlot(
                    id: "Shape/\(src.name)",
                    name: src.name,
                    groups: groups,
                    defaultZRank: src.rank,
                    defaultOptional: src.isOptional,
                    isSharedSibling: false
                ))
            }
            let total = slots.reduce(0) { $0 + $1.allAssets.count }
            return DynamicVariantPack(
                id: rootNode.url.path,
                name: rootNode.name,
                slots: slots,
                totalFiles: total,
                shapeOptions: canonicalShapes
            )
        }

        // MARK: Role-Scoped Shared Library Resolver

        /// Extracts only the relevant shared slots for a given variant role (e.g. `2. HAIR/{MAN, WOMAN, BEARDS, BABY, TODDLER}`
        /// gives `HAIR/MAN` + `HAIR/BEARDS` to `MAN`, and `HAIR/WOMAN` to `WOMAN`).
        func sharedSlotsForRole(_ roleName: String, from leafSiblings: [DirNode], rootDirectImages: [ClipartAsset], rootURL: URL) -> [DynamicSlot] {
            let roleKey = normalizedKey(roleName)
            var out: [DynamicSlot] = []

            for sib in leafSiblings {
                let sibClean = stripLeadingNumbering(sib.name)
                // Check if this shared folder has role-named children (e.g. `2. HAIR/{MAN, WOMAN, BABY, TODDLER, BEARDS}`).
                let roleChildren = sib.children.filter { isRoleFolderName($0.name) || normalizedKey($0.name).contains("beard") }
                if !roleChildren.isEmpty {
                    let matched = roleChildren.filter { child in
                        roleMatches(variantRoleKey: roleKey, sharedChildName: child.name)
                    }
                    if !matched.isEmpty {
                        for m in matched {
                            let childKey = normalizedKey(m.name)
                            let label = childKey.contains("beard") ? "Beards" : sibClean
                            out.append(makeSlot(from: m, displayName: label, idPrefix: "Shared/\(sibClean)", isShared: true))
                        }
                        continue
                    }
                }
                if shouldExpandSlotContainer(sib) {
                    for grand in sib.children {
                        out.append(makeSlot(from: grand, displayName: stripLeadingNumbering(grand.name), idPrefix: "Shared/\(sibClean)", isShared: true))
                    }
                } else {
                    out.append(makeSlot(from: sib, displayName: sibClean, idPrefix: "Shared", isShared: true))
                }
            }

            if !rootDirectImages.isEmpty {
                if let split = splitMixedAssetsIfSemantic(rootDirectImages, baseName: "", idPrefix: "Shared", isShared: true, exclusiveGroup: nil) {
                    out.append(contentsOf: split)
                } else {
                    out.append(DynamicSlot(
                        id: "Shared/_root",
                        name: "Props / Root",
                        groups: [DynamicAssetGroup(id: rootURL.path, name: "All", assets: rootDirectImages)],
                        defaultZRank: 130,
                        defaultOptional: true,
                        isSharedSibling: true
                    ))
                }
            }
            return out
        }

        // Convert a subtree rooted at `slotNode` into one `DynamicSlot` (flattening deep nested categories into AssetGroups).
        func makeSlot(
            from node: DirNode,
            displayName: String? = nil,
            idPrefix: String,
            isShared: Bool = false,
            isCatalog: Bool = false,
            exclusiveGroup: String? = nil,
            allowSimultaneous: Bool = false,
            suggestedSyncGroup: String? = nil
        ) -> DynamicSlot {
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
            let cleanName = displayName ?? stripLeadingNumbering(node.name)
            let slotID = idPrefix.isEmpty ? node.name : "\(idPrefix)/\(node.name)"
            let rank = isCatalog ? 50 : heuristicZRank(for: cleanName)
            let seasonal = isSeasonalEditionName(cleanName)
            let optional = (isCatalog || allowSimultaneous) ? false : (seasonal || isLikelyOptional(name: cleanName, zRank: rank))
            return DynamicSlot(
                id: slotID,
                name: cleanName,
                groups: groups,
                defaultZRank: rank,
                defaultOptional: optional,
                isSharedSibling: isShared,
                isCatalogBucket: isCatalog,
                exclusiveGroup: exclusiveGroup,
                allowSimultaneousAtRank: allowSimultaneous,
                suggestedSyncGroup: suggestedSyncGroup
            )
        }

        /// Builds slots from a variant node whose children represent individual layer slots (or a catalog bucket tree).
        func buildSlots(from variantNode: DirNode, sharedSlots: [DynamicSlot]) -> [DynamicSlot] {
            // Check 1: Catalog bucket container (e.g. `2D SNOOPY DOG/TỶ LỆ THỰC/{A, B, C, D-F, G-K...}`)!
            if isCatalogBucketContainer(variantNode) {
                let slot = makeSlot(
                    from: variantNode,
                    displayName: "Item / Breed",
                    idPrefix: "",
                    isShared: false,
                    isCatalog: true
                )
                return [slot] + sharedSlots
            }

            // Detect whether this variant has both a normal outfit and seasonal outfits (e.g. `outfit/` + `XMAS outfit/`).
            let hasNormalOutfit = variantNode.children.contains { ch in
                let k = normalizedKey(ch.name)
                return (k == "outfit" || k == "outfits") && !isSeasonalEditionName(k)
            }
            let hasSeasonalOutfit = variantNode.children.contains { ch in
                let k = normalizedKey(ch.name)
                return (k.contains("outfit") || k.contains("xmas") || k.contains("halloween")) && isSeasonalEditionName(k)
            }
            let outfitExclusiveTag: String? = (hasNormalOutfit && hasSeasonalOutfit) ? "outfit_edition" : nil

            var slots: [DynamicSlot] = []
            if !variantNode.directImages.isEmpty {
                if let split = splitMixedAssetsIfSemantic(
                    variantNode.directImages,
                    baseName: "",
                    idPrefix: variantNode.name,
                    isShared: false,
                    exclusiveGroup: nil
                ) {
                    slots.append(contentsOf: split)
                } else if variantNode.directImages.count == 1, !variantNode.children.isEmpty,
                          let only = variantNode.directImages.first,
                          let cat = semanticFileCategory(for: only.name) {
                    slots.append(DynamicSlot(
                        id: "\(variantNode.name)/\(cat.label)",
                        name: cat.label,
                        groups: [DynamicAssetGroup(id: variantNode.url.path, name: "All", assets: [only])],
                        defaultZRank: cat.rank,
                        defaultOptional: isLikelyOptional(name: cat.label, zRank: cat.rank),
                        isSharedSibling: false
                    ))
                } else {
                    let rank = heuristicZRank(for: variantNode.name)
                    slots.append(DynamicSlot(
                        id: "\(variantNode.name)/_direct",
                        name: variantNode.children.isEmpty ? stripLeadingNumbering(variantNode.name) : "\(stripLeadingNumbering(variantNode.name)) (Base)",
                        groups: [DynamicAssetGroup(id: variantNode.url.path, name: "All", assets: variantNode.directImages)],
                        defaultZRank: rank,
                        defaultOptional: false,
                        isSharedSibling: false
                    ))
                }
            }

            for child in variantNode.children {
                let childKey = normalizedKey(child.name)
                let isOutfitFolder = childKey.contains("outfit")
                let isSeasonal = isSeasonalEditionName(childKey)
                let exclTag: String? = (isOutfitFolder && outfitExclusiveTag != nil) ? outfitExclusiveTag : nil

                if isCatalogBucketContainer(child) {
                    slots.append(makeSlot(from: child, idPrefix: "", isCatalog: true))
                } else if isNumberedPartGroup(child) {
                    // e.g. `FAMILY HAND/CHILD/{hand 1..5}` -> 5 independent toggleable slots synced on skin index!
                    for grand in child.children {
                        slots.append(makeSlot(
                            from: grand,
                            displayName: "\(stripLeadingNumbering(child.name)) · \(stripLeadingNumbering(grand.name))",
                            idPrefix: child.name,
                            allowSimultaneous: true,
                            suggestedSyncGroup: "A"
                        ))
                    }
                } else if !isSeasonal && shouldExpandSlotContainer(child) {
                    if !child.directImages.isEmpty {
                        if let split = splitMixedAssetsIfSemantic(child.directImages, baseName: child.name, idPrefix: "", isShared: false, exclusiveGroup: exclTag) {
                            slots.append(contentsOf: split)
                        } else {
                            slots.append(DynamicSlot(
                                id: "\(child.name)/_root",
                                name: stripLeadingNumbering(child.name),
                                groups: [DynamicAssetGroup(id: child.url.path, name: "All", assets: child.directImages)],
                                defaultZRank: heuristicZRank(for: child.name),
                                defaultOptional: false,
                                isSharedSibling: false,
                                exclusiveGroup: exclTag
                            ))
                        }
                    }
                    for grand in child.children {
                        slots.append(makeSlot(from: grand, idPrefix: child.name, exclusiveGroup: exclTag))
                    }
                } else if child.isLeafWithImages, !isSeasonal,
                          let split = splitMixedAssetsIfSemantic(child.directImages, baseName: child.name, idPrefix: "", isShared: false, exclusiveGroup: nil) {
                    // e.g. `MAN/body/{body 001.., face 001..}` or `MAN/outfit/{pant 001.., tshirt 001..}` -> complementary independent slots!
                    slots.append(contentsOf: split)
                } else {
                    let s = makeSlot(from: child, idPrefix: "", exclusiveGroup: exclTag)
                    if isSeasonal && exclTag != nil {
                        slots.append(DynamicSlot(
                            id: s.id, name: s.name, groups: s.groups,
                            defaultZRank: s.defaultZRank, defaultOptional: true,
                            isSharedSibling: s.isSharedSibling, isCatalogBucket: s.isCatalogBucket,
                            exclusiveGroup: exclTag
                        ))
                    } else {
                        slots.append(s)
                    }
                }
            }

            // Attach role-scoped shared sibling slots (e.g. `2. HAIR/MAN` -> `MAN`) if not already present.
            let existingNames = Set(slots.filter { $0.allAssets.count > 1 }.map { normalizedKey($0.name) })
            for shared in sharedSlots {
                if !existingNames.contains(normalizedKey(shared.name)) {
                    slots.append(shared)
                }
            }

            // Auto-link skin-indexed primary slots (e.g. `DAD`/`MOM`/`hand 1..5`, or `body` + `face` + `hand`) to Sync Group A
            // when they share the exact same small numeric index set (2..10 codes like 001..004).
            let skinIndexCandidates = slots.filter { slot in
                let codes = Set(slot.allAssets.compactMap(\.indexCode))
                let k = normalizedKey(slot.name)
                let isSkinCarrier = k.contains("body") || k.contains("face") || k.contains("hand")
                    || k == "dad" || k == "mom" || k == "young" || k == "old"
                return isSkinCarrier && codes.count >= 2 && codes.count <= 10
            }
            if skinIndexCandidates.count >= 2 {
                let candidateIDs = Set(skinIndexCandidates.map(\.id))
                slots = slots.map { sl in
                    guard candidateIDs.contains(sl.id), sl.suggestedSyncGroup == nil else { return sl }
                    return DynamicSlot(
                        id: sl.id, name: sl.name, groups: sl.groups,
                        defaultZRank: sl.defaultZRank, defaultOptional: sl.defaultOptional,
                        isSharedSibling: sl.isSharedSibling, isExternal: sl.isExternal,
                        isCatalogBucket: sl.isCatalogBucket, exclusiveGroup: sl.exclusiveGroup,
                        allowSimultaneousAtRank: sl.allowSimultaneousAtRank || normalizedKey(sl.name) == "dad" || normalizedKey(sl.name) == "mom",
                        suggestedSyncGroup: "A"
                    )
                }
            }

            // Sort bottom-to-top by heuristic Z-rank, then natural name.
            slots.sort { lhs, rhs in
                if lhs.defaultZRank != rhs.defaultZRank { return lhs.defaultZRank < rhs.defaultZRank }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            // If only 1 slot exists (catalog/alphabet/breed pack), ensure it's non-optional.
            if slots.count == 1, let only = slots.first, only.defaultOptional {
                slots = [DynamicSlot(
                    id: only.id, name: only.name, groups: only.groups,
                    defaultZRank: only.defaultZRank, defaultOptional: false,
                    isSharedSibling: only.isSharedSibling, isExternal: only.isExternal,
                    isCatalogBucket: only.isCatalogBucket, exclusiveGroup: only.exclusiveGroup,
                    allowSimultaneousAtRank: only.allowSimultaneousAtRank,
                    suggestedSyncGroup: only.suggestedSyncGroup
                )]
            }
            return slots
        }

        func isMultiSlotBranch(_ node: DirNode) -> Bool {
            node.children.count >= 2 && node.children.contains(where: { !$0.directImages.isEmpty || !$0.children.isEmpty })
        }

        // MARK: Assemble Variants

        var variants: [DynamicVariantPack] = []
        var recommendedLayout: DynamicRecommendedLayout = .single

        if tree.children.isEmpty {
            let slot = DynamicSlot(
                id: tree.name,
                name: stripLeadingNumbering(tree.name),
                groups: [DynamicAssetGroup(id: tree.url.path, name: "All", assets: tree.directImages)],
                defaultZRank: 50,
                defaultOptional: false,
                isSharedSibling: false,
                isCatalogBucket: tree.directImages.count >= 12
            )
            variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: [slot], totalFiles: tree.totalImages))
            recommendedLayout = tree.directImages.count >= 6 ? .autoLineup : .single
        } else if let shapeLocked = detectShapeLockedVariant(from: tree) {
            // Shape-Locked Multi-Part pack (e.g. `GEMSTONE CAT`, `CHUNKY CAT 3D`, `DOLL`)!
            variants.append(shapeLocked)
            recommendedLayout = .autoLineup
        } else {
            let branchCandidates = tree.children.filter { isMultiSlotBranch($0) && !isSharedPartCategory($0.name) }
            let leafSiblings = tree.children.filter { !isMultiSlotBranch($0) || isSharedPartCategory($0.name) }

            if branchCandidates.count >= 2 {
                // Expand 1 nested variant level when sub-branches are sibling poses/angles/editions
                // (same Z-rank, e.g. `XMAS/{CÙNG TỶ LỆ, TỶ LỆ THỰC}` or `TEEN/{Boy, Girl}` or `Dáng người 1/{Left, Right}`).
                for branch in branchCandidates {
                    let subBranches = branch.children.filter { isMultiSlotBranch($0) && !isSharedPartCategory($0.name) }
                    let subShared = branch.children.filter { isSharedPartCategory($0.name) }
                    let distinctSubRanks = Set(subBranches.map { heuristicZRank(for: $0.name) })
                    if subBranches.count >= 2 && (subBranches.count + subShared.count) == branch.children.count && distinctSubRanks.count == 1 {
                        for sub in subBranches {
                            let roleLabel = "\(branch.name) › \(sub.name)"
                            let scopedShared = sharedSlotsForRole(
                                sub.name,
                                from: leafSiblings + subShared,
                                rootDirectImages: tree.directImages,
                                rootURL: tree.url
                            )
                            let slots = buildSlots(from: sub, sharedSlots: scopedShared)
                            let count = slots.reduce(0) { $0 + $1.allAssets.count }
                            variants.append(DynamicVariantPack(id: sub.url.path, name: roleLabel, slots: slots, totalFiles: count))
                        }
                    } else {
                        let scopedShared = sharedSlotsForRole(
                            branch.name,
                            from: leafSiblings,
                            rootDirectImages: tree.directImages,
                            rootURL: tree.url
                        )
                        let slots = buildSlots(from: branch, sharedSlots: scopedShared)
                        let count = slots.reduce(0) { $0 + $1.allAssets.count }
                        variants.append(DynamicVariantPack(id: branch.url.path, name: branch.name, slots: slots, totalFiles: count))
                    }
                }

                let allCatalogs = variants.allSatisfy { $0.slots.count == 1 && $0.slots[0].isCatalogBucket }
                if allCatalogs {
                    // e.g. `2D SNOOPY DOG` -> lineup 2-6 dogs side-by-side!
                    recommendedLayout = .autoLineup
                } else {
                    let hasCoupleOrFamilyRoles = variants.contains { v in
                        let k = normalizedKey(v.name)
                        return k.contains("man") || k.contains("woman") || k.contains("dad") || k.contains("mom")
                            || k.contains("baby") || k.contains("toddler") || k.contains("teen")
                    }
                    recommendedLayout = hasCoupleOrFamilyRoles ? .autoLineup : .single
                }
            } else if isCatalogBucketContainer(tree) {
                let slot = makeSlot(from: tree, displayName: "Item / Breed", idPrefix: "", isCatalog: true)
                variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: [slot], totalFiles: tree.totalImages))
                recommendedLayout = .autoLineup
            } else {
                let slots = buildSlots(from: tree, sharedSlots: [])
                let count = slots.reduce(0) { $0 + $1.allAssets.count }
                variants.append(DynamicVariantPack(id: tree.url.path, name: tree.name, slots: slots, totalFiles: count))
                let hasSimultaneousFixedParts = slots.contains(where: \.allowSimultaneousAtRank)
                recommendedLayout = hasSimultaneousFixedParts ? .fixedOverlap : .single
            }
        }

        // Detect canvas size lazily from the first available asset (1 header read only — fast even on Drive Stream).
        var detectedSize = 2000
        if let firstURL = variants.first?.slots.first?.allAssets.first?.url,
           let px = imageMaxDimension(firstURL), px > 0 {
            detectedSize = px
        }

        let supportsSpecialized = (try? ClipartKit.scan(root: root))?.genders.contains(where: {
            !$0.bodiesBySkin.isEmpty && !$0.ageGroups.isEmpty && !$0.jobs.isEmpty
        }) ?? false

        return DynamicClipartLibrary(
            rootURL: root,
            variants: variants,
            canvasSize: detectedSize,
            totalFiles: tree.totalImages,
            supportsSpecializedCharacterMode: supportsSpecialized,
            referencePreviews: allPreviews,
            recommendedLayout: recommendedLayout
        )
    }

    /// Scans ANY external folder (e.g. a shared `HAIR/` folder from Lark `Detail (slide)`) and builds a mountable `DynamicSlot`.
    static func makeExternalSlot(from folderURL: URL) throws -> DynamicSlot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folderURL.path) else {
            throw NSError(domain: "DynamicClipart", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "External folder not found: \(folderURL.path)"])
        }
        var groups: [DynamicAssetGroup] = []
        func walk(_ dir: URL, rel: String, depth: Int) {
            if depth > 4 { return }
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let imgs = items
                .filter { primaryImageExts.contains($0.pathExtension.lowercased()) && !isPreviewImage($0) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { u in
                    let stem = u.deletingPathExtension().lastPathComponent
                    return ClipartAsset(id: u.path, name: stem, url: u, indexCode: ClipartAsset.parseIndex(from: stem))
                }
            if !imgs.isEmpty {
                groups.append(DynamicAssetGroup(id: dir.path, name: rel.isEmpty ? "All" : rel, assets: imgs))
            }
            let subs = items
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .filter { !shouldIgnoreDirectory($0.lastPathComponent) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for sub in subs {
                let nextRel = rel.isEmpty ? sub.lastPathComponent : "\(rel) / \(sub.lastPathComponent)"
                walk(sub, rel: nextRel, depth: depth + 1)
            }
        }
        walk(folderURL, rel: "", depth: 0)
        guard !groups.isEmpty else {
            throw NSError(domain: "DynamicClipart", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "No PNG/WebP images found inside \(folderURL.lastPathComponent)."])
        }
        let cleanName = stripLeadingNumbering(folderURL.lastPathComponent)
        let rank = heuristicZRank(for: cleanName)
        return DynamicSlot(
            id: "External/\(folderURL.path)",
            name: "\(cleanName) (Ext)",
            groups: groups,
            defaultZRank: rank,
            defaultOptional: false,
            isSharedSibling: false,
            isExternal: true
        )
    }

    // MARK: - Fuzzy Shape, Role & Semantic Helpers

    /// Matches a folder name against a canonical list of normalized shape keys (handles typos like `scottidh fold`
    /// and combined folders like `Short hair - Scottish` matching both `short hair` and `scottish fold`).
    static func matchShapeKeys(for folderName: String, against canonicalKeys: [String]) -> [String] {
        let key = normalizedKey(folderName)
        if key.isEmpty { return [] }
        // Exact match first
        if canonicalKeys.contains(key) { return [key] }

        // Check compound segments separated by `-`, `/`, `&`, `,`
        let rawSegments = folderName
            .components(separatedBy: CharacterSet(charactersIn: "-/&,+"))
            .map { normalizedKey($0) }
            .filter { !$0.isEmpty }
        var matched: [String] = []
        for seg in (rawSegments.count > 1 ? rawSegments : [key]) {
            for canon in canonicalKeys {
                if seg == canon
                    || (seg.count >= 5 && (canon.hasPrefix(seg) || seg.hasPrefix(canon)))
                    || (seg.count >= 6 && canon.count >= 6 && levenshtein(seg, canon) <= 2) {
                    if !matched.contains(canon) { matched.append(canon) }
                }
            }
        }
        return matched
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let s = Array(a), t = Array(b)
        if s.isEmpty { return t.count }
        if t.isEmpty { return s.count }
        var prev = Array(0...t.count)
        var curr = [Int](repeating: 0, count: t.count + 1)
        for i in 1...s.count {
            curr[0] = i
            for j in 1...t.count {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[t.count]
    }

    private static func isRoleFolderName(_ raw: String) -> Bool {
        let k = normalizedKey(raw)
        let roles: Set<String> = [
            "man", "woman", "men", "women", "dad", "mom", "boy", "girl",
            "teen", "teen boy", "teen girl", "toddler", "baby", "kid", "child"
        ]
        return roles.contains(k)
    }

    private static func roleMatches(variantRoleKey: String, sharedChildName: String) -> Bool {
        let c = normalizedKey(sharedChildName)
        let vTokens = Set(variantRoleKey.split(separator: " ").map(String.init))
        let cTokens = Set(c.split(separator: " ").map(String.init))
        if variantRoleKey == c { return true }
        if cTokens.contains("beard") || cTokens.contains("beards") {
            return vTokens.contains("man") || vTokens.contains("dad") || vTokens.contains("men")
        }
        if vTokens.contains("man") || vTokens.contains("dad") || vTokens.contains("men") {
            return c == "man" || c == "dad" || c == "men"
        }
        if vTokens.contains("woman") || vTokens.contains("mom") || vTokens.contains("women") {
            return c == "woman" || c == "mom" || c == "women"
        }
        if vTokens.contains("baby") { return c == "baby" }
        if vTokens.contains("toddler") { return c == "toddler" }
        if vTokens.contains("teen") {
            if c == "teen" { return true }
            if vTokens.contains("boy") { return c == "teen boy" || c == "boy" || c == "man" }
            if vTokens.contains("girl") { return c == "teen girl" || c == "girl" || c == "woman" }
        }
        if vTokens.contains("boy") { return c == "boy" || c == "teen boy" || c == "man" }
        if vTokens.contains("girl") { return c == "girl" || c == "teen girl" || c == "woman" }
        return false
    }

    private static func isSeasonalEditionName(_ raw: String) -> Bool {
        let k = normalizedKey(raw)
        return containsAny(k, ["xmas", "christmas", "halloween", "valentine", "independence", "easter", "thanksgiving", "fall"])
    }

    private static func semanticFileCategory(for stem: String) -> (key: String, label: String, rank: Int)? {
        let k = normalizedKey(stem)
        if containsAny(k, ["bodysuit", "dress", "jumpsuit", "romper", "pijama", "pajama", "overall", "vay"]) { return ("dress", "Full Outfit", 78) }
        if containsAny(k, ["body", "skin", "torso", "than"]) { return ("body", "Body", 30) }
        if containsAny(k, ["face", "head", "mat", "dau"]) { return ("face", "Face", 40) }
        if containsAny(k, ["eye", "brow"]) { return ("eyes", "Eyes", 50) }
        if containsAny(k, ["beard", "mustache", "rau"]) { return ("beard", "Beard", 60) }
        if containsAny(k, ["shoe", "sneaker", "boot", "sock", "sandal", "heel", "giay"]) { return ("shoes", "Shoes", 68) }
        if containsAny(k, ["pant", "jean", "short", "skirt", "legging", "trouser", "quan"]) { return ("pants", "Pants", 72) }
        if containsAny(k, ["tshirt", "t shirt", "shirt", "tank", "top", "sweater", "hoodie", "blouse", "sweatshirt", "swt", "sws", "polo", "ao"]) {
            return ("top", "Top / Shirt", 82)
        }
        if containsAny(k, ["jacket", "coat", "vest", "cardigan", "blazer", "khoac"]) { return ("outer", "Jacket / Outer", 90) }
        if containsAny(k, ["glass", "sunglass", "kinh"]) { return ("glasses", "Glasses", 112) }
        if containsAny(k, ["scarf", "tie", "bowtie", "necklace", "collar", "khan"]) { return ("neck", "Scarf / Neck", 114) }
        if containsAny(k, ["hand", "arm", "tay"]) { return ("hand", "Hand", 120) }
        if containsAny(k, ["hat", "cap", "helmet", "beanie", "crown", "bow", "mu", "non"]) { return ("hat", "Hat", 140) }
        return nil
    }

    /// Detects catalog buckets like `A`, `B`, `C`, `D-F`, `G-K`, `L-O`, `1-10`, `A-C`.
    static func looksLikeAlphabetOrCatalogBuckets(_ names: [String]) -> Bool {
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

    /// Intelligent Z-order heuristic (bottom = low, top = high). Works for English & Vietnamese names.
    static func heuristicZRank(for rawName: String) -> Int {
        let s = normalizedKey(rawName)
        if containsAny(s, ["background", "backdrop", "scene", "nen", "bg", "frame"]) { return 10 }
        if containsAny(s, ["hair back", "back hair", "tail", "wing", "cape", "canh"]) { return 20 }
        if containsAny(s, ["body", "base", "skin", "pose", "dang nguoi", "dog", "cat", "pet", "normal", "dad", "mom"]) { return 30 }
        if containsAny(s, ["face", "head", "mat", "dau", "mouth", "mieng", "nose", "young", "old"]) { return 40 }
        if containsAny(s, ["eye", "brow", "blush", "makeup", "emoji"]) { return 50 }
        if containsAny(s, ["beard", "mustache", "rau"]) { return 60 }
        if containsAny(s, ["underwear", "pant", "jean", "short", "skirt", "shoe", "boot", "sneaker", "sock", "quan", "giay"]) { return 70 }
        if containsAny(s, ["shirt", "tshirt", "t shirt", "top", "turtleneck", "sweater", "hoodie", "dress", "outfit", "uniform", "suit", "clothe", "ao", "vay"]) { return 80 }
        if containsAny(s, ["jacket", "coat", "vest", "overall", "apron", "outer", "cardigan", "khoac"]) { return 90 }
        if containsAny(s, ["hair", "toc", "wig"]) { return 100 }
        if containsAny(s, ["glass", "kinh", "mask", "collar", "scarf", "tie", "bow", "necklace", "jewelry"]) { return 110 }
        if containsAny(s, ["hand", "arm", "tay"]) { return 120 }
        if containsAny(s, ["drink", "cup", "mug", "item", "prop", "tool", "bag", "accessory", "accessories", "phu kien", "pumpkin", "gift", "hold", "xmas"]) { return 130 }
        if containsAny(s, ["hat", "helmet", "cap", "crown", "beanie", "mu", "non"]) { return 140 }
        if containsAny(s, ["sparkle", "star", "text", "quote", "overlay", "effect", "foreground"]) { return 150 }
        return 85
    }

    private static func isLikelyOptional(name: String, zRank: Int) -> Bool {
        if zRank <= 50 { return false } // Background, Body, Face, Eyes are primary
        if zRank == 70 || zRank == 80 { return false } // Pants / Underwear / Primary Outfit
        if zRank == 100 { return false } // Primary Hair
        return zRank >= 90 || zRank == 60 // Jackets, Beards, Glasses, Drinks, Items, Hats, Props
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

    // MARK: - Shape-Lock Propagation, Sync Links & Placement

    /// Applies pack-level Shape lock: switches every shape-locked slot to the group matching `shapeKey`,
    /// preserving the current asset indexCode (e.g. eye color 002) whenever possible.
    static func applyShapeLock(
        shapeKey: String,
        in variant: DynamicVariantPack,
        states: inout [DynamicSlotState]
    ) {
        for i in states.indices {
            guard let slot = variant.slots.first(where: { $0.id == states[i].slotID }), slot.isShapeLocked else { continue }
            let matching = slot.groupsMatching(shapeKey: shapeKey)
            guard let targetGroup = matching.first else { continue }
            let currentIndex = states[i].selectedAssetID.flatMap { aid in slot.allAssets.first(where: { $0.id == aid })?.indexCode }
            states[i].selectedGroupID = targetGroup.id
            if states[i].selectedAssetID != nil {
                if let idx = currentIndex, let sameIdx = targetGroup.assets.first(where: { $0.indexCode == idx }) {
                    states[i].selectedAssetID = sameIdx.id
                } else {
                    states[i].selectedAssetID = targetGroup.assets.first?.id
                }
            }
        }
    }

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

    /// Resolves the eligible asset pool for a slot during Batch Export, respecting `shapeKey`, active group, and `whitelistedAssetIDs`.
    static func batchPool(for slot: DynamicSlot, state: DynamicSlotState, shapeKey: String?) -> [ClipartAsset] {
        let basePool: [ClipartAsset]
        if slot.isShapeLocked, let shapeKey, !shapeKey.isEmpty {
            basePool = slot.groupsMatching(shapeKey: shapeKey).flatMap(\.assets)
        } else if slot.isCatalogBucket {
            // Catalog buckets (`A..V-Y`) span all breeds unless narrowed by whitelist.
            basePool = slot.allAssets
        } else if slot.hasMultipleGroups {
            basePool = slot.groups.first(where: { $0.id == state.selectedGroupID })?.assets ?? slot.allAssets
        } else {
            basePool = slot.allAssets
        }
        if !state.whitelistedAssetIDs.isEmpty {
            let allow = Set(state.whitelistedAssetIDs)
            let filtered = basePool.filter { allow.contains($0.id) }
            if !filtered.isEmpty { return filtered }
        }
        return basePool
    }

    /// Computes a centered, non-destructive placement for an arbitrary asset inside `canvasSize × canvasSize`.
    static func placement(for asset: ClipartAsset, state: DynamicSlotState, canvasSize: Int) -> ClipartPlacement {
        let doc = Double(max(1, canvasSize))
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

    /// Resolves current Dynamic Slot states (in user's Z-order) into a standard `ClipartCombination`.
    static func buildCombination(
        variant: DynamicVariantPack,
        slotOrder: [String],
        states: [DynamicSlotState],
        canvasSize: Int,
        extraSlots: [DynamicSlot] = []
    ) -> ClipartCombination? {
        let allSlots = variant.slots + extraSlots
        let slotMap = Dictionary(uniqueKeysWithValues: allSlots.map { ($0.id, $0) })
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })

        let orderedIDs = slotOrder.filter { slotMap[$0] != nil }
            + allSlots.map(\.id).filter { !slotOrder.contains($0) }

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
        let stem = ([varSlug] + stemParts).joined(separator: "_").prefix(140)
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

    /// O(1) overflow-safe combination count estimate for any number of dynamic slots (respects whitelist & shape lock).
    static func estimateBatchCount(
        variant: DynamicVariantPack,
        states: [DynamicSlotState],
        maxCount: Int,
        shapeKey: String? = nil,
        extraSlots: [DynamicSlot] = []
    ) -> (total: Int, capped: Int, overflowed: Bool) {
        let allSlots = variant.slots + extraSlots
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })
        var total: Int64 = 1
        var overflowed = false
        var activeAny = false
        var seenSyncGroups = Set<String>()

        for slot in allSlots {
            guard let st = stateMap[slot.id], st.isEnabled else { continue }
            let choices: Int
            if st.varyInBatch {
                if let g = st.syncGroup, !g.isEmpty {
                    if seenSyncGroups.contains(g) {
                        choices = 1
                    } else {
                        seenSyncGroups.insert(g)
                        let pool = batchPool(for: slot, state: st, shapeKey: shapeKey)
                        choices = max(1, pool.count + (st.includeNoneInBatch ? 1 : 0))
                    }
                } else {
                    let pool = batchPool(for: slot, state: st, shapeKey: shapeKey)
                    choices = max(1, pool.count + (st.includeNoneInBatch ? 1 : 0))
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

    /// Generates combinations dynamically across all enabled slots respecting Lock/Vary, Whitelist, Shape Lock, Sync Links, Seeded Stratified Sample, and Max Cap.
    static func generateBatchCombinations(
        variant: DynamicVariantPack,
        slotOrder: [String],
        states: [DynamicSlotState],
        canvasSize: Int,
        randomize: Bool,
        maxCount: Int,
        shapeKey: String? = nil,
        extraSlots: [DynamicSlot] = [],
        seed: UInt64? = nil
    ) -> [ClipartCombination] {
        let allSlots = variant.slots + extraSlots
        let slotMap = Dictionary(uniqueKeysWithValues: allSlots.map { ($0.id, $0) })
        let stateMap = Dictionary(uniqueKeysWithValues: states.map { ($0.slotID, $0) })
        let orderedIDs = slotOrder.filter { slotMap[$0] != nil }
            + allSlots.map(\.id).filter { !slotOrder.contains($0) }

        struct SlotChoices {
            let slot: DynamicSlot
            let baseState: DynamicSlotState
            let options: [ClipartAsset?]
        }

        var choiceList: [SlotChoices] = []
        var syncLeaders: [String: String] = [:]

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
                        choiceList.append(SlotChoices(slot: slot, baseState: st, options: [nil]))
                        continue
                    }
                }
                let pool = batchPool(for: slot, state: st, shapeKey: shapeKey)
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
        var rng = SeededPRNG(seed: seed ?? UInt64.random(in: 1...UInt64.max))

        // Stratified diverse sampling when randomize is ON and combination space is large.
        if randomize && maxCount > 0 {
            let est = estimateBatchCount(variant: variant, states: states, maxCount: maxCount, shapeKey: shapeKey, extraSlots: extraSlots)
            if est.overflowed || est.total > maxCount * 2 {
                var seen = Set<String>()
                var sampled: [ClipartCombination] = []
                // Build shuffled cyclic queues per slot so items are evenly stratified instead of randomly clumping.
                var shuffledQueues: [[ClipartAsset?]] = choiceList.map { ch in
                    var arr = ch.options
                    if arr.count > 1 { arr.shuffle(using: &rng) }
                    return arr
                }
                var cursors = [Int](repeating: 0, count: choiceList.count)
                var attempts = 0
                let maxAttempts = maxCount * 16
                while sampled.count < maxCount && attempts < maxAttempts {
                    attempts += 1
                    var curStates = states
                    var leaderIdxByGroup: [String: Int] = [:]
                    for (ci, ch) in choiceList.enumerated() {
                        guard let idx = curStates.firstIndex(where: { $0.slotID == ch.slot.id }) else { continue }
                        if let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] != ch.slot.id {
                            if let targetIdx = leaderIdxByGroup[g] {
                                let pool = batchPool(for: ch.slot, state: ch.baseState, shapeKey: shapeKey)
                                curStates[idx].selectedAssetID = (pool.first(where: { $0.indexCode == targetIdx })
                                    ?? ch.slot.allAssets.first(where: { $0.indexCode == targetIdx }))?.id
                            }
                            continue
                        }
                        var queue = shuffledQueues[ci]
                        let pick: ClipartAsset?
                        if queue.count <= 1 {
                            pick = queue.first ?? nil
                        } else {
                            if cursors[ci] >= queue.count {
                                queue.shuffle(using: &rng)
                                shuffledQueues[ci] = queue
                                cursors[ci] = 0
                            }
                            pick = queue[cursors[ci]]
                            cursors[ci] += 1
                        }
                        curStates[idx].selectedAssetID = pick?.id
                        if let g = ch.baseState.syncGroup, !g.isEmpty, let code = pick?.indexCode {
                            leaderIdxByGroup[g] = code
                        }
                    }
                    if let combo = buildCombination(variant: variant, slotOrder: orderedIDs, states: curStates, canvasSize: canvasSize, extraSlots: extraSlots),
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
                if let combo = buildCombination(variant: variant, slotOrder: orderedIDs, states: workingStates, canvasSize: canvasSize, extraSlots: extraSlots) {
                    results.append(combo)
                }
                return
            }
            let ch = choiceList[depth]
            guard let stIdx = workingStates.firstIndex(where: { $0.slotID == ch.slot.id }) else {
                walk(depth + 1)
                return
            }
            if ch.baseState.isEnabled, ch.baseState.varyInBatch,
               let g = ch.baseState.syncGroup, !g.isEmpty, syncLeaders[g] != ch.slot.id {
                let prev = workingStates[stIdx].selectedAssetID
                if let targetIdx = leaderIdxByGroup[g] {
                    let pool = batchPool(for: ch.slot, state: ch.baseState, shapeKey: shapeKey)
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
        if randomize { results.shuffle(using: &rng) }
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

/// Deterministic splitmix64 PRNG for reproducible seeded stratified sampling.
nonisolated struct SeededPRNG: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
