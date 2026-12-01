import CoreGraphics
import Foundation

// MARK: - Multi-Subject Scene Composer, Detailed Layout Settings & Anti-Explosion Batch Engine

/// How multiple subjects in a scene are positioned relative to each other.
nonisolated enum ClipartSceneLayoutMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case single = "Single"
    case autoLineup = "Lineup"
    case balancedGrid = "Grid"
    case fixedOverlap = "Overlap"
    var id: String { rawValue }
}

/// Vertical alignment rule across subjects in `Lineup` or `Grid` mode.
nonisolated enum ClipartVerticalAlign: String, CaseIterable, Identifiable, Codable, Sendable {
    case bottomBaseline = "Bottom Baseline"
    case center = "Center"
    case top = "Top"
    var id: String { rawValue }
}

/// How subject heights are normalized relative to each other.
nonisolated enum ClipartScaleMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case nativeArtistRatio = "Native Ratio"
    case equalHeight = "Equal Height"
    var id: String { rawValue }
}

/// Horizontal facing rule for multi-subject scenes.
nonisolated enum ClipartFacingRule: String, CaseIterable, Identifiable, Codable, Sendable {
    case asIs = "As Is"
    case faceInward = "Face Inward"
    var id: String { rawValue }
}

/// Target canvas aspect / print frame for preview, Canvas import, and Batch Export.
nonisolated enum ClipartCanvasFramePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case autoTight = "Auto Tight"
    case square2000 = "Square 2000×2000"
    case square3000 = "Square 3000×3000"
    case square4000 = "Square 4000×4000"
    case tee4500x5400 = "DTG Tee 4500×5400"
    case landscape3000x2000 = "Wide 3000×2000"
    case mug2475x1155 = "Mug 2475×1155"
    case custom = "Custom W×H"
    var id: String { rawValue }

    var fixedSize: (width: Int, height: Int)? {
        switch self {
        case .autoTight, .custom: return nil
        case .square2000: return (2000, 2000)
        case .square3000: return (3000, 3000)
        case .square4000: return (4000, 4000)
        case .tee4500x5400: return (4500, 5400)
        case .landscape3000x2000: return (3000, 2000)
        case .mug2475x1155: return (2475, 1155)
        }
    }
}

/// Complete explicit composition & framing settings for a scene.
nonisolated struct ClipartSceneLayoutSettings: Codable, Equatable, Hashable, Sendable {
    var mode: ClipartSceneLayoutMode = .autoLineup
    var verticalAlign: ClipartVerticalAlign = .bottomBaseline
    var scaleMode: ClipartScaleMode = .nativeArtistRatio
    var facingRule: ClipartFacingRule = .asIs
    /// Horizontal gap between subject bounding boxes in source canvas pixels (negative = cozy overlap).
    var spacingPx: Double = 36
    /// Vertical gap between rows in `balancedGrid` mode.
    var rowSpacingPx: Double = 60
    /// Max items per row in `balancedGrid` mode (`0` = automatic balanced split like 2 top + 3 bottom for 5 items).
    var gridMaxColumns: Int = 0
    /// Safe margin around the composed artwork as a fraction of the output frame (`0.05` = 5%).
    var marginPercent: Double = 5.0
    var framePreset: ClipartCanvasFramePreset = .autoTight
    var customWidth: Int = 3000
    var customHeight: Int = 2000

    func resolvedFixedFrame() -> (width: Int, height: Int)? {
        if framePreset == .custom {
            return (max(256, min(12000, customWidth)), max(256, min(12000, customHeight)))
        }
        return framePreset.fixedSize
    }
}

/// One independent subject (character / dog / cat / part group) placed inside a multi-subject scene.
nonisolated struct ClipartSceneSubject: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var label: String
    var variantID: String
    var selectedShapeKey: String?
    var slotOrder: [String]
    var slotStates: [DynamicSlotState]
    var externalFolderPaths: [String]
    var scale: Double
    var offsetX: Double
    var offsetY: Double
    var flipX: Bool
    var isVisible: Bool

    init(
        id: UUID = UUID(),
        label: String,
        variantID: String,
        selectedShapeKey: String? = nil,
        slotOrder: [String],
        slotStates: [DynamicSlotState],
        externalFolderPaths: [String] = [],
        scale: Double = 1.0,
        offsetX: Double = 0,
        offsetY: Double = 0,
        flipX: Bool = false,
        isVisible: Bool = true
    ) {
        self.id = id
        self.label = label
        self.variantID = variantID
        self.selectedShapeKey = selectedShapeKey
        self.slotOrder = slotOrder
        self.slotStates = slotStates
        self.externalFolderPaths = externalFolderPaths
        self.scale = scale
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.flipX = flipX
        self.isVisible = isVisible
    }
}

/// Combination generation strategy to prevent unintended combinatorial explosions.
nonisolated enum ClipartBatchStrategy: String, CaseIterable, Identifiable, Codable, Sendable {
    case stratifiedSample = "Smart Diverse Sample"
    case exactCartesian = "Exact All (Guarded)"
    var id: String { rawValue }
}

