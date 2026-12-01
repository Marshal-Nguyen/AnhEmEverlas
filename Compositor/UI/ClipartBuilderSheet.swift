import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// POD › Clipart Variant Studio…: Universal 2-tier Scene & Subject customizer, Visual Thumbnail Picker,
/// Integrated Lark Clipart Catalog (711+ packs), and Anti-Explosion POD Batch Exporter (PNG/TIFF/PDF/JPEG + CMYK/DTG).
struct ClipartBuilderSheet: View {
    let session: EditorSession
    let onLoadLayered: (ClipartCombination, Int) -> Void
    let onClose: () -> Void

    enum Tab: String, CaseIterable {
        case customize = "Customize"
        case batch = "Batch Export"
        case catalog = "Catalog"
        case pipeline = "Pipeline"
    }
    enum PreviewBackdrop: String, CaseIterable {
        case checker = "Checker"
        case white = "White"
        case dark = "Dark"
    }

    enum StudioMode: String, CaseIterable {
        case character = "Character"
        case dynamic = "Dynamic"
    }

    @State private var activeTab: Tab
    @State private var backdrop: PreviewBackdrop = .checker
    @State private var studioMode: StudioMode = .dynamic
    @State private var library: ClipartLibrary?
    @State private var dynamicLibrary: DynamicClipartLibrary?

    // Multi-Subject Scene Composer state (Tầng 1 + Tầng 2)
    @State private var sceneSubjects: [ClipartSceneSubject] = []
    @State private var activeSubjectID: UUID? = nil
    @State private var sceneLayout = ClipartSceneLayoutSettings()
    @State private var sceneBatchConfig = ClipartSceneBatchConfig()
    @State private var externalSlotsByPath: [String: DynamicSlot] = [:]
    @State private var recipes: [ClipartCompositionRecipe] = ClipartSceneKit.loadRecipes()
    @State private var showsCompositionPanel: Bool = true
    @State private var expandedSubjectTransform: Bool = false

    // Slot editing & Visual Thumbnail Picker popovers
    @State private var dynamicSearchText: String = ""
    @State private var expandedTransformSlotID: String? = nil
    @State private var gridPickerSlotID: String? = nil
    @State private var whitelistPickerSlotID: String? = nil
    @State private var showsRefPreviewPopover: Bool = false
    @State private var selectedRefPreviewIndex: Int = 0

    // Lark Catalog state
    @State private var catalogSnapshot: ClipartCatalogSnapshot? = nil
    @State private var isSyncingCatalog: Bool = false
    @State private var activeCatalogEntry: ClipartCatalogEntry? = nil

    @State private var isScanning = false
    @State private var errorMessage: String?

    // Specialized Pixar Character mode selections (100% preserved)
    @State private var genderID: String = ""
    @State private var skinCode: Int = 1
    @State private var ageID: String = ""
    @State private var eyeID: String = ""
    @State private var hairID: String? = nil
    @State private var jobID: String = ""
    @State private var baseOutfitID: String = ""
    @State private var outerLayerID: String? = nil
    @State private var accessoryID: String? = nil
    @State private var hatID: String? = nil

    // Preview render state & Anatomical Auto-Fit
    @State private var previewImage: CGImage?
    @State private var isRenderingPreview = false
    @State private var fitOptions = ClipartFitOptions()

    // Character-mode batch filters
    @State private var batchScope: ClipartBatchScope = .currentJob
    @State private var batchSkins: Set<Int> = []
    @State private var batchAgeIDs: Set<String> = []
    @State private var batchAllEyes = true
    @State private var batchAllBaseOutfits = true
    @State private var batchIncludeNoOuter = true
    @State private var batchIncludeAllOuters = true
    @State private var batchIncludeNoAcc = true
    @State private var batchIncludeAllAcc = true
    @State private var batchIncludeNoHat = true
    @State private var batchIncludeAllHats = true
    @State private var batchMatchUniformHat = true
    @State private var batchRandomize = false
    @State private var batchLimit: Int = 0

    // Batch export output settings (format, color, ICC, TAC, DPI, size, matte, alpha)
    @State private var exportSettings = ClipartBatchExportSettings()
    @State private var isExporting = false
    @State private var exportProgress: (done: Int, total: Int, current: String) = (0, 0, "")
    @State private var exportSummary: String?
    @State private var exportTask: Task<Void, Never>?

    // Google Drive Link, Pack Switcher & Cache controls
    @State private var showsDriveBar = false
    @State private var driveURLInput = ""
    @State private var isFetchingDrive = false
    @State private var driveStatusText = ""
    @State private var driveCacheBytes: Int64 = 0
    @State private var driveStreamAccounts: [ClipartKit.DriveStreamAccount] = []
    @State private var recentPacks: [URL] = []
    @State private var isDropTargeted = false

    // Visual Drive Pipeline Queue (Tab 4)
    @State private var pipelineTasks: [ClipartKit.PipelineTaskItem] = [
        ClipartKit.PipelineTaskItem(name: "Task_01_Police", sourceURL: "", outputDriveURL: "", gender: "Man", job: "Police", dtgMode: "smooth", limit: 25)
    ]
    @State private var isRunningPipeline = false
    @State private var pipelineLog = ""
    @State private var pipelineRunnerTask: Task<Void, Never>?

    init(session: EditorSession, initialTab: Tab = .customize,
         onLoadLayered: @escaping (ClipartCombination, Int) -> Void,
         onClose: @escaping () -> Void) {
        self.session = session
        self._activeTab = State(initialValue: initialTab)
        self.onLoadLayered = onLoadLayered
        self.onClose = onClose
    }

    // MARK: - Computed Helpers

    private var currentGender: ClipartGenderPack? {
        library?.genders.first { $0.id == genderID } ?? library?.genders.first
    }
    private var currentAge: ClipartAgeGroup? {
        currentGender?.ageGroups.first { $0.id == ageID } ?? currentGender?.ageGroups.first
    }
    private var currentJob: ClipartJob? {
        currentGender?.jobs.first { $0.id == jobID } ?? currentGender?.jobs.first
    }
    private var activeCMYKProfile: CMYKProfile? {
        exportSettings.cmykProfile ?? session.proofProfile
    }

    private var activeSubjectIndex: Int? {
        guard !sceneSubjects.isEmpty else { return nil }
        if let aid = activeSubjectID, let idx = sceneSubjects.firstIndex(where: { $0.id == aid }) {
            return idx
        }
        return 0
    }

    private var activeSubject: ClipartSceneSubject? {
        activeSubjectIndex.map { sceneSubjects[$0] }
    }

    private var currentDynamicVariant: DynamicVariantPack? {
        guard let dyn = dynamicLibrary else { return nil }
        if let vid = activeSubject?.variantID, let hit = dyn.variants.first(where: { $0.id == vid }) {
            return hit
        }
        return dyn.variants.first
    }

    private var activeExternalSlots: [DynamicSlot] {
        guard let subj = activeSubject else { return [] }
        return subj.externalFolderPaths.compactMap { externalSlotsByPath[$0] }
    }

    private var activeCanvasSize: Int {
        if studioMode == .character, let lib = library { return lib.canvasSize }
        return dynamicLibrary?.canvasSize ?? library?.canvasSize ?? 2000
    }

    private var activeRootURL: URL? {
        dynamicLibrary?.rootURL ?? library?.rootURL
    }

    private var activeTotalFiles: Int {
        if studioMode == .character, let lib = library { return lib.totalFiles }
        return dynamicLibrary?.totalFiles ?? library?.totalFiles ?? 0
    }

    private var hasLoadedPack: Bool {
        dynamicLibrary != nil || library != nil
    }

    private var orderedDynamicSlots: [DynamicSlot] {
        guard let variant = currentDynamicVariant, let subj = activeSubject else { return [] }
        let allSlots = variant.slots + activeExternalSlots
        let map = Dictionary(uniqueKeysWithValues: allSlots.map { ($0.id, $0) })
        let ordered = subj.slotOrder.compactMap { map[$0] }
        let remaining = allSlots.filter { !subj.slotOrder.contains($0.id) }
        return ordered + remaining
    }

    private var currentCombination: ClipartCombination? {
        if studioMode == .dynamic, let dynLib = dynamicLibrary, !sceneSubjects.isEmpty {
            return ClipartSceneKit.buildSceneCombination(
                library: dynLib,
                subjects: sceneSubjects,
                layout: sceneLayout,
                externalSlotsByPath: externalSlotsByPath,
                subfolderGrouping: sceneBatchConfig.subfolderGrouping,
                filenamePrefix: sceneBatchConfig.filenamePrefix
            )
        }
        guard let gender = currentGender else { return nil }
        let age = currentAge
        let eye = age?.eyes.first { $0.id == eyeID } ?? age?.eyes.first
        let hair = hairID.flatMap { id in gender.hairs.first { $0.id == id } }
        let job = currentJob
        let base = job?.baseOutfits.first { $0.id == baseOutfitID } ?? job?.baseOutfits.first
        let outer = outerLayerID.flatMap { id in job?.outerLayers.first { $0.id == id } }
        let acc = accessoryID.flatMap { id in job?.accessories.first { $0.id == id } }
        let hat = hatID.flatMap { id in job?.hats.first { $0.id == id } }
        return ClipartKit.buildCombination(
            gender: gender, skinCode: skinCode, ageGroup: age, eye: eye,
            hair: hair, job: job, baseOutfit: base, outerLayer: outer,
            accessory: acc, hat: hat, canvasSize: library?.canvasSize ?? 2000, fit: fitOptions
        )
    }

    private var batchFilter: ClipartBatchFilter {
        ClipartBatchFilter(
            scope: batchScope,
            genderID: currentGender?.id ?? "",
            jobID: currentJob?.id ?? "",
            skinCodes: batchSkins,
            ageIDs: batchAgeIDs,
            allEyes: batchAllEyes,
            singleEyeID: eyeID,
            allBaseOutfits: batchAllBaseOutfits,
            singleBaseOutfitID: baseOutfitID,
            includeNoOuter: batchIncludeNoOuter,
            includeAllOuters: batchIncludeAllOuters,
            includeNoAccessory: batchIncludeNoAcc,
            includeAllAccessories: batchIncludeAllAcc,
            includeNoHat: batchIncludeNoHat,
            includeAllHats: batchIncludeAllHats,
            matchUniformHatColor: batchMatchUniformHat,
            hairID: hairID,
            randomize: batchRandomize,
            maxCount: batchLimit,
            fit: fitOptions
        )
    }

    private var sceneBatchEstimate: ClipartSceneBatchEstimate {
        if studioMode == .dynamic, let dynLib = dynamicLibrary, !sceneSubjects.isEmpty {
            return ClipartSceneKit.estimateSceneBatch(
                library: dynLib,
                subjects: sceneSubjects,
                batchConfig: sceneBatchConfig,
                externalSlotsByPath: externalSlotsByPath
            )
        }
        guard let library else {
            return ClipartSceneBatchEstimate(totalSpace: 0, plannedExports: 0, overflowed: false, factors: [], warning: nil)
        }
        let est = ClipartKit.estimateCombinationCount(library: library, filter: batchFilter)
        return ClipartSceneBatchEstimate(totalSpace: est.total, plannedExports: est.capped, overflowed: false, factors: [], warning: nil)
    }

    private struct PreviewKey: Equatable {
        let mode: StudioMode
        let comboID: String?
        let fit: ClipartFitOptions
        let subjects: [ClipartSceneSubject]
        let layout: ClipartSceneLayoutSettings
    }

    // MARK: - Main Body

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            if showsDriveBar { driveLinkBar }
            if activeTab == .pipeline {
                pipelineView
            } else if activeTab == .catalog {
                ClipartCatalogTabView(
                    snapshot: $catalogSnapshot,
                    isSyncing: $isSyncingCatalog,
                    onSync: { syncLarkCatalog() },
                    onOpenLocal: { url, entry in
                        activeCatalogEntry = entry
                        activeTab = .customize
                        ClipartKit.recordRecentFolder(url)
                        recentPacks = ClipartKit.recentFolders()
                        scanFolder(url)
                    },
                    onOpenDriveLink: { link, entry in
                        activeCatalogEntry = entry
                        driveURLInput = link
                        showsDriveBar = true
                        activeTab = .customize
                        fetchFromDriveLink()
                    }
                )
            } else if hasLoadedPack {
                HStack(alignment: .top, spacing: 16) {
                    previewColumn()
                    controlsColumn()
                }
            } else if isScanning {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning clipart folders…").foregroundStyle(.secondary)
                }
                .frame(width: 920, height: 520)
            } else {
                emptyState
            }
            if let errorMessage {
                Text(errorMessage).font(.system(size: 11)).foregroundStyle(.red)
            }
            footerBar
        }
        .padding(18)
        .frame(width: 980)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFolderDrop(providers)
        }
        .roundedControls()
        .onAppear { loadInitialFolder() }
        .onDisappear { exportTask?.cancel(); pipelineRunnerTask?.cancel() }
        .task(id: PreviewKey(
            mode: studioMode,
            comboID: currentCombination?.id,
            fit: fitOptions,
            subjects: studioMode == .dynamic ? sceneSubjects : [],
            layout: studioMode == .dynamic ? sceneLayout : ClipartSceneLayoutSettings()
        )) {
            guard let combo = currentCombination else { previewImage = nil; return }
            isRenderingPreview = true
            let docSize = activeCanvasSize
            let rendered = await Task.detached(priority: .userInitiated) {
                try? ClipartKit.composite(combo, pixelSize: 640, documentSize: docSize)
            }.value
            if !Task.isCancelled {
                previewImage = rendered
                isRenderingPreview = false
            }
        }
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Clipart Variant Studio").font(.title3.bold())
                    if hasLoadedPack {
                        Menu {
                            if !recentPacks.isEmpty {
                                Section("Recent Art Packs") {
                                    ForEach(recentPacks, id: \.self) { url in
                                        Button(url.lastPathComponent) {
                                            activeCatalogEntry = nil
                                            ClipartKit.recordRecentFolder(url)
                                            recentPacks = ClipartKit.recentFolders()
                                            scanFolder(url)
                                        }
                                    }
                                }
                                Divider()
                            }
                            Button("Browse Lark Catalog (711+ Packs)…") { activeTab = .catalog }
                            Button("Choose New Local Folder…") { pickFolder() }
                            Button("Open from Google Drive Stream…") { openDriveStream() }
                            Button("Paste Google Drive Link…") { showsDriveBar = true }
                            Divider()
                            Button("Close Pack (Start Fresh)") { resetCurrentPack() }
                        } label: {
                            HStack(spacing: 3) {
                                Text("Switch Pack").font(.system(size: 11, weight: .medium))
                                Image(systemName: "chevron.down").font(.system(size: 8))
                            }
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(.white.opacity(0.09), in: Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()

                        if dynamicLibrary?.supportsSpecializedCharacterMode == true && library != nil {
                            Picker("Mode", selection: $studioMode) {
                                Text("Character").tag(StudioMode.character)
                                Text("Dynamic").tag(StudioMode.dynamic)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 128)
                        }
                    }
                }
                if let root = activeRootURL {
                    let dimText: String = {
                        if let c = currentCombination, c.canvasWidth > 0, c.canvasHeight > 0 {
                            return "\(c.canvasWidth)×\(c.canvasHeight) px"
                        }
                        return "\(activeCanvasSize)×\(activeCanvasSize) px"
                    }()
                    let modeTag = studioMode == .dynamic
                        ? "\(sceneSubjects.count)x \(sceneLayout.mode.rawValue) · \(currentDynamicVariant?.slots.count ?? 0) slots"
                        : "Smart Character"
                    Text("\(root.lastPathComponent) · \(modeTag) · \(activeTotalFiles) assets · \(dimText)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Menu {
                if driveStreamAccounts.isEmpty {
                    Button("Sign in to Google Drive.app…") { launchGoogleDriveApp() }
                } else {
                    Section("Mounted Google Drive Accounts") {
                        ForEach(driveStreamAccounts) { acct in
                            Button("\(acct.email) (My Drive)") { pickFolder(startingAt: acct.preferredStartURL) }
                            Button("\(acct.email) (All Drives / Shared)") { pickFolder(startingAt: acct.rootURL) }
                        }
                    }
                    Divider()
                    Button("Add / Switch Google Account…") { launchGoogleDriveApp() }
                }
                Button("Refresh Mounted Drives") { driveStreamAccounts = ClipartKit.googleDriveStreamAccounts() }
            } label: {
                Label(driveStreamAccounts.count > 1 ? "Drive (\(driveStreamAccounts.count))" : "Drive",
                      systemImage: driveStreamAccounts.isEmpty ? "icloud.slash" : "icloud")
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .fixedSize()

            Button { showsDriveBar.toggle() } label: {
                Label("Link", systemImage: "link")
            }
            .help("Paste a Google Drive folder URL to fetch clipart into temporary cache")

            if driveCacheBytes > 0 {
                Button { clearDriveCacheNow() } label: {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear \(ByteCountFormatter.string(fromByteCount: driveCacheBytes, countStyle: .file)) of temporary Google Drive cache")
            }
            Button("Folder…") { pickFolder() }
            Picker("", selection: $activeTab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 315)
        }
    }

    private var driveLinkBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "externaldrive.badge.icloud").foregroundStyle(Color.accentColor)
            TextField("Paste Google Drive folder URL (https://drive.google.com/drive/folders/…) or Folder ID", text: $driveURLInput)
                .textFieldStyle(.roundedBorder)
                .disabled(isFetchingDrive)
                .onSubmit { fetchFromDriveLink() }
            if isFetchingDrive {
                ProgressView().controlSize(.small)
                Text(driveStatusText.isEmpty ? "Fetching…" : driveStatusText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 220, alignment: .leading)
            } else {
                Button("Fetch & Open") { fetchFromDriveLink() }
                    .buttonStyle(.borderedProminent)
                    .disabled(driveURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text("Load a Clipart Art Pack (or Browse 711+ Lark Packs)")
                .font(.headline)
            Text("Supports Multi-Subject Lineups (Dogs, Families), Shape-Locked Cats & Dolls, Fixed-Coord Hands, Shared External Hair folders, and Anti-Explosion POD Batch Export.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 560)
            HStack(spacing: 10) {
                Button { activeTab = .catalog } label: {
                    Label("Browse Lark Catalog", systemImage: "books.vertical")
                }
                .buttonStyle(.borderedProminent)
                Button { pickFolder() } label: {
                    Label("Choose Local Folder…", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                Button { openDriveStream() } label: {
                    Label("Google Drive Stream", systemImage: "icloud")
                }
                .buttonStyle(.bordered)
                Button { showsDriveBar = true } label: {
                    Label("Paste Drive Link…", systemImage: "link")
                }
                .buttonStyle(.bordered)
            }
            if !recentPacks.isEmpty {
                HStack(spacing: 6) {
                    Text("Recent:").font(.system(size: 11)).foregroundStyle(.secondary)
                    ForEach(recentPacks.prefix(4), id: \.self) { url in
                        Button(url.lastPathComponent) {
                            ClipartKit.recordRecentFolder(url)
                            scanFolder(url)
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(width: 920, height: 470)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            if isExporting {
                ProgressView(value: Double(exportProgress.done), total: Double(max(1, exportProgress.total)))
                    .frame(width: 190)
                Text("Exporting \(exportProgress.done)/\(exportProgress.total): \(exportProgress.current)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let exportSummary {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(exportSummary).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if let combo = currentCombination {
                Image(systemName: combo.warnings.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(combo.warnings.isEmpty ? .green : .orange)
                Text(combo.warnings.isEmpty
                     ? (studioMode == .dynamic
                        ? "\(sceneSubjects.count) subject(s) · \(combo.layers.count) layers · \(combo.canvasWidth > 0 ? "\(combo.canvasWidth)×\(combo.canvasHeight)" : "\(activeCanvasSize)×\(activeCanvasSize)") px"
                        : "Skin \(String(format: "%03d", combo.skinCode)) synced · \(combo.layers.count) layers · \(fitOptions.autoFit ? "Auto-Fit ON" : "Raw 100%")")
                     : combo.warnings.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isExporting || isRunningPipeline {
                Button("Stop") {
                    exportTask?.cancel(); isExporting = false
                    pipelineRunnerTask?.cancel(); isRunningPipeline = false
                }
            } else {
                Button("Close") { onClose() }.configuredNativeShortcut(.escape)
                if activeTab == .customize {
                    Button(sceneSubjects.count > 1 ? "Load \(sceneSubjects.count) Grouped Subjects into Canvas" : "Load Layered into Canvas") {
                        if let combo = currentCombination {
                            onLoadLayered(combo, activeCanvasSize)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(currentCombination == nil)
                } else if activeTab == .batch {
                    let count = sceneBatchEstimate.plannedExports
                    Button("Export \(count.formatted()) \(exportSettings.format.rawValue) Files…") {
                        startBatchExport()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(count == 0)
                } else if activeTab == .pipeline {
                    Button("Run All \(pipelineTasks.count) Pipeline Tasks") {
                        startPipelineQueue()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pipelineTasks.isEmpty)
                }
            }
        }
    }

    // MARK: - Left Column: Live Preview + Multi-Subject Scene Composer + Composition Settings

    private func previewColumn() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                previewBackdropView
                if let previewImage {
                    Image(decorative: previewImage, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                }
                if isRenderingPreview {
                    ProgressView().controlSize(.small)
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(width: 410, height: 320)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.12), lineWidth: 1))

            HStack(spacing: 6) {
                Picker("Backdrop", selection: $backdrop) {
                    ForEach(PreviewBackdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 175)

                if let previews = dynamicLibrary?.referencePreviews, !previews.isEmpty {
                    Button {
                        showsRefPreviewPopover.toggle()
                    } label: {
                        Label("Ref Preview", systemImage: "photo.on.rectangle")
                    }
                    .controlSize(.small)
                    .popover(isPresented: $showsRefPreviewPopover) {
                        refPreviewPopover(previews)
                    }
                }
                Spacer()
                Button { randomizeCurrent() } label: {
                    Label("Random", systemImage: "shuffle")
                }
                .controlSize(.small)
                .help("Randomize active subject (or all subjects in scene)")
            }

            if studioMode == .dynamic, dynamicLibrary != nil {
                sceneSubjectStrip
                if showsCompositionPanel {
                    ClipartCompositionSettingsView(
                        layout: $sceneLayout,
                        subjectCount: sceneSubjects.count,
                        recipes: recipes,
                        onApplyRecipe: { applyRecipe($0) },
                        onSaveRecipe: { saveCurrentRecipe(named: $0) }
                    )
                }
            } else if let combo = currentCombination {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Z-Order Stack (Bottom → Top)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(Array(combo.layers.enumerated()), id: \.offset) { idx, entry in
                                Text("\(idx + 1). \(entry.slot): \(entry.asset.name)")
                                    .font(.system(size: 10))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 410, alignment: .leading)
    }

    private func refPreviewPopover(_ previews: [URL]) -> some View {
        let safeIdx = min(selectedRefPreviewIndex, max(0, previews.count - 1))
        let url = previews[safeIdx]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Artist Reference Preview").font(.system(size: 12, weight: .semibold))
                Spacer()
                if previews.count > 1 {
                    Picker("Ref", selection: $selectedRefPreviewIndex) {
                        ForEach(Array(previews.enumerated()), id: \.offset) { i, u in
                            Text(u.lastPathComponent).tag(i)
                        }
                    }
                    .labelsHidden().controlSize(.small).frame(width: 140)
                }
            }
            if let ns = NSImage(contentsOf: url) {
                Image(nsImage: ns)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 420, maxHeight: 340)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
    }

    /// Scene Subject Strip: add 1..8 subjects, pick which subject is being customized, flip, reorder, or adjust per-subject Scale/X/Y.
    private var sceneSubjectStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Subjects (\(sceneSubjects.count)/8)")
                    .font(.system(size: 11, weight: .semibold))
                Button { addSceneSubject() } label: {
                    Label("Add", systemImage: "plus")
                }
                .controlSize(.mini)
                .disabled(sceneSubjects.count >= 8)

                if let idx = activeSubjectIndex {
                    Button { duplicateSubject(at: idx) } label: {
                        Image(systemName: "plus.square.on.square")
                    }
                    .controlSize(.mini)
                    .disabled(sceneSubjects.count >= 8)
                    .help("Duplicate selected subject")

                    Button {
                        sceneSubjects[idx].flipX.toggle()
                    } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .foregroundStyle(sceneSubjects[idx].flipX ? Color.accentColor : .primary)
                    }
                    .controlSize(.mini)
                    .help("Flip selected subject horizontally")

                    if sceneSubjects.count > 1 {
                        Button { moveSubject(at: idx, delta: -1) } label: {
                            Image(systemName: "chevron.left")
                        }
                        .controlSize(.mini).disabled(idx == 0)
                        Button { moveSubject(at: idx, delta: 1) } label: {
                            Image(systemName: "chevron.right")
                        }
                        .controlSize(.mini).disabled(idx >= sceneSubjects.count - 1)
                        Button { removeSubject(at: idx) } label: {
                            Image(systemName: "trash").foregroundStyle(.red.opacity(0.85))
                        }
                        .controlSize(.mini)
                    }
                }

                Spacer()

                Button { expandedSubjectTransform.toggle() } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(expandedSubjectTransform ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .help("Fine-tune active subject Scale / X / Y")

                Button { showsCompositionPanel.toggle() } label: {
                    Image(systemName: showsCompositionPanel ? "rectangle.3.group.fill" : "rectangle.3.group")
                        .foregroundStyle(showsCompositionPanel ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .help("Show or hide Composition & Output Frame settings")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(sceneSubjects.enumerated()), id: \.element.id) { idx, subj in
                        let selected = subj.id == activeSubject?.id
                        Button {
                            activeSubjectID = subj.id
                            expandedTransformSlotID = nil
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(idx + 1) \(subj.label)")
                                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                if subj.flipX {
                                    Image(systemName: "arrow.left.and.right")
                                        .font(.system(size: 8))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(selected ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.07), in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if expandedSubjectTransform, let idx = activeSubjectIndex {
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Subj Scale").foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                        Slider(value: $sceneSubjects[idx].scale, in: 0.4...1.8, step: 0.02)
                        Text("\(Int((sceneSubjects[idx].scale * 100).rounded()))%").monospacedDigit().frame(width: 36, alignment: .trailing)
                    }
                    HStack(spacing: 6) {
                        Text("Subj X / Y").foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                        Slider(value: $sceneSubjects[idx].offsetX, in: -400...400, step: 4)
                        Slider(value: $sceneSubjects[idx].offsetY, in: -400...400, step: 4)
                        Button("0") {
                            sceneSubjects[idx].scale = 1.0
                            sceneSubjects[idx].offsetX = 0
                            sceneSubjects[idx].offsetY = 0
                        }
                        .controlSize(.mini)
                    }
                }
                .font(.system(size: 10))
                .padding(.top, 2)
            }
        }
        .padding(8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private var previewBackdropView: some View {
        switch backdrop {
        case .checker:
            Color(white: 0.25)
                .overlay {
                    Canvas { ctx, size in
                        let tile: CGFloat = 14
                        let light = Color(white: 0.34)
                        for y in stride(from: 0, to: size.height, by: tile) {
                            for x in stride(from: 0, to: size.width, by: tile) {
                                if (Int(x / tile) + Int(y / tile)) % 2 == 0 {
                                    ctx.fill(Path(CGRect(x: x, y: y, width: tile, height: tile)), with: .color(light))
                                }
                            }
                        }
                    }
                }
        case .white:
            Color(red: 0.96, green: 0.97, blue: 0.98)
        case .dark:
            Color(red: 0.04, green: 0.05, blue: 0.07)
        }
    }

    // MARK: - Right Column: Customize & Anti-Explosion Batch Export

    @ViewBuilder private func controlsColumn() -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if activeTab == .customize {
                    if studioMode == .dynamic, let dynLib = dynamicLibrary {
                        dynamicCustomizeControls(dynLib)
                    } else if let lib = library {
                        customizeControls(lib)
                    }
                } else {
                    if studioMode == .dynamic, let dynLib = dynamicLibrary {
                        dynamicBatchControls(dynLib)
                    } else if let lib = library {
                        batchControls(lib)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 6)
        }
        .frame(width: 516, height: 530)
    }

    // MARK: - Dynamic Customize Controls (Shape-Lock, Thumbnail Grid, External Hair Mount)

    @ViewBuilder private func dynamicCustomizeControls(_ dynLib: DynamicClipartLibrary) -> some View {
        if let sIdx = activeSubjectIndex {
            VStack(alignment: .leading, spacing: 9) {
                if let entry = activeCatalogEntry, (!entry.detail.isEmpty || !entry.externalHints.isEmpty) {
                    catalogHintBanner(entry, subjectIndex: sIdx)
                }

                if dynLib.variants.count > 1 {
                    HStack(spacing: 8) {
                        Text(sceneSubjects.count > 1 ? "#\(sIdx + 1) Role" : "Edition")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .leading)
                        Picker("Variant", selection: Binding(
                            get: { sceneSubjects[sIdx].variantID },
                            set: { newVID in switchSubjectVariant(at: sIdx, to: newVID) }
                        )) {
                            ForEach(dynLib.variants) { v in
                                Text("\(v.name) (\(v.slots.count) slots · \(v.totalFiles) files)").tag(v.id)
                            }
                        }
                        .labelsHidden()
                    }
                }

                // Shape / Body-Type Lock Bar (e.g. GEMSTONE CAT, CHUNKY CAT 3D, DOLL)
                if let variant = currentDynamicVariant, !variant.shapeOptions.isEmpty {
                    HStack(spacing: 6) {
                        Label("Shape", systemImage: "lock.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 56, alignment: .leading)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(variant.shapeOptions) { opt in
                                    let active = sceneSubjects[sIdx].selectedShapeKey == opt.id
                                    Button(opt.displayName) {
                                        sceneSubjects[sIdx].selectedShapeKey = opt.id
                                        DynamicClipartKit.applyShapeLock(
                                            shapeKey: opt.id,
                                            in: variant,
                                            states: &sceneSubjects[sIdx].slotStates
                                        )
                                        persistPrimaryPreset()
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(active ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.08), in: Capsule())
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
                    TextField("Filter slots or item names…", text: $dynamicSearchText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                    if !dynamicSearchText.isEmpty {
                        Button { dynamicSearchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button { attachExternalFolder(toSubjectAt: sIdx) } label: {
                        Label("+ Ext Folder", systemImage: "folder.badge.plus")
                    }
                    .controlSize(.small)
                    .help("Mount an external Hair or Accessory folder onto this subject")

                    Button("Reset") { resetDynamicLayout() }
                        .controlSize(.small)
                }

                let query = dynamicSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let slots = orderedDynamicSlots
                ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                    let matchesQuery = query.isEmpty
                        || slot.name.lowercased().contains(query)
                        || slot.allAssets.contains(where: { $0.name.lowercased().contains(query) })
                    if matchesQuery {
                        dynamicSlotCard(subjectIndex: sIdx, slot: slot, index: index, total: slots.count, query: query)
                    }
                }
            }
            .font(.system(size: 12))
        }
    }

    private func catalogHintBanner(_ entry: ClipartCatalogEntry, subjectIndex: Int) -> some View {
        let hints = ClipartCatalogKit.resolveExternalHints(for: entry)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle.fill").foregroundStyle(.orange).font(.system(size: 11))
                Text("Lark Artist Notes — \(entry.title)")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Button { activeCatalogEntry = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            if !hints.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                        if let localURL = hint.localURL {
                            Button {
                                mountExternalFolderURL(localURL, toSubjectAt: subjectIndex)
                            } label: {
                                Label("Attach \(hint.label)", systemImage: "folder.badge.plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        } else if let driveURL = hint.driveURL {
                            Button {
                                fetchAndAttachExternalDrive(driveURL, toSubjectAt: subjectIndex)
                            } label: {
                                Label("Fetch External Hair", systemImage: "icloud.and.arrow.down")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private func dynamicSlotCard(subjectIndex sIdx: Int, slot: DynamicSlot, index: Int, total: Int, query: String) -> some View {
        if let stIndex = sceneSubjects[sIdx].slotStates.firstIndex(where: { $0.slotID == slot.id }) {
            let st = sceneSubjects[sIdx].slotStates[stIndex]
            let shapeKey = sceneSubjects[sIdx].selectedShapeKey
            let eligibleGroups = slot.groupsMatching(shapeKey: shapeKey)
            let isExpanded = expandedTransformSlotID == slot.id
            let hasCustomTransform = abs(st.scale - 1.0) > 0.005 || abs(st.offsetX) > 0.5 || abs(st.offsetY) > 0.5

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        sceneSubjects[sIdx].slotStates[stIndex].isEnabled.toggle()
                        persistPrimaryPreset()
                    } label: {
                        Image(systemName: st.isEnabled ? "eye.fill" : "eye.slash")
                            .foregroundStyle(st.isEnabled ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)

                    Text("\(index + 1). \(slot.name)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(st.isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    Text("(\(eligibleGroups.reduce(0) { $0 + $1.assets.count }))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)

                    if slot.isSharedSibling {
                        badgePill("Shared", color: .blue)
                    }
                    if slot.isExternal {
                        badgePill("External", color: .orange)
                    }
                    if slot.isShapeLocked {
                        badgePill("Shape Lock", color: .purple)
                    }

                    Spacer()

                    if slot.hasNumericIndices {
                        Menu {
                            Button("Independent (Off)") {
                                sceneSubjects[sIdx].slotStates[stIndex].syncGroup = nil
                                persistPrimaryPreset()
                            }
                            Divider()
                            ForEach(["A", "B", "C"], id: \.self) { grp in
                                Button("Sync Group \(grp) (match index 001…)") {
                                    sceneSubjects[sIdx].slotStates[stIndex].syncGroup = grp
                                    if let variant = currentDynamicVariant {
                                        DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &sceneSubjects[sIdx].slotStates)
                                    }
                                    persistPrimaryPreset()
                                }
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: st.syncGroup != nil ? "link" : "link.badge.plus")
                                if let g = st.syncGroup { Text(g).font(.system(size: 9, weight: .bold)) }
                            }
                            .font(.system(size: 10))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(st.syncGroup != nil ? Color.accentColor.opacity(0.22) : .white.opacity(0.07), in: Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }

                    // Visual Thumbnail Grid Picker button
                    Button {
                        gridPickerSlotID = (gridPickerSlotID == slot.id) ? nil : slot.id
                    } label: {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 11))
                            .foregroundStyle(gridPickerSlotID == slot.id ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Open Visual Thumbnail Grid Picker for \(slot.name)")
                    .popover(isPresented: Binding(
                        get: { gridPickerSlotID == slot.id },
                        set: { if !$0 && gridPickerSlotID == slot.id { gridPickerSlotID = nil } }
                    )) {
                        ClipartThumbnailPickerPopover(
                            slot: slot,
                            shapeKey: shapeKey,
                            multiSelectMode: false,
                            selectedGroupID: $sceneSubjects[sIdx].slotStates[stIndex].selectedGroupID,
                            selectedAssetID: $sceneSubjects[sIdx].slotStates[stIndex].selectedAssetID,
                            whitelistedAssetIDs: $sceneSubjects[sIdx].slotStates[stIndex].whitelistedAssetIDs,
                            onCommit: {
                                if let variant = currentDynamicVariant {
                                    DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &sceneSubjects[sIdx].slotStates)
                                }
                                persistPrimaryPreset()
                            }
                        )
                    }

                    Button {
                        expandedTransformSlotID = isExpanded ? nil : slot.id
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11))
                            .foregroundStyle((isExpanded || hasCustomTransform) ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 2) {
                        Button { moveDynamicSlot(at: index, delta: -1) } label: {
                            Image(systemName: "chevron.up").font(.system(size: 9))
                        }
                        .buttonStyle(.plain).disabled(index == 0)
                        Button { moveDynamicSlot(at: index, delta: 1) } label: {
                            Image(systemName: "chevron.down").font(.system(size: 9))
                        }
                        .buttonStyle(.plain).disabled(index >= total - 1)
                    }
                }

                if st.isEnabled {
                    HStack(spacing: 6) {
                        if eligibleGroups.count > 1 {
                            Picker("Group", selection: Binding(
                                get: { sceneSubjects[sIdx].slotStates[stIndex].selectedGroupID },
                                set: { newGID in
                                    sceneSubjects[sIdx].slotStates[stIndex].selectedGroupID = newGID
                                    if let grp = eligibleGroups.first(where: { $0.id == newGID }),
                                       sceneSubjects[sIdx].slotStates[stIndex].selectedAssetID != nil {
                                        sceneSubjects[sIdx].slotStates[stIndex].selectedAssetID = grp.assets.first?.id
                                    }
                                    persistPrimaryPreset()
                                }
                            )) {
                                ForEach(eligibleGroups) { grp in
                                    Text("\(grp.name) (\(grp.assets.count))").tag(grp.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: slot.isCatalogBucket ? 105 : 145)
                        }

                        let activeGroupAssets = eligibleGroups.count > 1
                            ? (eligibleGroups.first(where: { $0.id == st.selectedGroupID })?.assets ?? eligibleGroups.first?.assets ?? slot.allAssets)
                            : (eligibleGroups.first?.assets ?? slot.allAssets)
                        let filteredAssets = query.isEmpty || slot.name.lowercased().contains(query)
                            ? activeGroupAssets
                            : activeGroupAssets.filter { $0.name.lowercased().contains(query) }
                        let displayAssets = filteredAssets.isEmpty ? activeGroupAssets : filteredAssets

                        Picker("Asset", selection: Binding(
                            get: { sceneSubjects[sIdx].slotStates[stIndex].selectedAssetID },
                            set: { newAssetID in
                                sceneSubjects[sIdx].slotStates[stIndex].selectedAssetID = newAssetID
                                if let variant = currentDynamicVariant {
                                    DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &sceneSubjects[sIdx].slotStates)
                                }
                                persistPrimaryPreset()
                            }
                        )) {
                            Text("None").tag(Optional<String>.none)
                            ForEach(displayAssets) { asset in
                                Text(asset.name).tag(Optional(asset.id))
                            }
                        }
                        .labelsHidden()
                    }
                }

                if isExpanded {
                    VStack(spacing: 5) {
                        HStack(spacing: 8) {
                            Text("Scale").foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                            Slider(value: Binding(
                                get: { sceneSubjects[sIdx].slotStates[stIndex].scale },
                                set: { sceneSubjects[sIdx].slotStates[stIndex].scale = $0; persistPrimaryPreset() }
                            ), in: 0.25...2.0, step: 0.01)
                            Text("\(Int((st.scale * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        HStack(spacing: 8) {
                            Text("Offset X").foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                            Slider(value: Binding(
                                get: { sceneSubjects[sIdx].slotStates[stIndex].offsetX },
                                set: { sceneSubjects[sIdx].slotStates[stIndex].offsetX = $0; persistPrimaryPreset() }
                            ), in: -600...600, step: 2)
                            Text("\(Int(st.offsetX.rounded()))").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        HStack(spacing: 8) {
                            Text("Offset Y").foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                            Slider(value: Binding(
                                get: { sceneSubjects[sIdx].slotStates[stIndex].offsetY },
                                set: { sceneSubjects[sIdx].slotStates[stIndex].offsetY = $0; persistPrimaryPreset() }
                            ), in: -600...600, step: 2)
                            Text("\(Int(st.offsetY.rounded()))").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        if hasCustomTransform {
                            HStack {
                                Spacer()
                                Button("Reset Slot Transform") {
                                    sceneSubjects[sIdx].slotStates[stIndex].scale = 1.0
                                    sceneSubjects[sIdx].slotStates[stIndex].offsetX = 0
                                    sceneSubjects[sIdx].slotStates[stIndex].offsetY = 0
                                    persistPrimaryPreset()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .font(.system(size: 11))
                    .padding(.top, 4)
                }
            }
            .padding(8)
            .background(.white.opacity(st.isEnabled ? 0.055 : 0.025), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
    }

    // MARK: - Dynamic Anti-Explosion Batch Export Controls

    @ViewBuilder private func dynamicBatchControls(_ dynLib: DynamicClipartLibrary) -> some View {
        let est = sceneBatchEstimate
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("1. Anti-Explosion Batch & Scene Rules").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("Will export \(est.plannedExports.formatted()) of \(est.overflowed ? "10M+" : est.totalSpace.formatted())")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(est.warning != nil ? .orange : Color.accentColor)
                }

                // Strategy & Exact Target Count + Reproducible Seed
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("Strategy").foregroundStyle(.secondary)
                        Picker("Strategy", selection: $sceneBatchConfig.strategy) {
                            ForEach(ClipartBatchStrategy.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                    }
                    GridRow {
                        Text("Exact Qty").foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach([10, 25, 50, 100, 250], id: \.self) { n in
                                Button("\(n)") { sceneBatchConfig.targetCount = n }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .tint(sceneBatchConfig.targetCount == n ? .accentColor : nil)
                            }
                            TextField("Qty", value: $sceneBatchConfig.targetCount, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 58)
                            Text("Seed").foregroundStyle(.secondary)
                            TextField("42", value: $sceneBatchConfig.seed, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 52)
                        }
                    }
                    GridRow {
                        Text("Subfolders").foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Picker("Subfolders", selection: $sceneBatchConfig.subfolderGrouping) {
                                ForEach(ClipartSubfolderGrouping.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .labelsHidden().controlSize(.small).frame(width: 175)
                            TextField("Filename prefix (optional)", text: $sceneBatchConfig.filenamePrefix)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        }
                    }
                }

                if sceneSubjects.count > 1 {
                    Toggle("No duplicate items across Subjects #1–#\(sceneSubjects.count) in the same image (Unique per Scene)",
                           isOn: $sceneBatchConfig.uniqueSubjectsInScene)
                        .font(.system(size: 11))
                }

                // Transparent Multiplication Breakdown
                if !est.factors.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(est.factors.enumerated()), id: \.element.id) { idx, f in
                                if idx > 0 {
                                    Text("×").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 3) {
                                    Text(f.label)
                                    Text("(\(f.choices))").bold()
                                    if f.isWhitelisted {
                                        Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.yellow)
                                    }
                                }
                                .font(.system(size: 10))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background((f.isLocked ? Color.white.opacity(0.05) : Color.accentColor.opacity(0.18)), in: Capsule())
                            }
                        }
                    }
                }

                if let warning = est.warning {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(warning).font(.system(size: 10)).foregroundStyle(.orange)
                    }
                    .padding(6)
                    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                }
            }

            // Per-slot Lock/Vary & Visual Whitelist Editor for Active Subject
            if let sIdx = activeSubjectIndex {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(sceneSubjects.count > 1
                             ? "Vary & Whitelist Rules — Subject #\(sIdx + 1) (\(sceneSubjects[sIdx].label))"
                             : "Vary & Whitelist Rules per Slot")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Vary Primary Only") {
                            for i in sceneSubjects[sIdx].slotStates.indices {
                                let sid = sceneSubjects[sIdx].slotStates[i].slotID
                                let slot = orderedDynamicSlots.first(where: { $0.id == sid })
                                sceneSubjects[sIdx].slotStates[i].varyInBatch = (slot?.isCatalogBucket == true || (slot?.defaultZRank ?? 99) <= 50)
                            }
                        }
                        .controlSize(.mini)
                        Button("Lock All") {
                            for i in sceneSubjects[sIdx].slotStates.indices {
                                sceneSubjects[sIdx].slotStates[i].varyInBatch = false
                            }
                        }
                        .controlSize(.mini)
                    }

                    ForEach(orderedDynamicSlots) { slot in
                        if let stIdx = sceneSubjects[sIdx].slotStates.firstIndex(where: { $0.slotID == slot.id }) {
                            let st = sceneSubjects[sIdx].slotStates[stIdx]
                            let shapeKey = sceneSubjects[sIdx].selectedShapeKey
                            let poolCount = DynamicClipartKit.batchPool(for: slot, state: st, shapeKey: shapeKey).count
                            HStack(spacing: 6) {
                                Toggle("", isOn: $sceneSubjects[sIdx].slotStates[stIdx].isEnabled)
                                    .labelsHidden().controlSize(.mini)

                                Text(slot.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(st.isEnabled ? .primary : .secondary)
                                    .lineLimit(1)

                                if let g = st.syncGroup {
                                    badgePill("Link \(g)", color: .accentColor)
                                }
                                Spacer()

                                if st.isEnabled {
                                    Picker("", selection: $sceneSubjects[sIdx].slotStates[stIdx].varyInBatch) {
                                        Text("Lock").tag(false)
                                        Text("Vary (\(poolCount))").tag(true)
                                    }
                                    .pickerStyle(.segmented)
                                    .labelsHidden()
                                    .controlSize(.small)
                                    .frame(width: 128)

                                    Button {
                                        whitelistPickerSlotID = (whitelistPickerSlotID == slot.id) ? nil : slot.id
                                    } label: {
                                        let wlCount = st.whitelistedAssetIDs.count
                                        Label(wlCount > 0 ? "Picked (\(wlCount))" : "Whitelist", systemImage: "checklist")
                                            .font(.system(size: 10))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .tint(st.whitelistedAssetIDs.isEmpty ? nil : .accentColor)
                                    .disabled(!st.varyInBatch)
                                    .popover(isPresented: Binding(
                                        get: { whitelistPickerSlotID == slot.id },
                                        set: { if !$0 && whitelistPickerSlotID == slot.id { whitelistPickerSlotID = nil } }
                                    )) {
                                        ClipartThumbnailPickerPopover(
                                            slot: slot,
                                            shapeKey: shapeKey,
                                            multiSelectMode: true,
                                            selectedGroupID: $sceneSubjects[sIdx].slotStates[stIdx].selectedGroupID,
                                            selectedAssetID: $sceneSubjects[sIdx].slotStates[stIdx].selectedAssetID,
                                            whitelistedAssetIDs: $sceneSubjects[sIdx].slotStates[stIdx].whitelistedAssetIDs,
                                            onCommit: { persistPrimaryPreset() }
                                        )
                                    }

                                    Toggle("+None", isOn: $sceneSubjects[sIdx].slotStates[stIdx].includeNoneInBatch)
                                        .controlSize(.mini)
                                        .disabled(!st.varyInBatch)
                                        .frame(width: 54, alignment: .leading)
                                } else {
                                    Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }

            Divider()
            podExportSettingsSection(
                canvasSize: dynLib.canvasSize,
                estTotal: est.totalSpace,
                estCapped: est.plannedExports,
                estOverflowed: est.overflowed,
                showLegacyQuantityRow: false
            )
        }
        .font(.system(size: 12))
    }

    // MARK: - Character Mode Controls (100% Preserved)

    @ViewBuilder private func customizeControls(_ lib: ClipartLibrary) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
            if lib.genders.count > 1 {
                GridRow {
                    Text("Gender").foregroundStyle(.secondary)
                    Picker("Gender", selection: $genderID) {
                        ForEach(lib.genders) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .onChange(of: genderID) { syncSelectionsForCurrentGender() }
                }
            }

            if let gender = currentGender {
                GridRow {
                    Text("Skin Tone").foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(gender.skinCodes, id: \.self) { code in
                            Button(String(format: "%03d", code)) { skinCode = code }
                                .buttonStyle(.bordered)
                                .tint(skinCode == code ? .accentColor : nil)
                        }
                        Text("(Locks Body+Face+Hand)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                if !gender.ageGroups.isEmpty {
                    GridRow {
                        Text("Age / Face").foregroundStyle(.secondary)
                        Picker("Age", selection: $ageID) {
                            ForEach(gender.ageGroups) { Text($0.name).tag($0.id) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        .onChange(of: ageID) {
                            if let firstEye = currentAge?.eyes.first { eyeID = firstEye.id }
                        }
                    }
                }

                if let age = currentAge, !age.eyes.isEmpty {
                    GridRow {
                        Text("Eyes").foregroundStyle(.secondary)
                        Picker("Eyes", selection: $eyeID) {
                            ForEach(age.eyes) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden()
                    }
                }

                if !gender.hairs.isEmpty {
                    GridRow {
                        Text("Hair").foregroundStyle(.secondary)
                        Picker("Hair", selection: $hairID) {
                            Text("None").tag(Optional<String>.none)
                            ForEach(gender.hairs) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden()
                    }
                }

                GridRow {
                    Text("Job / Outfit").foregroundStyle(.secondary)
                    Picker("Job", selection: $jobID) {
                        ForEach(gender.jobs) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .onChange(of: jobID) { syncSelectionsForCurrentJob() }
                }

                if let job = currentJob {
                    if !job.baseOutfits.isEmpty {
                        GridRow {
                            Text(job.borrowsBaseOutfits ? "Base Shirt*" : "Base Outfit").foregroundStyle(.secondary)
                            Picker("Base", selection: $baseOutfitID) {
                                ForEach(job.baseOutfits) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden()
                        }
                    }
                    if !job.outerLayers.isEmpty {
                        GridRow {
                            Text("Outer Layer").foregroundStyle(.secondary)
                            Picker("Outer", selection: $outerLayerID) {
                                Text("None").tag(Optional<String>.none)
                                ForEach(job.outerLayers) { Text($0.name).tag(Optional($0.id)) }
                            }
                            .labelsHidden()
                        }
                    }
                    if !job.accessories.isEmpty {
                        GridRow {
                            Text("Accessory").foregroundStyle(.secondary)
                            Picker("Accessory", selection: $accessoryID) {
                                Text("None").tag(Optional<String>.none)
                                ForEach(job.accessories) { Text($0.name).tag(Optional($0.id)) }
                            }
                            .labelsHidden()
                        }
                    }
                    if !job.hats.isEmpty {
                        GridRow {
                            Text("Hat / Helmet").foregroundStyle(.secondary)
                            Picker("Hat", selection: $hatID) {
                                Text("None").tag(Optional<String>.none)
                                ForEach(job.hats) { Text($0.name).tag(Optional($0.id)) }
                            }
                            .labelsHidden()
                        }
                    }
                }
            }
        }
        .font(.system(size: 12))

        Divider()
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Anatomical Auto-Fit (Head ↔ Hat & Torso)", isOn: $fitOptions.autoFit)
                Spacer()
                if abs(fitOptions.hatScaleMultiplier - 1.0) > 0.005 || abs(fitOptions.hatOffsetY) > 0.5 {
                    Button("Reset") {
                        fitOptions.hatScaleMultiplier = 1.0
                        fitOptions.hatOffsetY = 0.0
                    }
                    .controlSize(.small)
                }
            }
            Toggle("Scrub stray dust pixels above torso", isOn: $fitOptions.cleanStrayPixels)
            if hatID != nil {
                HStack(spacing: 8) {
                    Text("Hat Scale").foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    Slider(value: $fitOptions.hatScaleMultiplier, in: 0.80...1.20, step: 0.01)
                    Text("\(Int((fitOptions.hatScaleMultiplier * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    Text("Hat Y").foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    Slider(value: $fitOptions.hatOffsetY, in: -80...80, step: 2)
                    Text("\(Int(fitOptions.hatOffsetY.rounded())) px").monospacedDigit().frame(width: 46, alignment: .trailing)
                }
            }
        }
        .font(.system(size: 12))
    }

    @ViewBuilder private func batchControls(_ lib: ClipartLibrary) -> some View {
        let est = sceneBatchEstimate
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("1. Combination Scope").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(est.plannedExports.formatted()) of \(est.totalSpace.formatted())")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(est.plannedExports > 1000 ? .orange : Color.accentColor)
                }
                Picker("Scope", selection: $batchScope) {
                    ForEach(ClipartBatchScope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()

                if batchScope != .allLibrary, let gender = currentGender {
                    HStack(spacing: 8) {
                        if lib.genders.count > 1 {
                            Picker("Gender", selection: $genderID) {
                                ForEach(lib.genders) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden().frame(width: 110)
                            .onChange(of: genderID) { syncSelectionsForCurrentGender() }
                        }
                        if batchScope == .currentJob {
                            Picker("Job", selection: $jobID) {
                                ForEach(gender.jobs) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden()
                            .onChange(of: jobID) { syncSelectionsForCurrentJob() }
                        }
                    }
                }
            }

            if let gender = currentGender {
                HStack(spacing: 6) {
                    Text("Skins:").foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                    ForEach(gender.skinCodes, id: \.self) { code in
                        let on = batchSkins.contains(code)
                        Button(String(format: "%03d", code)) {
                            if on { if batchSkins.count > 1 { batchSkins.remove(code) } }
                            else { batchSkins.insert(code) }
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : nil)
                    }
                }
                HStack(spacing: 12) {
                    Toggle("All eyes", isOn: $batchAllEyes)
                    if batchScope == .currentJob { Toggle("All base outfits", isOn: $batchAllBaseOutfits) }
                    Toggle("Match uniform ↔ hat", isOn: $batchMatchUniformHat)
                }
                HStack(spacing: 12) {
                    Toggle("No outer", isOn: $batchIncludeNoOuter)
                    Toggle("Outers", isOn: $batchIncludeAllOuters)
                    Toggle("No hat", isOn: $batchIncludeNoHat)
                    Toggle("Hats", isOn: $batchIncludeAllHats)
                }
                HStack(spacing: 12) {
                    Toggle("No acc.", isOn: $batchIncludeNoAcc)
                    Toggle("Accessories", isOn: $batchIncludeAllAcc)
                    Toggle("Auto-Fit", isOn: $fitOptions.autoFit)
                }
            }
            Divider()
            podExportSettingsSection(canvasSize: lib.canvasSize, estTotal: est.totalSpace, estCapped: est.plannedExports, estOverflowed: false, showLegacyQuantityRow: true)
        }
        .font(.system(size: 12))
    }

    @ViewBuilder private func podExportSettingsSection(
        canvasSize: Int,
        estTotal: Int,
        estCapped: Int,
        estOverflowed: Bool,
        showLegacyQuantityRow: Bool
    ) -> some View {
        Text("2. File Type, Color & Print Settings").font(.system(size: 12, weight: .semibold))
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Format").foregroundStyle(.secondary)
                Picker("Format", selection: $exportSettings.format) {
                    ForEach(ClipartExportFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                .onChange(of: exportSettings.format) { _, fmt in
                    if !fmt.supportsCMYK { exportSettings.colorMode = .srgb }
                }
            }

            if exportSettings.format.supportsCMYK {
                GridRow {
                    Text("Color").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Picker("Color", selection: $exportSettings.colorMode) {
                            ForEach(ClipartColorMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 175)

                        if exportSettings.colorMode == .cmyk {
                            Menu(activeCMYKProfile.map { PODPrint.shortProfileName($0.name) } ?? "Choose ICC") {
                                let current = activeCMYKProfile
                                ForEach(CMYK.installed()) { item in
                                    Toggle(item.name, isOn: Binding(
                                        get: { current?.name == item.name },
                                        set: { if $0 { exportSettings.cmykProfile = item; session.proofProfile = item } }))
                                }
                                Divider()
                                Button("Load Profile…") { loadICCProfile() }
                            }
                            .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                        }
                    }
                }
            }

            if exportSettings.format.supportsCMYK && exportSettings.colorMode == .cmyk {
                GridRow {
                    Text("CMYK Ink").foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Menu(exportSettings.podCMYK.tacLimit.map { "TAC ≤ \($0)%" } ?? "TAC: Profile") {
                            Toggle("Profile Default", isOn: Binding(
                                get: { exportSettings.podCMYK.tacLimit == nil },
                                set: { if $0 { exportSettings.podCMYK.tacLimit = nil } }))
                            Divider()
                            ForEach(PODPrint.tacLimitPresets, id: \.self) { lim in
                                Toggle("Cap at \(lim)%", isOn: Binding(
                                    get: { exportSettings.podCMYK.tacLimit == lim },
                                    set: { if $0 { exportSettings.podCMYK.tacLimit = lim } }))
                            }
                        }
                        .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                        Toggle("Lock 100% K", isOn: $exportSettings.podCMYK.lockPureBlack)
                    }
                }
            }

            if exportSettings.format == .png {
                GridRow {
                    Text("DTG Alpha").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Picker("Alpha", selection: $exportSettings.alphaMode) {
                            ForEach(PODAlphaMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden().frame(width: 180)
                        if exportSettings.alphaMode == .halftone45 {
                            Picker("LPI", selection: $exportSettings.halftoneLPI) {
                                ForEach(PODPrint.halftoneLPIPresets, id: \.self) { Text("\(Int($0)) LPI").tag($0) }
                            }
                            .labelsHidden().frame(width: 80)
                        }
                    }
                }
            }

            if exportSettings.format == .jpeg {
                GridRow {
                    Text("Quality").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Slider(value: $exportSettings.jpegQuality, in: 0.50...1.0, step: 0.01).frame(width: 180)
                        Text("\(Int((exportSettings.jpegQuality * 100).rounded()))%").monospacedDigit()
                    }
                }
            }

            if exportSettings.format == .jpeg || (exportSettings.format.supportsCMYK && exportSettings.colorMode == .cmyk) {
                GridRow {
                    Text("Background").foregroundStyle(.secondary)
                    Picker("Matte", selection: $exportSettings.matte) {
                        ForEach(ClipartMattePreset.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                }
            }

            GridRow {
                Text("Size & DPI").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Picker("Size", selection: $exportSettings.outputSizePx) {
                        Text("Frame Native").tag(0)
                        Text("4000 px max").tag(4000)
                        Text("3000 px max").tag(3000)
                        Text("2000 px max").tag(2000)
                        Text("1500 px max").tag(1500)
                    }
                    .labelsHidden().frame(width: 145)
                    Picker("DPI", selection: $exportSettings.dpi) {
                        ForEach(PODPrint.dpiPresets, id: \.self) { dpi in
                            Text("\(Int(dpi)) DPI").tag(dpi)
                        }
                    }
                    .labelsHidden().frame(width: 90)
                }
            }

            if showLegacyQuantityRow {
                GridRow {
                    Text("Quantity").foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Picker("Limit", selection: $batchLimit) {
                            Text(estOverflowed ? "All (cap 50k)" : "All (\(estTotal.formatted()))").tag(0)
                            Text("25").tag(25)
                            Text("50").tag(50)
                            Text("100").tag(100)
                            Text("250").tag(250)
                        }
                        .labelsHidden().frame(width: 135)
                        Toggle("Shuffle sample", isOn: $batchRandomize)
                    }
                }
            }
        }

        HStack(spacing: 14) {
            Toggle("Organize in subfolders", isOn: $exportSettings.organizeSubfolders)
            Toggle("Export manifest.csv", isOn: $exportSettings.writeManifest)
        }
    }

    // MARK: - Drive Pipeline Tab (Preserved)

    private var pipelineView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automated Multi-Task Drive Pipeline (Zero Disk Bloat)").font(.headline)
                    Text("Queue multiple clipart tasks below. Each task downloads from Drive → renders at 300 DPI → uploads to Output Drive → auto-deletes local cache.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let nextNum = pipelineTasks.count + 1
                    pipelineTasks.append(ClipartKit.PipelineTaskItem(
                        name: String(format: "Task_%02d", nextNum),
                        sourceURL: activeRootURL?.path ?? "",
                        outputDriveURL: "", gender: "all", job: "all", dtgMode: "smooth", limit: 50
                    ))
                } label: { Label("Add Task", systemImage: "plus") }
                .disabled(isRunningPipeline)
                Button("Import CSV…") { importPipelineCSV() }.disabled(isRunningPipeline)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($pipelineTasks) { $task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Task name", text: $task.name).textFieldStyle(.roundedBorder).frame(width: 140)
                                TextField("Source Drive URL or Local Path", text: $task.sourceURL).textFieldStyle(.roundedBorder)
                                TextField("Output Drive URL (optional)", text: $task.outputDriveURL).textFieldStyle(.roundedBorder)
                                Button { pipelineTasks.removeAll { $0.id == task.id } } label: {
                                    Image(systemName: "trash").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain).disabled(isRunningPipeline)
                            }
                            HStack(spacing: 8) {
                                Text("Gender:").foregroundStyle(.secondary)
                                TextField("all", text: $task.gender).textFieldStyle(.roundedBorder).frame(width: 80)
                                Text("Job:").foregroundStyle(.secondary)
                                TextField("all", text: $task.job).textFieldStyle(.roundedBorder).frame(width: 110)
                                Text("DTG:").foregroundStyle(.secondary)
                                Picker("DTG", selection: $task.dtgMode) {
                                    Text("Smooth").tag("smooth")
                                    Text("Hard Edge").tag("hard")
                                    Text("45° Halftone").tag("halftone")
                                }
                                .labelsHidden().frame(width: 105)
                                Text("Limit:").foregroundStyle(.secondary)
                                TextField("50", value: $task.limit, format: .number).textFieldStyle(.roundedBorder).frame(width: 56)
                                Spacer()
                                Text(task.status)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(task.status.hasPrefix("DONE") ? .green : task.status.hasPrefix("ERROR") ? .red : task.status == "RUNNING" ? .orange : .secondary)
                            }
                        }
                        .font(.system(size: 11))
                        .padding(10)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .frame(height: 360)

            if !pipelineLog.isEmpty {
                Text(pipelineLog)
                    .font(.system(size: 11).monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(width: 920, height: 475)
    }

    // MARK: - Scene Subject Actions, Recipes & External Folders

    private func addSceneSubject() {
        guard let dynLib = dynamicLibrary, sceneSubjects.count < 8 else { return }
        // Smartly cycle roles / variants / shapes / breeds so adding Subject #2..#4 immediately feels like a real lineup!
        let usedVariantIDs = Set(sceneSubjects.map(\.variantID))
        let targetVariant: DynamicVariantPack
        if let unused = dynLib.variants.first(where: { !usedVariantIDs.contains($0.id) }) {
            targetVariant = unused
        } else if let cur = currentDynamicVariant {
            targetVariant = cur
        } else if let first = dynLib.variants.first {
            targetVariant = first
        } else { return }

        var newSubj = ClipartSceneKit.makeSubject(label: shortLabel(for: targetVariant.name), variant: targetVariant)

        // If Shape-Locked pack (e.g. GEMSTONE CAT), pick the next unused shape automatically!
        if !targetVariant.shapeOptions.isEmpty {
            let usedShapes = Set(sceneSubjects.compactMap(\.selectedShapeKey))
            if let nextShape = targetVariant.shapeOptions.first(where: { !usedShapes.contains($0.id) }) {
                newSubj.selectedShapeKey = nextShape.id
                newSubj.label = nextShape.displayName
                DynamicClipartKit.applyShapeLock(shapeKey: nextShape.id, in: targetVariant, states: &newSubj.slotStates)
            }
        } else if targetVariant.slots.count == 1, let onlySlot = targetVariant.slots.first, onlySlot.allAssets.count > 1 {
            // Catalog pack (e.g. 2D SNOOPY DOG): pick a distinct breed/item automatically!
            let usedAssetIDs = Set(sceneSubjects.flatMap { $0.slotStates.compactMap(\.selectedAssetID) })
            let step = max(1, onlySlot.allAssets.count / 9)
            let startOffset = (sceneSubjects.count * step) % onlySlot.allAssets.count
            let rotated = Array(onlySlot.allAssets[startOffset...]) + Array(onlySlot.allAssets[..<startOffset])
            if let fresh = rotated.first(where: { !usedAssetIDs.contains($0.id) }),
               let stIdx = newSubj.slotStates.firstIndex(where: { $0.slotID == onlySlot.id }) {
                newSubj.slotStates[stIdx].selectedAssetID = fresh.id
                if let grp = onlySlot.groups.first(where: { $0.assets.contains(fresh) }) {
                    newSubj.slotStates[stIdx].selectedGroupID = grp.id
                }
            }
        }

        sceneSubjects.append(newSubj)
        activeSubjectID = newSubj.id
        if sceneSubjects.count >= 2 && sceneLayout.mode == .single {
            sceneLayout.mode = dynLib.recommendedLayout == .fixedOverlap ? .fixedOverlap : .autoLineup
        }
    }

    private func duplicateSubject(at index: Int) {
        guard sceneSubjects.indices.contains(index), sceneSubjects.count < 8 else { return }
        var copy = sceneSubjects[index]
        copy.id = UUID()
        sceneSubjects.insert(copy, at: index + 1)
        activeSubjectID = copy.id
        if sceneSubjects.count >= 2 && sceneLayout.mode == .single {
            sceneLayout.mode = .autoLineup
        }
    }

    private func moveSubject(at index: Int, delta: Int) {
        let target = index + delta
        guard sceneSubjects.indices.contains(index), sceneSubjects.indices.contains(target) else { return }
        sceneSubjects.swapAt(index, target)
    }

    private func removeSubject(at index: Int) {
        guard sceneSubjects.count > 1, sceneSubjects.indices.contains(index) else { return }
        sceneSubjects.remove(at: index)
        activeSubjectID = sceneSubjects[min(index, sceneSubjects.count - 1)].id
    }

    private func switchSubjectVariant(at index: Int, to variantID: String) {
        guard let dynLib = dynamicLibrary,
              sceneSubjects.indices.contains(index),
              let variant = dynLib.variants.first(where: { $0.id == variantID }) else { return }
        let existingExternalPaths = sceneSubjects[index].externalFolderPaths
        let existingExternalSlots = existingExternalPaths.compactMap { externalSlotsByPath[$0] }
        let rebuilt = ClipartSceneKit.makeSubject(
            label: shortLabel(for: variant.name),
            variant: variant,
            externalSlots: existingExternalSlots,
            externalPaths: existingExternalPaths
        )
        sceneSubjects[index].label = rebuilt.label
        sceneSubjects[index].variantID = rebuilt.variantID
        sceneSubjects[index].selectedShapeKey = rebuilt.selectedShapeKey
        sceneSubjects[index].slotOrder = rebuilt.slotOrder
        sceneSubjects[index].slotStates = rebuilt.slotStates
        persistPrimaryPreset()
    }

    private func applyRecipe(_ recipe: ClipartCompositionRecipe) {
        guard let dynLib = dynamicLibrary else { return }
        sceneLayout = recipe.layout
        sceneBatchConfig = recipe.batchConfig
        let desired = max(1, min(8, recipe.subjectCount))
        while sceneSubjects.count < desired {
            addSceneSubject()
        }
        if sceneSubjects.count > desired {
            sceneSubjects = Array(sceneSubjects.prefix(desired))
            activeSubjectID = sceneSubjects.first?.id
        }
        // If recipe specified exact variant names, match them where available.
        for (idx, vName) in recipe.subjectVariantNames.prefix(sceneSubjects.count).enumerated() {
            if let hit = dynLib.variants.first(where: { $0.name.caseInsensitiveCompare(vName) == .orderedSame }) {
                switchSubjectVariant(at: idx, to: hit.id)
            }
        }
    }

    private func saveCurrentRecipe(named name: String) {
        let variantNames = sceneSubjects.compactMap { subj in
            dynamicLibrary?.variants.first(where: { $0.id == subj.variantID })?.name
        }
        let recipe = ClipartCompositionRecipe(
            name: name,
            subjectCount: sceneSubjects.count,
            subjectVariantNames: variantNames,
            layout: sceneLayout,
            batchConfig: sceneBatchConfig
        )
        recipes.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        recipes.insert(recipe, at: 0)
        ClipartSceneKit.saveRecipes(recipes)
        exportSummary = "Saved Composition Recipe '\(name)'"
    }

    private func attachExternalFolder(toSubjectAt sIdx: Int) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose an external folder (e.g. shared Hair or Accessory folder) to mount as a slot"
        if let firstDrive = driveStreamAccounts.first {
            panel.directoryURL = firstDrive.rootURL
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        mountExternalFolderURL(url, toSubjectAt: sIdx)
    }

    private func mountExternalFolderURL(_ url: URL, toSubjectAt sIdx: Int) {
        guard sceneSubjects.indices.contains(sIdx) else { return }
        Task {
            do {
                let slot = try await Task.detached(priority: .userInitiated) {
                    try DynamicClipartKit.makeExternalSlot(from: url)
                }.value
                await MainActor.run {
                    externalSlotsByPath[url.path] = slot
                    if !sceneSubjects[sIdx].externalFolderPaths.contains(url.path) {
                        sceneSubjects[sIdx].externalFolderPaths.append(url.path)
                    }
                    if !sceneSubjects[sIdx].slotOrder.contains(slot.id) {
                        // Insert at its heuristic Z-rank position
                        let insertIdx = orderedDynamicSlots.firstIndex(where: { $0.defaultZRank > slot.defaultZRank }) ?? sceneSubjects[sIdx].slotOrder.count
                        sceneSubjects[sIdx].slotOrder.insert(slot.id, at: min(insertIdx, sceneSubjects[sIdx].slotOrder.count))
                    }
                    if !sceneSubjects[sIdx].slotStates.contains(where: { $0.slotID == slot.id }) {
                        sceneSubjects[sIdx].slotStates.append(DynamicSlotState.defaultState(for: slot, totalSlots: 2))
                    }
                    persistPrimaryPreset()
                }
            } catch {
                await MainActor.run { errorMessage = error.localizedDescription }
            }
        }
    }

    private func fetchAndAttachExternalDrive(_ driveURL: String, toSubjectAt sIdx: Int) {
        isFetchingDrive = true
        showsDriveBar = true
        driveStatusText = "Fetching external folder…"
        Task {
            do {
                let localURL = try await ClipartKit.fetchDriveFolder(driveURL) { status in
                    Task { @MainActor in driveStatusText = status }
                }
                await MainActor.run {
                    isFetchingDrive = false
                    showsDriveBar = false
                    refreshCacheSize()
                    mountExternalFolderURL(localURL, toSubjectAt: sIdx)
                }
            } catch {
                await MainActor.run {
                    isFetchingDrive = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func shortLabel(for raw: String) -> String {
        let clean = DynamicClipartKit.stripLeadingNumbering(raw)
        if clean.count <= 16 { return clean }
        return String(clean.prefix(15)) + "…"
    }

    // MARK: - Core Lifecycle, Lark Catalog Sync & Scanning

    private func loadInitialFolder() {
        driveStreamAccounts = ClipartKit.googleDriveStreamAccounts()
        recentPacks = ClipartKit.recentFolders()
        catalogSnapshot = ClipartCatalogKit.loadCachedCatalog()
        refreshCacheSize()

        let saved = UserDefaults.standard.string(forKey: ClipartKit.lastFolderKey)
        if let saved {
            if !saved.isEmpty && FileManager.default.fileExists(atPath: saved) {
                scanFolder(URL(fileURLWithPath: saved))
            }
        } else if FileManager.default.fileExists(atPath: ClipartKit.defaultKnownFolder) {
            let defURL = URL(fileURLWithPath: ClipartKit.defaultKnownFolder)
            ClipartKit.recordRecentFolder(defURL)
            recentPacks = ClipartKit.recentFolders()
            scanFolder(defURL)
        }
    }

    private func syncLarkCatalog() {
        isSyncingCatalog = true
        errorMessage = nil
        Task {
            do {
                let snap = try await ClipartCatalogKit.syncFromLark()
                await MainActor.run {
                    catalogSnapshot = snap
                    isSyncingCatalog = false
                    exportSummary = "Synced \(snap.count) packs from Lark Clipart Base"
                }
            } catch {
                await MainActor.run {
                    isSyncingCatalog = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func resetCurrentPack() {
        library = nil
        dynamicLibrary = nil
        sceneSubjects = []
        activeSubjectID = nil
        externalSlotsByPath = [:]
        activeCatalogEntry = nil
        dynamicSearchText = ""
        expandedTransformSlotID = nil
        previewImage = nil
        errorMessage = nil
        exportSummary = nil
        ClipartKit.clearLastFolder()
    }

    private func openDriveStream() {
        driveStreamAccounts = ClipartKit.googleDriveStreamAccounts()
        if let first = driveStreamAccounts.first {
            pickFolder(startingAt: first.rootURL)
            return
        }
        launchGoogleDriveApp()
    }

    private func launchGoogleDriveApp() {
        let driveApp = URL(fileURLWithPath: "/Applications/Google Drive.app")
        if FileManager.default.fileExists(atPath: driveApp.path) {
            NSWorkspace.shared.openApplication(at: driveApp, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            errorMessage = "Opened Google Drive.app — sign in and click Refresh Mounted Drives."
        } else {
            errorMessage = "Google Drive for Desktop is not installed. Run `brew install --cask google-drive` or use Link."
        }
    }

    private func handleFolderDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return }
            Task { @MainActor in
                activeCatalogEntry = nil
                ClipartKit.recordRecentFolder(url)
                recentPacks = ClipartKit.recentFolders()
                scanFolder(url)
            }
        }
        return true
    }

    private func pickFolder(startingAt initialDir: URL? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let initialDir { panel.directoryURL = initialDir }
        panel.message = "Choose your clipart library folder (local or Google Drive Stream)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        activeCatalogEntry = nil
        ClipartKit.recordRecentFolder(url)
        recentPacks = ClipartKit.recentFolders()
        scanFolder(url)
    }

    private func scanFolder(_ url: URL) {
        isScanning = true
        errorMessage = nil
        exportSummary = nil
        dynamicSearchText = ""
        expandedTransformSlotID = nil
        selectedRefPreviewIndex = 0
        Task {
            do {
                let (dynScanned, charScanned, loadedExternals) = try await Task.detached(priority: .userInitiated) {
                    let dyn = try DynamicClipartKit.scan(root: url)
                    let charLib: ClipartLibrary? = dyn.supportsSpecializedCharacterMode
                        ? (try? ClipartKit.scan(root: url))
                        : nil
                    var extMap: [String: DynamicSlot] = [:]
                    if let preset = DynamicClipartKit.loadPreset(for: url) {
                        for p in preset.externalFolderPaths {
                            if let s = try? DynamicClipartKit.makeExternalSlot(from: URL(fileURLWithPath: p)) {
                                extMap[p] = s
                            }
                        }
                    }
                    return (dyn, charLib, extMap)
                }.value

                await MainActor.run {
                    self.dynamicLibrary = dynScanned
                    self.library = charScanned
                    self.externalSlotsByPath = loadedExternals
                    self.isScanning = false

                    // Set recommended initial layout based on folder topology
                    switch dynScanned.recommendedLayout {
                    case .autoLineup:
                        self.sceneLayout.mode = .autoLineup
                    case .fixedOverlap:
                        self.sceneLayout.mode = .fixedOverlap
                    case .single:
                        self.sceneLayout.mode = .single
                    }

                    // Initialize Subject #1 (restoring saved preset if available)
                    if let preset = DynamicClipartKit.loadPreset(for: url),
                       let matchedVariant = dynScanned.variants.first(where: { $0.id == preset.variantID }) {
                        let extSlots = preset.externalFolderPaths.compactMap { loadedExternals[$0] }
                        let allSlots = matchedVariant.slots + extSlots
                        let validSlotIDs = Set(allSlots.map(\.id))
                        let order = preset.slotOrder.filter { validSlotIDs.contains($0) }
                            + allSlots.map(\.id).filter { !preset.slotOrder.contains($0) }
                        let defaults = DynamicSlotState.defaultStates(for: allSlots, initialShapeKey: preset.selectedShapeKey ?? matchedVariant.shapeOptions.first?.id)
                        let savedMap = Dictionary(uniqueKeysWithValues: preset.slotStates.map { ($0.slotID, $0) })
                        let states: [DynamicSlotState] = defaults.map { def in
                            guard var saved = savedMap[def.slotID],
                                  let slot = allSlots.first(where: { $0.id == def.slotID }) else { return def }
                            if !slot.groups.contains(where: { $0.id == saved.selectedGroupID }) {
                                saved.selectedGroupID = def.selectedGroupID
                            }
                            if let aid = saved.selectedAssetID, !slot.allAssets.contains(where: { $0.id == aid }) {
                                saved.selectedAssetID = def.selectedAssetID
                            }
                            return saved
                        }
                        let subj = ClipartSceneSubject(
                            label: shortLabel(for: matchedVariant.name),
                            variantID: matchedVariant.id,
                            selectedShapeKey: preset.selectedShapeKey ?? matchedVariant.shapeOptions.first?.id,
                            slotOrder: order,
                            slotStates: states,
                            externalFolderPaths: preset.externalFolderPaths.filter { loadedExternals[$0] != nil }
                        )
                        self.sceneSubjects = [subj]
                        self.activeSubjectID = subj.id
                    } else if let firstVar = dynScanned.variants.first {
                        let subj = ClipartSceneKit.makeSubject(label: shortLabel(for: firstVar.name), variant: firstVar)
                        self.sceneSubjects = [subj]
                        self.activeSubjectID = subj.id
                    }

                    if let charScanned, let firstGender = charScanned.genders.first, dynScanned.supportsSpecializedCharacterMode {
                        self.studioMode = .character
                        self.genderID = firstGender.id
                        self.syncSelectionsForCurrentGender()
                    } else {
                        self.studioMode = .dynamic
                    }
                }
            } catch {
                await MainActor.run {
                    self.isScanning = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func moveDynamicSlot(at index: Int, delta: Int) {
        guard let sIdx = activeSubjectIndex else { return }
        let slots = orderedDynamicSlots
        let target = index + delta
        guard index >= 0, index < slots.count, target >= 0, target < slots.count else { return }
        var order = slots.map(\.id)
        order.swapAt(index, target)
        sceneSubjects[sIdx].slotOrder = order
        persistPrimaryPreset()
    }

    private func persistPrimaryPreset() {
        guard let root = dynamicLibrary?.rootURL, let primary = sceneSubjects.first else { return }
        let preset = DynamicPackPreset(
            variantID: primary.variantID,
            selectedShapeKey: primary.selectedShapeKey,
            slotOrder: primary.slotOrder,
            slotStates: primary.slotStates,
            externalFolderPaths: primary.externalFolderPaths
        )
        DynamicClipartKit.savePreset(preset, for: root)
    }

    private func resetDynamicLayout() {
        guard let dynLib = dynamicLibrary else { return }
        DynamicClipartKit.clearPreset(for: dynLib.rootURL)
        expandedTransformSlotID = nil
        if let firstVar = dynLib.variants.first {
            let subj = ClipartSceneKit.makeSubject(label: shortLabel(for: firstVar.name), variant: firstVar)
            sceneSubjects = [subj]
            activeSubjectID = subj.id
        }
    }

    private func randomizeCurrent() {
        if studioMode == .dynamic, let dynLib = dynamicLibrary {
            for sIdx in sceneSubjects.indices {
                guard let variant = dynLib.variants.first(where: { $0.id == sceneSubjects[sIdx].variantID }) else { continue }
                let allSlots = variant.slots + sceneSubjects[sIdx].externalFolderPaths.compactMap { externalSlotsByPath[$0] }
                let shapeKey = sceneSubjects[sIdx].selectedShapeKey
                var seenSync = Set<String>()
                var seenRanks = Set<Int>()
                for i in sceneSubjects[sIdx].slotStates.indices {
                    guard sceneSubjects[sIdx].slotStates[i].isEnabled else { continue }
                    guard let slot = allSlots.first(where: { $0.id == sceneSubjects[sIdx].slotStates[i].slotID }) else { continue }
                    if let g = sceneSubjects[sIdx].slotStates[i].syncGroup, !g.isEmpty, seenSync.contains(g) { continue }
                    let pool = DynamicClipartKit.batchPool(for: slot, state: sceneSubjects[sIdx].slotStates[i], shapeKey: shapeKey)
                    let isDupRank = !seenRanks.insert(slot.defaultZRank).inserted && !slot.allowSimultaneousAtRank
                    if (slot.defaultOptional || isDupRank) && allSlots.count > 1 && Bool.random() {
                        sceneSubjects[sIdx].slotStates[i].selectedAssetID = nil
                    } else if let pick = pool.randomElement() {
                        sceneSubjects[sIdx].slotStates[i].selectedAssetID = pick.id
                        if let g = slot.groups.first(where: { $0.assets.contains(pick) }) {
                            sceneSubjects[sIdx].slotStates[i].selectedGroupID = g.id
                        }
                    }
                    if let g = sceneSubjects[sIdx].slotStates[i].syncGroup, !g.isEmpty {
                        seenSync.insert(g)
                        DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &sceneSubjects[sIdx].slotStates)
                    }
                }
            }
            return
        }

        guard let gender = currentGender else { return }
        skinCode = gender.skinCodes.randomElement() ?? skinCode
        if let age = gender.ageGroups.randomElement() {
            ageID = age.id
            eyeID = age.eyes.randomElement()?.id ?? ""
        }
        if !gender.hairs.isEmpty { hairID = gender.hairs.randomElement()?.id }
        if let job = gender.jobs.randomElement() {
            jobID = job.id
            baseOutfitID = job.baseOutfits.randomElement()?.id ?? ""
            outerLayerID = job.borrowsBaseOutfits ? job.outerLayers.randomElement()?.id : (Bool.random() ? job.outerLayers.randomElement()?.id : nil)
            accessoryID = Bool.random() ? job.accessories.randomElement()?.id : nil
            hatID = Bool.random() ? job.hats.randomElement()?.id : nil
        }
    }

    // MARK: - Character Sync, Cache, Drive Link & Batch Export Runners

    private func syncSelectionsForCurrentGender() {
        guard let gender = currentGender else { return }
        if !gender.skinCodes.contains(skinCode) { skinCode = gender.skinCodes.first ?? 1 }
        if !gender.ageGroups.contains(where: { $0.id == ageID }) { ageID = gender.ageGroups.first?.id ?? "" }
        if let age = currentAge, !age.eyes.contains(where: { $0.id == eyeID }) { eyeID = age.eyes.first?.id ?? "" }
        hairID = gender.hairs.first?.id
        if !gender.jobs.contains(where: { $0.id == jobID }) { jobID = gender.jobs.first?.id ?? "" }
        batchSkins = Set(gender.skinCodes)
        batchAgeIDs = Set(gender.ageGroups.map(\.id))
        syncSelectionsForCurrentJob()
    }

    private func syncSelectionsForCurrentJob() {
        guard let job = currentJob else { return }
        baseOutfitID = job.baseOutfits.first?.id ?? ""
        outerLayerID = job.borrowsBaseOutfits ? job.outerLayers.first?.id : nil
        accessoryID = nil
        hatID = job.hats.first?.id
    }

    private func refreshCacheSize() {
        Task.detached(priority: .utility) {
            let bytes = ClipartKit.driveCacheSizeBytes()
            await MainActor.run { driveCacheBytes = bytes }
        }
    }

    private func clearDriveCacheNow() {
        do {
            try ClipartKit.clearDriveCache()
            driveCacheBytes = 0
            exportSummary = "Cleared temporary Google Drive clipart cache"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func fetchFromDriveLink() {
        let input = driveURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        isFetchingDrive = true
        errorMessage = nil
        driveStatusText = "Connecting to Google Drive…"
        Task {
            do {
                let localURL = try await ClipartKit.fetchDriveFolder(input) { status in
                    Task { @MainActor in driveStatusText = status }
                }
                await MainActor.run {
                    isFetchingDrive = false
                    showsDriveBar = false
                    ClipartKit.recordRecentFolder(localURL)
                    recentPacks = ClipartKit.recentFolders()
                    refreshCacheSize()
                    scanFolder(localURL)
                }
            } catch {
                await MainActor.run {
                    isFetchingDrive = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadICCProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icc") ?? .data, UTType(filenameExtension: "icm") ?? .data]
        panel.message = "Choose a CMYK ICC profile for batch print export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let loaded = try CMYK.load(url)
            exportSettings.cmykProfile = loaded
            session.proofProfile = loaded
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importPipelineCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count > 1 else { return }
        var loaded: [ClipartKit.PipelineTaskItem] = []
        for line in lines.dropFirst() {
            var cols: [String] = []
            var cur = "", inQuotes = false
            for ch in line {
                if ch == "\"" { inQuotes.toggle() }
                else if ch == "," && !inQuotes { cols.append(cur); cur = "" }
                else { cur.append(ch) }
            }
            cols.append(cur)
            guard cols.count >= 2 else { continue }
            loaded.append(ClipartKit.PipelineTaskItem(
                name: cols[0],
                sourceURL: cols[1],
                outputDriveURL: cols.count > 2 ? cols[2] : "",
                gender: cols.count > 3 ? cols[3] : "all",
                job: cols.count > 4 ? cols[4] : "all",
                dtgMode: cols.count > 8 ? cols[8] : "smooth",
                limit: cols.count > 9 ? (Int(cols[9]) ?? 50) : 50,
                status: "PENDING"
            ))
        }
        if !loaded.isEmpty { pipelineTasks = loaded }
    }

    private func startPipelineQueue() {
        let needsLocalDir = pipelineTasks.contains { $0.outputDriveURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var localFallback: URL? = nil
        if needsLocalDir {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
            panel.prompt = "Use Folder"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            localFallback = url
        }
        isRunningPipeline = true
        errorMessage = nil
        pipelineLog = "Starting \(pipelineTasks.count) pipeline tasks…"
        let fallback = localFallback
        pipelineRunnerTask = Task {
            for idx in pipelineTasks.indices {
                if Task.isCancelled { break }
                let taskItem = await MainActor.run { pipelineTasks[idx] }
                if taskItem.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    await MainActor.run { pipelineTasks[idx].status = "ERROR: Empty Source" }
                    continue
                }
                await MainActor.run { pipelineTasks[idx].status = "RUNNING" }
                do {
                    _ = try await ClipartKit.runPipelineTask(taskItem, localFallbackRoot: fallback) { line in
                        Task { @MainActor in pipelineLog = "[\(taskItem.name)] \(line)" }
                    }
                    await MainActor.run { pipelineTasks[idx].status = "DONE" }
                } catch {
                    await MainActor.run { pipelineTasks[idx].status = "ERROR: \(error.localizedDescription)" }
                }
            }
            await MainActor.run {
                isRunningPipeline = false
                refreshCacheSize()
                pipelineLog = "Pipeline queue finished."
            }
        }
    }

    private func startBatchExport() {
        let est = sceneBatchEstimate
        guard est.plannedExports > 0 else { return }
        let modeSnapshot = studioMode
        let charLibSnapshot = library
        let dynLibSnapshot = dynamicLibrary
        let subjectsSnapshot = sceneSubjects
        let layoutSnapshot = sceneLayout
        let batchConfigSnapshot = sceneBatchConfig
        let externalsSnapshot = externalSlotsByPath

        guard (modeSnapshot == .dynamic && dynLibSnapshot != nil && !subjectsSnapshot.isEmpty)
                || (modeSnapshot == .character && charLibSnapshot != nil) else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose destination folder for \(est.plannedExports.formatted()) \(exportSettings.format.rawValue) files (\(Int(exportSettings.dpi)) DPI)"
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        isExporting = true
        errorMessage = nil
        exportSummary = nil
        exportProgress = (0, est.plannedExports, "Preparing \(est.plannedExports.formatted()) combinations…")

        let filterSnapshot = batchFilter
        var settingsSnapshot = exportSettings
        if settingsSnapshot.cmykProfile == nil {
            settingsSnapshot.cmykProfile = session.proofProfile ?? CMYK.chosen
        }
        let canvasSize = activeCanvasSize

        exportTask = Task {
            do {
                let combos: [ClipartCombination] = await Task.detached(priority: .userInitiated) {
                    if modeSnapshot == .dynamic, let dynLib = dynLibSnapshot {
                        return ClipartSceneKit.generateSceneBatchCombinations(
                            library: dynLib,
                            subjects: subjectsSnapshot,
                            layout: layoutSnapshot,
                            batchConfig: batchConfigSnapshot,
                            externalSlotsByPath: externalsSnapshot
                        )
                    } else if let lib = charLibSnapshot {
                        return ClipartKit.generateBatchCombinations(library: lib, filter: filterSnapshot)
                    }
                    return []
                }.value
                try Task.checkCancellation()
                await MainActor.run { exportProgress = (0, combos.count, "Rendering…") }

                let count = try await ClipartKit.batchExport(
                    combinations: combos, to: dest, canvasSize: canvasSize, settings: settingsSnapshot
                ) { done, total, current in
                    Task { @MainActor in exportProgress = (done, total, current) }
                }
                await MainActor.run {
                    isExporting = false
                    exportSummary = "Exported \(count.formatted()) \(settingsSnapshot.format.rawValue) files to \(dest.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([dest])
                }
            } catch is CancellationError {
                await MainActor.run {
                    isExporting = false
                    exportSummary = "Export stopped (\(exportProgress.done.formatted()) files written)"
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