/// Subfolder organization rule for batch output.
nonisolated enum ClipartSubfolderGrouping: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "Flat (No Subfolders)"
    case byVariant = "By Edition / Role"
    case bySubjectCount = "By Subject Count (2x, 3x…)"
    case byShape = "By Shape / Body Type"
    var id: String { rawValue }
}

/// Explicit guardrails & output rules for Multi-Subject / Dynamic Batch Export.
nonisolated struct ClipartSceneBatchConfig: Codable, Equatable, Hashable, Sendable {
    var strategy: ClipartBatchStrategy = .stratifiedSample
    /// Exact number of files to generate when `strategy == .stratifiedSample` (or hard safety cap in Cartesian mode).
    var targetCount: Int = 25
    /// Reproducible PRNG seed (`0` = fresh random seed each run).
    var seed: UInt64 = 42
    /// Prevents picking the exact same asset twice across subjects `#1..#N` in the same composed image.
    var uniqueSubjectsInScene: Bool = true
    var subfolderGrouping: ClipartSubfolderGrouping = .byVariant
    var filenamePrefix: String = ""
}

/// One line in the transparent multiplication breakdown shown before exporting.
nonisolated struct ClipartBatchFactor: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let choices: Int
    let isLocked: Bool
    let isWhitelisted: Bool
}

/// O(1) estimate + breakdown for a Scene Batch Export.
nonisolated struct ClipartSceneBatchEstimate: Sendable {
    let totalSpace: Int
    let plannedExports: Int
    let overflowed: Bool
    let factors: [ClipartBatchFactor]
    let warning: String?
}

/// Named reusable Composition + Batch Recipe persisted in Application Support.
nonisolated struct ClipartCompositionRecipe: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var subjectCount: Int
    var subjectVariantNames: [String]
    var layout: ClipartSceneLayoutSettings
    var batchConfig: ClipartSceneBatchConfig

    init(
        id: UUID = UUID(),
        name: String,
        subjectCount: Int,
        subjectVariantNames: [String],
        layout: ClipartSceneLayoutSettings,
        batchConfig: ClipartSceneBatchConfig
    ) {
        self.id = id
        self.name = name
        self.subjectCount = subjectCount
        self.subjectVariantNames = subjectVariantNames
        self.layout = layout
        self.batchConfig = batchConfig
    }
}

/// Scene Composer engine: measures real alpha bounding boxes, aligns baselines, applies facing/margins/POD framing,
/// and builds both preview/export `ClipartCombination`s and anti-explosion batch queues.
nonisolated enum ClipartSceneKit {

    /// Builds default subject #1 for a freshly scanned library.
    static func makeSubject(
        label: String,
        variant: DynamicVariantPack,
        externalSlots: [DynamicSlot] = [],
        externalPaths: [String] = []
    ) -> ClipartSceneSubject {
        let initialShape = variant.shapeOptions.first?.id
        let allSlots = variant.slots + externalSlots
        var states = DynamicSlotState.defaultStates(for: allSlots, initialShapeKey: initialShape)
        if let initialShape {
            DynamicClipartKit.applyShapeLock(shapeKey: initialShape, in: variant, states: &states)
        }
        // Guarantee at least one visible layer so initial preview is never empty.
        if states.allSatisfy({ !$0.isEnabled || $0.selectedAssetID == nil }),
           let firstIdx = states.indices.first,
           let firstSlot = allSlots.first {
            let pool = firstSlot.groupsMatching(shapeKey: initialShape).first?.assets ?? firstSlot.allAssets
            states[firstIdx].isEnabled = true
            states[firstIdx].selectedAssetID = pool.first?.id
        }
        return ClipartSceneSubject(
            label: label,
            variantID: variant.id,
            selectedShapeKey: initialShape,
            slotOrder: allSlots.map(\.id),
            slotStates: states,
            externalFolderPaths: externalPaths
        )
    }

    /// Resolves a list of 1..8 Subjects + explicit `ClipartSceneLayoutSettings` into ONE `ClipartCombination`
    /// carrying exact rectangular canvas dimensions (`canvasWidth × canvasHeight`), per-subject `groupName`, and non-destructive `flipX`.
    static func buildSceneCombination(
        library: DynamicClipartLibrary,
        subjects: [ClipartSceneSubject],
        layout: ClipartSceneLayoutSettings,
        externalSlotsByPath: [String: DynamicSlot] = [:],
        subfolderGrouping: ClipartSubfolderGrouping = .byVariant,
        filenamePrefix: String = ""
    ) -> ClipartCombination? {
        let docSize = max(1, library.canvasSize)
        let activeSubjects = subjects.filter(\.isVisible)
        guard !activeSubjects.isEmpty else { return nil }

        struct ResolvedSubject {
            let subject: ClipartSceneSubject
            let variant: DynamicVariantPack
            let rawCombo: ClipartCombination
            /// Tight alpha bounding box in source document space (`0..docSize`).
            let contentBox: CGRect
            let effectiveFlipX: Bool
        }

        let count = activeSubjects.count
        var resolvedList: [ResolvedSubject] = []
        for (idx, subj) in activeSubjects.enumerated() {
            guard let variant = library.variants.first(where: { $0.id == subj.variantID }) ?? library.variants.first else {
                continue
            }
            let extSlots = subj.externalFolderPaths.compactMap { externalSlotsByPath[$0] }
            guard let rawCombo = DynamicClipartKit.buildCombination(
                variant: variant,
                slotOrder: subj.slotOrder,
                states: subj.slotStates,
                canvasSize: docSize,
                extraSlots: extSlots
            ) else { continue }

            // Compute union tight alpha bbox across all layers of this subject.
            var unionRect = CGRect.null
            for layer in rawCombo.layers {
                let p = layer.placement
                if let m = ClipartKit.partMetrics(for: layer.asset.url), m.pixelWidth > 0, m.pixelHeight > 0 {
                    let sx = p.width / Double(m.pixelWidth)
                    let sy = p.height / Double(m.pixelHeight)
                    let r = CGRect(
                        x: p.originX + Double(m.x0) * sx,
                        y: p.originY + Double(m.y0) * sy,
                        width: m.width * sx,
                        height: m.height * sy
                    )
                    unionRect = unionRect.isNull ? r : unionRect.union(r)
                } else {
                    let r = CGRect(x: p.originX, y: p.originY, width: p.width, height: p.height)
                    unionRect = unionRect.isNull ? r : unionRect.union(r)
                }
            }
            if unionRect.isNull || unionRect.width < 1 || unionRect.height < 1 {
                unionRect = CGRect(x: 0, y: 0, width: Double(docSize), height: Double(docSize))
            }

            let autoFlip: Bool = (layout.facingRule == .faceInward && count >= 2 && idx >= count / 2)
            let finalFlip = subj.flipX != autoFlip
            resolvedList.append(ResolvedSubject(
                subject: subj,
                variant: variant,
                rawCombo: rawCombo,
                contentBox: unionRect,
                effectiveFlipX: finalFlip
            ))
        }

        guard !resolvedList.isEmpty else { return nil }

        // Effective layout mode: fall back to `.single` when only 1 subject exists.
        let effectiveMode: ClipartSceneLayoutMode = (resolvedList.count == 1 && layout.mode != .fixedOverlap)
            ? .single
            : layout.mode

        // Compute target scale per subject (native artist ratio vs equal height).
        let referenceHeight: Double = {
            let heights = resolvedList.map { $0.contentBox.height * max(0.1, $0.subject.scale) }
            guard !heights.isEmpty else { return Double(docSize) * 0.8 }
            return heights.reduce(0, +) / Double(heights.count)
        }()

        func subjectScale(_ item: ResolvedSubject) -> Double {
            let userScale = max(0.1, min(4.0, item.subject.scale))
            switch layout.scaleMode {
            case .nativeArtistRatio:
                return userScale
            case .equalHeight:
                let baseH = max(1, item.contentBox.height)
                return (referenceHeight / baseH) * userScale
            }
        }

        // Map each subject's layers into an intermediate "scene space" (top-left origin).
        struct PlacedLayer {
            let groupName: String
            let slot: String
            let asset: ClipartAsset
            let scrubAboveY: Int?
            var rect: CGRect
            let flipX: Bool
            let scale: Double
        }

        var placedLayers: [PlacedLayer] = []
        var sceneContentRect = CGRect.null

        func appendSubjectLayers(
            _ item: ResolvedSubject,
            scale s: Double,
            targetBoxOrigin: CGPoint,
            groupLabel: String
        ) {
            let box = item.contentBox
            // Map source point (x, y) inside `box` -> scene coordinates, handling horizontal mirror around `box.midX`.
            for layer in item.rawCombo.layers {
                let p = layer.placement
                let relX: Double
                if item.effectiveFlipX {
                    let mirroredRight = box.maxX - (p.originX - box.minX)
                    let mirroredLeft = mirroredRight - p.width
                    relX = mirroredLeft - box.minX
                } else {
                    relX = p.originX - box.minX
                }
                let relY = p.originY - box.minY
                let destRect = CGRect(
                    x: targetBoxOrigin.x + relX * s + item.subject.offsetX,
                    y: targetBoxOrigin.y + relY * s + item.subject.offsetY,
                    width: p.width * s,
                    height: p.height * s
                )
                placedLayers.append(PlacedLayer(
                    groupName: groupLabel,
                    slot: layer.slot,
                    asset: layer.asset,
                    scrubAboveY: layer.scrubAboveY,
                    rect: destRect,
                    flipX: item.effectiveFlipX != p.flipX,
                    scale: p.scale * s
                ))
            }
            let placedBox = CGRect(
                x: targetBoxOrigin.x + item.subject.offsetX,
                y: targetBoxOrigin.y + item.subject.offsetY,
                width: box.width * s,
                height: box.height * s
            )
            sceneContentRect = sceneContentRect.isNull ? placedBox : sceneContentRect.union(placedBox)
        }

        switch effectiveMode {
        case .single, .fixedOverlap:
            for (idx, item) in resolvedList.enumerated() {
                let s = max(0.1, min(4.0, item.subject.scale))
                let grp = resolvedList.count == 1 ? item.subject.label : "\(idx + 1). \(item.subject.label)"
                // Preserve exact native artist coordinates inside `docSize × docSize`.
                let origin = CGPoint(
                    x: item.contentBox.minX * s + (Double(docSize) * (1 - s) * 0.5),
                    y: item.contentBox.minY * s + (Double(docSize) * (1 - s) * 0.5)
                )
                appendSubjectLayers(item, scale: s, targetBoxOrigin: origin, groupLabel: grp)
            }
            if layout.framePreset == .autoTight && effectiveMode == .fixedOverlap {
                sceneContentRect = CGRect(x: 0, y: 0, width: Double(docSize), height: Double(docSize))
            }

        case .autoLineup:
            let scales = resolvedList.map(subjectScale)
            let maxH = zip(resolvedList, scales).map { $0.0.contentBox.height * $0.1 }.max() ?? Double(docSize)
            var cursorX: Double = 0
            for (idx, item) in resolvedList.enumerated() {
                let s = scales[idx]
                let w = item.contentBox.width * s
                let h = item.contentBox.height * s
                let y: Double
                switch layout.verticalAlign {
                case .bottomBaseline: y = maxH - h
                case .center: y = (maxH - h) * 0.5
                case .top: y = 0
                }
                let grp = "\(idx + 1). \(item.subject.label)"
                appendSubjectLayers(item, scale: s, targetBoxOrigin: CGPoint(x: cursorX, y: y), groupLabel: grp)
                cursorX += w + layout.spacingPx
            }

        case .balancedGrid:
            let scales = resolvedList.map(subjectScale)
            let n = resolvedList.count
            // Smart balanced rows: e.g. 5 items -> [2, 3] (like GEMSTONE CAT pre.png!), 4 -> [2, 2], 6 -> [3, 3].
            let rowCounts: [Int]
            if layout.gridMaxColumns > 0 {
                let cols = max(1, layout.gridMaxColumns)
                var rows: [Int] = []
                var rem = n
                while rem > 0 {
                    rows.append(min(cols, rem))
                    rem -= cols
                }
                rowCounts = rows
            } else if n <= 3 {
                rowCounts = [n]
            } else if n == 5 {
                rowCounts = [2, 3]
            } else {
                let top = n / 2
                rowCounts = [top, n - top]
            }

            // Precompute row widths & max heights to center every row horizontally.
            var rowSlices: [Range<Int>] = []
            var start = 0
            for rc in rowCounts {
                rowSlices.append(start..<(start + rc))
                start += rc
            }
            let rowWidths: [Double] = rowSlices.map { range in
                var w: Double = 0
                for i in range {
                    w += resolvedList[i].contentBox.width * scales[i]
                    if i + 1 < range.upperBound { w += layout.spacingPx }
                }
                return w
            }
            let maxRowW = rowWidths.max() ?? Double(docSize)
            var cursorY: Double = 0

            for (rIdx, range) in rowSlices.enumerated() {
                let rowH = range.map { resolvedList[$0].contentBox.height * scales[$0] }.max() ?? Double(docSize)
                var cursorX = (maxRowW - rowWidths[rIdx]) * 0.5
                for i in range {
                    let item = resolvedList[i]
                    let s = scales[i]
                    let w = item.contentBox.width * s
                    let h = item.contentBox.height * s
                    let yOff: Double
                    switch layout.verticalAlign {
                    case .bottomBaseline: yOff = rowH - h
                    case .center: yOff = (rowH - h) * 0.5
                    case .top: yOff = 0
                    }
                    let grp = "\(i + 1). \(item.subject.label)"
                    appendSubjectLayers(item, scale: s, targetBoxOrigin: CGPoint(x: cursorX, y: cursorY + yOff), groupLabel: grp)
                    cursorX += w + layout.spacingPx
                }
                cursorY += rowH + layout.rowSpacingPx
            }
        }

        guard !placedLayers.isEmpty, !sceneContentRect.isNull else { return nil }

        // Map scene space into final output canvas (Auto Tight OR Fixed POD Preset Frame).
        let marginFrac = max(0.0, min(0.25, layout.marginPercent / 100.0))
        let outW: Int
        let outH: Int
        let finalScale: Double
        let shiftX: Double
        let shiftY: Double

        if let fixed = layout.resolvedFixedFrame() {
            outW = fixed.width
            outH = fixed.height
            let availW = Double(outW) * (1.0 - 2.0 * marginFrac)
            let availH = Double(outH) * (1.0 - 2.0 * marginFrac)
            finalScale = min(availW / max(1.0, sceneContentRect.width), availH / max(1.0, sceneContentRect.height))
            let scaledW = sceneContentRect.width * finalScale
            let scaledH = sceneContentRect.height * finalScale
            shiftX = (Double(outW) - scaledW) * 0.5 - sceneContentRect.minX * finalScale
            shiftY = (Double(outH) - scaledH) * 0.5 - sceneContentRect.minY * finalScale
        } else if effectiveMode == .fixedOverlap || (effectiveMode == .single && resolvedList.count == 1) {
            outW = docSize
            outH = docSize
            finalScale = 1.0
            shiftX = 0
            shiftY = 0
        } else {
            // Auto Tight: preserve crisp native resolution with clean symmetric margin.
            let pad = max(sceneContentRect.width, sceneContentRect.height) * marginFrac
            let rawW = sceneContentRect.width + pad * 2
            let rawH = sceneContentRect.height + pad * 2
            // Clamp extreme widths safely at 8000 px so memory stays bounded.
            let capScale = min(1.0, 8000.0 / max(1.0, max(rawW, rawH)))
            outW = max(512, Int((rawW * capScale).rounded()))
            outH = max(512, Int((rawH * capScale).rounded()))
            finalScale = capScale
            shiftX = (pad - sceneContentRect.minX) * capScale
            shiftY = (pad - sceneContentRect.minY) * capScale
        }

        let resolvedLayers: [ClipartResolvedLayer] = placedLayers.map { pl in
            let p = ClipartPlacement(
                originX: pl.rect.minX * finalScale + shiftX,
                originY: pl.rect.minY * finalScale + shiftY,
                width: pl.rect.width * finalScale,
                height: pl.rect.height * finalScale,
                scale: pl.scale * finalScale,
                flipX: pl.flipX
            )
            return ClipartResolvedLayer(
                slot: pl.slot,
                asset: pl.asset,
                placement: p,
                scrubAboveY: pl.scrubAboveY,
                subjectGroupName: resolvedList.count > 1 ? pl.groupName : nil
            )
        }

        // Build clean filename stem, dynamic CSV metadata, and subfolder path.
        var meta: [String: String] = [:]
        var orderedCols: [String] = []
        var stemParts: [String] = []

        if !filenamePrefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stemParts.append(filenamePrefix.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-"))
        }
        if resolvedList.count > 1 {
            stemParts.append("\(resolvedList.count)x")
        }

        for (idx, item) in resolvedList.enumerated() {
            let prefix = resolvedList.count > 1 ? "S\(idx + 1) " : ""
            for col in item.rawCombo.dynamicSlotOrder {
                let colName = "\(prefix)\(col)"
                orderedCols.append(colName)
                meta[colName] = item.rawCombo.dynamicMetadata[col] ?? ""
            }
            let primaryAsset = item.rawCombo.layers.first?.asset.slug ?? item.variant.name
            stemParts.append(primaryAsset)
        }

        let stem = String(stemParts.joined(separator: "_").prefix(120))
        let subfolder: String
        switch subfolderGrouping {
        case .none:
            subfolder = ""
        case .byVariant:
            subfolder = resolvedList.count == 1
                ? resolvedList[0].variant.name.replacingOccurrences(of: " › ", with: "_").replacingOccurrences(of: "/", with: "-")
                : "\(resolvedList.count)x_\(effectiveMode.rawValue)"
        case .bySubjectCount:
            subfolder = "\(resolvedList.count)-subjects"
        case .byShape:
            let shape = resolvedList.compactMap { $0.subject.selectedShapeKey }.first ?? "default"
            subfolder = shape.replacingOccurrences(of: " ", with: "-")
        }

        return ClipartCombination(
            id: "\(stem)_\(outW)x\(outH)_\(resolvedLayers.count)",
            filenameStem: stem,
            gender: resolvedList.first?.variant.name ?? library.rootURL.lastPathComponent,
            skinCode: 0,
            age: "",
            eyeName: "",
            job: effectiveMode.rawValue,
            baseOutfitName: "",
            outerLayerName: "",
            accessoryName: "",
            hatName: "",
            hairName: "",
            layers: resolvedLayers,
            warnings: [],
            dynamicMetadata: meta,
            dynamicSlotOrder: orderedCols,
            dynamicSubfolder: subfolder,
            canvasWidth: outW,
            canvasHeight: outH
        )
    }

    // MARK: - O(1) Multiplication Breakdown & Anti-Explosion Batch Generation

    /// Computes exact per-position/per-slot multiplication factors and planned output count before exporting.
    static func estimateSceneBatch(
        library: DynamicClipartLibrary,
        subjects: [ClipartSceneSubject],
        batchConfig: ClipartSceneBatchConfig,
        externalSlotsByPath: [String: DynamicSlot] = [:]
    ) -> ClipartSceneBatchEstimate {
        let activeSubjects = subjects.filter(\.isVisible)
        guard !activeSubjects.isEmpty else {
            return ClipartSceneBatchEstimate(totalSpace: 0, plannedExports: 0, overflowed: false, factors: [], warning: nil)
        }

        var factors: [ClipartBatchFactor] = []
        var total: Int64 = 1
        var overflowed = false

        for (sIdx, subj) in activeSubjects.enumerated() {
            guard let variant = library.variants.first(where: { $0.id == subj.variantID }) ?? library.variants.first else {
                continue
            }
            let extSlots = subj.externalFolderPaths.compactMap { externalSlotsByPath[$0] }
            let allSlots = variant.slots + extSlots
            let stateMap = Dictionary(uniqueKeysWithValues: subj.slotStates.map { ($0.slotID, $0) })
            var seenSync = Set<String>()

            for slot in allSlots {
                guard let st = stateMap[slot.id], st.isEnabled else { continue }
                let prefix = activeSubjects.count > 1 ? "#\(sIdx + 1) \(subj.label) · " : ""
                let choices: Int
                let isLocked: Bool
                let isWhite = !st.whitelistedAssetIDs.isEmpty

                if st.varyInBatch {
                    if let g = st.syncGroup, !g.isEmpty, !seenSync.insert(g).inserted {
                        choices = 1
                        isLocked = true
                    } else {
                        let pool = DynamicClipartKit.batchPool(for: slot, state: st, shapeKey: subj.selectedShapeKey)
                        choices = max(1, pool.count + (st.includeNoneInBatch ? 1 : 0))
                        isLocked = choices <= 1
                    }
                } else {
                    choices = 1
                    isLocked = true
                }

                if !isLocked || activeSubjects.count == 1 {
                    factors.append(ClipartBatchFactor(
                        id: "\(subj.id.uuidString)/\(slot.id)",
                        label: "\(prefix)\(slot.name)",
                        choices: choices,
                        isLocked: isLocked,
                        isWhitelisted: isWhite
                    ))
                }

                let (next, ov) = total.multipliedReportingOverflow(by: Int64(choices))
                if ov || next > 10_000_000 {
                    total = 10_000_000
                    overflowed = true
                } else {
                    total = next
                }
            }
        }

        let totalInt = Int(total)
        let cap = max(1, batchConfig.targetCount)
        let planned: Int
        let warning: String?

        switch batchConfig.strategy {
        case .stratifiedSample:
            planned = min(totalInt, cap)
            warning = nil
        case .exactCartesian:
            if overflowed || totalInt > cap {
                planned = cap
                warning = "Total space (\(overflowed ? "10M+" : totalInt.formatted())) exceeds safety cap (\(cap.formatted())). Only first \(cap.formatted()) files will be exported — switch to Smart Diverse Sample or add Whitelist filters."
            } else {
                planned = totalInt
                warning = totalInt > 500 ? "Exporting \(totalInt.formatted()) high-res files may take several minutes. Consider Whitelist or Smart Diverse Sample." : nil
            }
        }

        return ClipartSceneBatchEstimate(
            totalSpace: totalInt,
            plannedExports: planned,
            overflowed: overflowed,
            factors: factors,
            warning: warning
        )
    }

    /// Generates Multi-Subject / Single-Subject batch combinations with anti-explosion guardrails:
    /// - Reproducible seeded Stratified Sampling (`stratifiedSample`)
    /// - Per-slot Whitelists & Lock-by-default
    /// - `uniqueSubjectsInScene` enforcement (no duplicate dog/person in the same lineup!)
    static func generateSceneBatchCombinations(
        library: DynamicClipartLibrary,
        subjects: [ClipartSceneSubject],
        layout: ClipartSceneLayoutSettings,
        batchConfig: ClipartSceneBatchConfig,
        externalSlotsByPath: [String: DynamicSlot] = [:]
    ) -> [ClipartCombination] {
        let activeSubjects = subjects.filter(\.isVisible)
        guard !activeSubjects.isEmpty else { return [] }

        // Fast exact path for 1-subject Exact Cartesian mode
        if activeSubjects.count == 1, batchConfig.strategy == .exactCartesian {
            let subj = activeSubjects[0]
            guard let variant = library.variants.first(where: { $0.id == subj.variantID }) ?? library.variants.first else {
                return []
            }
            let extSlots = subj.externalFolderPaths.compactMap { externalSlotsByPath[$0] }
            let rawCombos = DynamicClipartKit.generateBatchCombinations(
                variant: variant,
                slotOrder: subj.slotOrder,
                states: subj.slotStates,
                canvasSize: library.canvasSize,
                randomize: false,
                maxCount: max(1, batchConfig.targetCount),
                shapeKey: subj.selectedShapeKey,
                extraSlots: extSlots,
                seed: batchConfig.seed == 0 ? nil : batchConfig.seed
            )
            // Re-wrap through layout framing if a fixed POD frame preset is active.
            if layout.resolvedFixedFrame() == nil && !subj.flipX && abs(subj.scale - 1.0) < 0.001 && abs(subj.offsetX) < 0.5 && abs(subj.offsetY) < 0.5 {
                return rawCombos
            }
            return rawCombos.compactMap { combo in
                var singleSubj = subj
                for i in singleSubj.slotStates.indices {
                    let sid = singleSubj.slotStates[i].slotID
                    if let slot = (variant.slots + extSlots).first(where: { $0.id == sid }) {
                        if let matchedLayer = combo.layers.first(where: { $0.slot == slot.name }) {
                            singleSubj.slotStates[i].selectedAssetID = matchedLayer.asset.id
                        } else if singleSubj.slotStates[i].varyInBatch {
                            singleSubj.slotStates[i].selectedAssetID = nil
                        }
                    }
                }
                return buildSceneCombination(
                    library: library,
                    subjects: [singleSubj],
                    layout: layout,
                    externalSlotsByPath: externalSlotsByPath,
                    subfolderGrouping: batchConfig.subfolderGrouping,
                    filenamePrefix: batchConfig.filenamePrefix
                )
            }
        }

        // Build per-subject, per-slot stratified queues for multi-subject OR stratified sampling.
        struct SlotPool {
            let subjectIndex: Int
            let slot: DynamicSlot
            let stateIndex: Int
            let syncGroup: String?
            let isSyncLeader: Bool
            let options: [ClipartAsset?]
        }

        var pools: [SlotPool] = []
        for (sIdx, subj) in activeSubjects.enumerated() {
            guard let variant = library.variants.first(where: { $0.id == subj.variantID }) ?? library.variants.first else { continue }
            let extSlots = subj.externalFolderPaths.compactMap { externalSlotsByPath[$0] }
            let allSlots = variant.slots + extSlots
            var seenSync = Set<String>()

            for slot in allSlots {
                guard let stIdx = subj.slotStates.firstIndex(where: { $0.slotID == slot.id }) else { continue }
                let st = subj.slotStates[stIdx]
                guard st.isEnabled else { continue }
                if st.varyInBatch {
                    let g = (st.syncGroup?.isEmpty == false) ? st.syncGroup : nil
                    let isLeader = g == nil || seenSync.insert(g!).inserted
                    let baseAssets = DynamicClipartKit.batchPool(for: slot, state: st, shapeKey: subj.selectedShapeKey)
                    var opts: [ClipartAsset?] = baseAssets.map { Optional($0) }
                    if st.includeNoneInBatch { opts.insert(nil, at: 0) }
                    if opts.isEmpty { opts = [nil] }
                    pools.append(SlotPool(subjectIndex: sIdx, slot: slot, stateIndex: stIdx, syncGroup: g, isSyncLeader: isLeader, options: opts))
                } else {
                    let locked = st.selectedAssetID.flatMap { aid in slot.allAssets.first(where: { $0.id == aid }) }
                    pools.append(SlotPool(subjectIndex: sIdx, slot: slot, stateIndex: stIdx, syncGroup: nil, isSyncLeader: true, options: [locked]))
                }
            }
        }

        let target = max(1, batchConfig.targetCount)
        let effectiveSeed = batchConfig.seed == 0 ? UInt64.random(in: 1...UInt64.max) : batchConfig.seed
        var rng = SeededPRNG(seed: effectiveSeed)

        var queues: [[ClipartAsset?]] = pools.map { p in
            var arr = p.options
            if batchConfig.strategy == .stratifiedSample && arr.count > 1 {
                arr.shuffle(using: &rng)
            }
            return arr
        }
        var cursors = [Int](repeating: 0, count: pools.count)

        var results: [ClipartCombination] = []
        var seenSignatures = Set<String>()
        var attempts = 0
        let maxAttempts = target * 24

        while results.count < target && attempts < maxAttempts {
            attempts += 1
            var workingSubjects = activeSubjects
            var leaderCodeBySubjectAndGroup: [String: Int] = [:]
            var usedPrimaryNamesInScene = Set<String>()
            var duplicateRejected = false

            for (pIdx, pool) in pools.enumerated() {
                let sIdx = pool.subjectIndex
                if let g = pool.syncGroup, !pool.isSyncLeader {
                    let key = "\(sIdx)#\(g)"
                    if let targetCode = leaderCodeBySubjectAndGroup[key] {
                        let eligible = DynamicClipartKit.batchPool(for: pool.slot, state: workingSubjects[sIdx].slotStates[pool.stateIndex], shapeKey: workingSubjects[sIdx].selectedShapeKey)
                        workingSubjects[sIdx].slotStates[pool.stateIndex].selectedAssetID =
                            (eligible.first(where: { $0.indexCode == targetCode })
                             ?? pool.slot.allAssets.first(where: { $0.indexCode == targetCode }))?.id
                    }
                    continue
                }

                var q = queues[pIdx]
                let pick: ClipartAsset?
                if q.count <= 1 {
                    pick = q.first ?? nil
                } else {
                    // If `uniqueSubjectsInScene` is ON and this is a catalog/primary varying slot, avoid picking an asset already used in this scene.
                    var chosen: ClipartAsset? = nil
                    let checkUnique = batchConfig.uniqueSubjectsInScene && activeSubjects.count > 1 && (pool.slot.isCatalogBucket || pool.slot.defaultZRank <= 50)
                    for _ in 0..<min(q.count, 16) {
                        if cursors[pIdx] >= q.count {
                            if batchConfig.strategy == .stratifiedSample { q.shuffle(using: &rng) }
                            queues[pIdx] = q
                            cursors[pIdx] = 0
                        }
                        let candidate = q[cursors[pIdx]]
                        cursors[pIdx] += 1
                        if checkUnique, let cand = candidate, usedPrimaryNamesInScene.contains(cand.name.lowercased()) {
                            continue
                        }
                        chosen = candidate
                        break
                    }
                    if checkUnique && chosen == nil && q.contains(where: { $0 != nil }) {
                        duplicateRejected = true
                        break
                    }
                    pick = chosen
                }

                workingSubjects[sIdx].slotStates[pool.stateIndex].selectedAssetID = pick?.id
                if let pick, (pool.slot.isCatalogBucket || pool.slot.defaultZRank <= 50) {
                    usedPrimaryNamesInScene.insert(pick.name.lowercased())
                }
                if let g = pool.syncGroup, pool.isSyncLeader, let code = pick?.indexCode {
                    leaderCodeBySubjectAndGroup["\(sIdx)#\(g)"] = code
                }
            }

            if duplicateRejected { continue }

            // Build signature from all selected asset IDs so we never emit duplicate scenes.
            let sig = workingSubjects.flatMap { s in s.slotStates.map { $0.selectedAssetID ?? "-" } }.joined(separator: "|")
            guard seenSignatures.insert(sig).inserted else { continue }

            if var combo = buildSceneCombination(
                library: library,
                subjects: workingSubjects,
                layout: layout,
                externalSlotsByPath: externalSlotsByPath,
                subfolderGrouping: batchConfig.subfolderGrouping,
                filenamePrefix: batchConfig.filenamePrefix
            ) {
                let idxSuffix = String(format: "%03d", results.count + 1)
                let numberedStem = "\(combo.filenameStem)_\(idxSuffix)"
                combo = ClipartCombination(
                    id: "\(numberedStem)_\(combo.canvasWidth)x\(combo.canvasHeight)",
                    filenameStem: numberedStem,
                    gender: combo.gender,
                    skinCode: combo.skinCode,
                    age: combo.age,
                    eyeName: combo.eyeName,
                    job: combo.job,
                    baseOutfitName: combo.baseOutfitName,
                    outerLayerName: combo.outerLayerName,
                    accessoryName: combo.accessoryName,
                    hatName: combo.hatName,
                    hairName: combo.hairName,
                    layers: combo.layers,
                    warnings: combo.warnings,
                    dynamicMetadata: combo.dynamicMetadata,
                    dynamicSlotOrder: combo.dynamicSlotOrder,
                    dynamicSubfolder: combo.dynamicSubfolder,
                    canvasWidth: combo.canvasWidth,
                    canvasHeight: combo.canvasHeight
                )
                results.append(combo)
            }
        }

        return results
    }

    // MARK: - Reusable Composition Recipes Persistence

    private static var recipesFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Compositor/ClipartRecipes.json")
    }

    static func loadRecipes() -> [ClipartCompositionRecipe] {
        guard let data = try? Data(contentsOf: recipesFileURL),
              let decoded = try? JSONDecoder().decode([ClipartCompositionRecipe].self, from: data) else {
            return defaultRecipes
        }
        return decoded.isEmpty ? defaultRecipes : decoded
    }

    static func saveRecipes(_ recipes: [ClipartCompositionRecipe]) {
        let dir = recipesFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(recipes) {
            try? data.write(to: recipesFileURL, options: .atomic)
        }
    }

    static var defaultRecipes: [ClipartCompositionRecipe] {
        [
            ClipartCompositionRecipe(
                name: "Lineup 4x Preview (Tight)",
                subjectCount: 4,
                subjectVariantNames: [],
                layout: ClipartSceneLayoutSettings(mode: .autoLineup, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 28, marginPercent: 5, framePreset: .autoTight),
                batchConfig: ClipartSceneBatchConfig(strategy: .stratifiedSample, targetCount: 15, seed: 42, uniqueSubjectsInScene: true, subfolderGrouping: .bySubjectCount)
            ),
            ClipartCompositionRecipe(
                name: "POD Tee 4500×5400 (3x Lineup)",
                subjectCount: 3,
                subjectVariantNames: [],
                layout: ClipartSceneLayoutSettings(mode: .autoLineup, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 32, marginPercent: 6, framePreset: .tee4500x5400),
                batchConfig: ClipartSceneBatchConfig(strategy: .stratifiedSample, targetCount: 20, seed: 42, uniqueSubjectsInScene: true, subfolderGrouping: .bySubjectCount)
            ),
            ClipartCompositionRecipe(
                name: "Cat / Pet 5x Grid (2+3)",
                subjectCount: 5,
                subjectVariantNames: [],
                layout: ClipartSceneLayoutSettings(mode: .balancedGrid, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 40, rowSpacingPx: 60, marginPercent: 5, framePreset: .square3000),
                batchConfig: ClipartSceneBatchConfig(strategy: .stratifiedSample, targetCount: 10, seed: 42, uniqueSubjectsInScene: true, subfolderGrouping: .byShape)
            ),
            ClipartCompositionRecipe(
                name: "Fixed-Coord Overlap (Hands / Couple)",
                subjectCount: 1,
                subjectVariantNames: [],
                layout: ClipartSceneLayoutSettings(mode: .fixedOverlap, verticalAlign: .bottomBaseline, scaleMode: .nativeArtistRatio, spacingPx: 0, marginPercent: 0, framePreset: .square2000),
                batchConfig: ClipartSceneBatchConfig(strategy: .exactCartesian, targetCount: 25, seed: 42, uniqueSubjectsInScene: false, subfolderGrouping: .byVariant)
            ),
        ]
    }
}
