import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// POD › Clipart Variant Studio…: interactive character customizer & rule-validated batch combination exporter
/// with full format (PNG/TIFF/PDF/JPEG), color space (sRGB/CMYK + ICC + TAC), DPI, size, DTG alpha, and scope controls.
struct ClipartBuilderSheet: View {
    let session: EditorSession
    let onLoadLayered: (ClipartCombination, Int) -> Void
    let onClose: () -> Void

    enum Tab: String, CaseIterable {
        case customize = "Customize"
        case batch = "Batch Export"
        case pipeline = "Drive Pipeline"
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
    @State private var dynamicVariantID: String = ""
    @State private var dynamicSlotOrder: [String] = []
    @State private var dynamicSlotStates: [DynamicSlotState] = []
    @State private var dynamicSearchText: String = ""
    @State private var expandedTransformSlotID: String? = nil
    @State private var isScanning = false
    @State private var errorMessage: String?

    // Single-character customizer selections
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

    // Batch export scope & trait filters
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
    @State private var batchLimit: Int = 0 // 0 = All combinations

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

    // Visual Drive Pipeline Queue (Tab 3)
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
        exportSettings.cmykProfile ?? session.proofProfile ?? CMYK.chosen
    }

    private var currentDynamicVariant: DynamicVariantPack? {
        dynamicLibrary?.variants.first { $0.id == dynamicVariantID } ?? dynamicLibrary?.variants.first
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
        guard let variant = currentDynamicVariant else { return [] }
        let map = Dictionary(uniqueKeysWithValues: variant.slots.map { ($0.id, $0) })
        let ordered = dynamicSlotOrder.compactMap { map[$0] }
        let remaining = variant.slots.filter { !dynamicSlotOrder.contains($0.id) }
        return ordered + remaining
    }

    private var currentCombination: ClipartCombination? {
        if studioMode == .dynamic, let variant = currentDynamicVariant {
            return DynamicClipartKit.buildCombination(
                variant: variant,
                slotOrder: dynamicSlotOrder,
                states: dynamicSlotStates,
                canvasSize: activeCanvasSize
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

    /// O(1) instant estimate — zero image I/O or combination array allocation during UI updates.
    private var batchEstimate: (total: Int, capped: Int, overflowed: Bool) {
        if studioMode == .dynamic, let variant = currentDynamicVariant {
            return DynamicClipartKit.estimateBatchCount(variant: variant, states: dynamicSlotStates, maxCount: batchLimit)
        }
        guard let library else { return (0, 0, false) }
        let est = ClipartKit.estimateCombinationCount(library: library, filter: batchFilter)
        return (est.total, est.capped, false)
    }

    private struct PreviewKey: Equatable {
        let mode: StudioMode
        let comboID: String?
        let fit: ClipartFitOptions
        let dynamicOrder: [String]
        let dynamicStates: [DynamicSlotState]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            if showsDriveBar { driveLinkBar }
            if activeTab == .pipeline {
                pipelineView
            } else if hasLoadedPack {
                HStack(alignment: .top, spacing: 18) {
                    previewColumn()
                    controlsColumn()
                }
            } else if isScanning {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning clipart folders…").foregroundStyle(.secondary)
                }
                .frame(width: 860, height: 500)
            } else {
                emptyState
            }
            if let errorMessage {
                Text(errorMessage).font(.system(size: 12)).foregroundStyle(.red)
            }
            footerBar
        }
        .padding(20)
        .frame(width: 940)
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
            dynamicOrder: studioMode == .dynamic ? dynamicSlotOrder : [],
            dynamicStates: studioMode == .dynamic ? dynamicSlotStates : []
        )) {
            guard let combo = currentCombination else { previewImage = nil; return }
            isRenderingPreview = true
            let docSize = activeCanvasSize
            let rendered = await Task.detached(priority: .userInitiated) {
                try? ClipartKit.composite(combo, pixelSize: 560, documentSize: docSize)
            }.value
            if !Task.isCancelled {
                previewImage = rendered
                isRenderingPreview = false
            }
        }
    }

    // MARK: Header & Footer

    private var headerBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Clipart Variant Studio").font(.title2.bold())
                    if hasLoadedPack {
                        Menu {
                            if !recentPacks.isEmpty {
                                Section("Recent Art Packs") {
                                    ForEach(recentPacks, id: \.self) { url in
                                        Button(url.lastPathComponent) {
                                            ClipartKit.recordRecentFolder(url)
                                            recentPacks = ClipartKit.recentFolders()
                                            scanFolder(url)
                                        }
                                    }
                                }
                                Divider()
                            }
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
                            .frame(width: 132)
                            .help("Switch between Smart Character Auto-Fit mode and Universal Dynamic Slot mode")
                        }
                    }
                }
                if let root = activeRootURL {
                    let modeTag = studioMode == .dynamic
                        ? "Dynamic · \(currentDynamicVariant?.slots.count ?? 0) slots"
                        : "Smart Character"
                    Text("\(root.lastPathComponent) · \(modeTag) · \(activeTotalFiles) assets · \(activeCanvasSize)×\(activeCanvasSize) px")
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
                Label(driveStreamAccounts.count > 1 ? "Drive (\(driveStreamAccounts.count))" : "Drive Stream",
                      systemImage: driveStreamAccounts.isEmpty ? "icloud.slash" : "icloud")
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .fixedSize()
            .help(driveStreamAccounts.isEmpty
                  ? "Sign in to Google Drive.app to mount your Google Drive accounts (zero local disk usage)"
                  : "Choose which Google Drive account to browse (supports up to 4 concurrent accounts)")
            Button { showsDriveBar.toggle() } label: {
                Label("Drive Link", systemImage: "link")
            }
            .help("Paste a Google Drive folder URL to fetch clipart into temporary cache")
            if driveCacheBytes > 0 {
                Button { clearDriveCacheNow() } label: {
                    Label("Clear \(ByteCountFormatter.string(fromByteCount: driveCacheBytes, countStyle: .file))", systemImage: "trash")
                }
                .help("Delete temporary Google Drive clipart cache to free SSD space immediately")
            }
            Button("Folder…") { pickFolder() }
            Picker("", selection: $activeTab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 280)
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
            Text("Load a Clipart Art Pack (or Drag & Drop a Folder Here)")
                .font(.headline)
            Text("Choose how you want to bring in your art: from your Mac, directly from Google Drive Stream (zero SSD space), or by pasting a Google Drive folder link.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            HStack(spacing: 10) {
                Button { pickFolder() } label: {
                    Label("Choose Local Folder…", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                Button { openDriveStream() } label: {
                    Label("Open Google Drive Stream", systemImage: "icloud")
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
                    ForEach(recentPacks.prefix(3), id: \.self) { url in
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
        .frame(width: 880, height: 450)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private var pipelineView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automated Multi-Task Drive Pipeline (Zero Disk Bloat)").font(.headline)
                    Text("Queue multiple clipart tasks below. Each task downloads from Drive → Auto-Fit renders at 300 DPI → uploads results back to Output Drive → auto-deletes local temp cache before the next task.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let nextNum = pipelineTasks.count + 1
                    pipelineTasks.append(ClipartKit.PipelineTaskItem(
                        name: String(format: "Task_%02d", nextNum),
                        sourceURL: library?.rootURL.path ?? "",
                        outputDriveURL: "", gender: "all", job: "all", dtgMode: "smooth", limit: 50
                    ))
                } label: {
                    Label("Add Task", systemImage: "plus")
                }
                .disabled(isRunningPipeline)
                Button("Import CSV…") { importPipelineCSV() }
                    .disabled(isRunningPipeline)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($pipelineTasks) { $task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Task name", text: $task.name)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 140)
                                TextField("Source Drive URL or Local Folder Path", text: $task.sourceURL)
                                    .textFieldStyle(.roundedBorder)
                                TextField("Output Drive URL (optional — blank = local)", text: $task.outputDriveURL)
                                    .textFieldStyle(.roundedBorder)
                                Button {
                                    pipelineTasks.removeAll { $0.id == task.id }
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(isRunningPipeline)
                            }
                            HStack(spacing: 8) {
                                Text("Gender:").foregroundStyle(.secondary)
                                TextField("all / Man / Woman", text: $task.gender)
                                    .textFieldStyle(.roundedBorder).frame(width: 90)
                                Text("Job:").foregroundStyle(.secondary)
                                TextField("all / Police / Nurse", text: $task.job)
                                    .textFieldStyle(.roundedBorder).frame(width: 120)
                                Text("DTG:").foregroundStyle(.secondary)
                                Picker("DTG", selection: $task.dtgMode) {
                                    Text("Smooth").tag("smooth")
                                    Text("Hard Edge").tag("hard")
                                    Text("45° Halftone").tag("halftone")
                                }
                                .labelsHidden().frame(width: 105)
                                Text("Limit:").foregroundStyle(.secondary)
                                TextField("50", value: $task.limit, format: .number)
                                    .textFieldStyle(.roundedBorder).frame(width: 56)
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
        .frame(width: 880, height: 470)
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
                        ? "Dynamic · \(combo.layers.count) active layers · \(currentDynamicVariant?.name ?? "")"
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
                    Button("Load Layered into Canvas") {
                        if let combo = currentCombination {
                            onLoadLayered(combo, activeCanvasSize)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(currentCombination == nil)
                } else if activeTab == .batch {
                    let count = batchEstimate.capped
                    Button("Export \(count.formatted()) \(exportSettings.format.rawValue) Files…") {
                        startBatchExport()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(count == 0)
                } else {
                    Button("Run All \(pipelineTasks.count) Pipeline Tasks") {
                        startPipelineQueue()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pipelineTasks.isEmpty)
                }
            }
        }
    }

    // MARK: Left Column — Live Preview

    private func previewColumn() -> some View {
        VStack(alignment: .leading, spacing: 10) {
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
            .frame(width: 390, height: 390)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.12), lineWidth: 1))

            HStack(spacing: 8) {
                Picker("Backdrop", selection: $backdrop) {
                    ForEach(PreviewBackdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
                Spacer()
                Button { randomizeCurrent() } label: {
                    Label("Randomize", systemImage: "shuffle")
                }
                .help("Pick a random valid combination respecting Skin & Age locks")
            }

            if let combo = currentCombination {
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
                .frame(width: 390, alignment: .leading)
            }
        }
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

    // MARK: Right Column — Customize & Batch Export

    @ViewBuilder private func controlsColumn() -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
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
        .frame(width: 470, height: 492)
    }

    // MARK: Universal Dynamic Slot Controls (Schema-Free — Any Folder Structure)

    @ViewBuilder private func dynamicCustomizeControls(_ dynLib: DynamicClipartLibrary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if dynLib.variants.count > 1 {
                HStack(spacing: 8) {
                    Text("Variant").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                    Picker("Variant", selection: $dynamicVariantID) {
                        ForEach(dynLib.variants) { v in
                            Text("\(v.name) (\(v.slots.count) slots)").tag(v.id)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: dynamicVariantID) { applyDynamicVariant(savePreset: true) }
                }
            }

            HStack(spacing: 8) {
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
                Button("Reset Layout") { resetDynamicLayout() }
                    .controlSize(.small)
                    .help("Restore auto-detected Z-order, transforms, and defaults for this folder")
            }

            let query = dynamicSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let slots = orderedDynamicSlots
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                let matchesQuery = query.isEmpty
                    || slot.name.lowercased().contains(query)
                    || slot.allAssets.contains(where: { $0.name.lowercased().contains(query) })
                if matchesQuery {
                    dynamicSlotCard(slot: slot, index: index, total: slots.count, query: query)
                }
            }
        }
        .font(.system(size: 12))
    }

    @ViewBuilder private func dynamicSlotCard(slot: DynamicSlot, index: Int, total: Int, query: String) -> some View {
        if let stIndex = dynamicSlotStates.firstIndex(where: { $0.slotID == slot.id }) {
            let st = dynamicSlotStates[stIndex]
            let isExpanded = expandedTransformSlotID == slot.id
            let hasCustomTransform = abs(st.scale - 1.0) > 0.005 || abs(st.offsetX) > 0.5 || abs(st.offsetY) > 0.5

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        dynamicSlotStates[stIndex].isEnabled.toggle()
                        persistDynamicPreset()
                    } label: {
                        Image(systemName: st.isEnabled ? "eye.fill" : "eye.slash")
                            .foregroundStyle(st.isEnabled ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Show or hide this layer slot")

                    Text("\(index + 1). \(slot.name)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(st.isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    Text("(\(slot.allAssets.count))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)

                    if slot.isSharedSibling {
                        Text("Shared")
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.blue.opacity(0.18), in: Capsule())
                    }

                    Spacer()

                    if slot.hasNumericIndices {
                        Menu {
                            Button("Independent (Off)") {
                                dynamicSlotStates[stIndex].syncGroup = nil
                                persistDynamicPreset()
                            }
                            Divider()
                            ForEach(["A", "B", "C"], id: \.self) { grp in
                                Button("Sync Group \(grp) (match index 001…)") {
                                    dynamicSlotStates[stIndex].syncGroup = grp
                                    if let variant = currentDynamicVariant {
                                        DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &dynamicSlotStates)
                                    }
                                    persistDynamicPreset()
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
                        .help("Link slots with matching index numbers (e.g. Body 001 ↔ Hand 001)")
                    }

                    Button {
                        expandedTransformSlotID = isExpanded ? nil : slot.id
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11))
                            .foregroundStyle((isExpanded || hasCustomTransform) ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Adjust Scale, X, and Y position for this slot")

                    HStack(spacing: 2) {
                        Button { moveDynamicSlot(at: index, delta: -1) } label: {
                            Image(systemName: "chevron.up").font(.system(size: 9))
                        }
                        .buttonStyle(.plain).disabled(index == 0)
                        .help("Move lower in Z-order (closer to background)")
                        Button { moveDynamicSlot(at: index, delta: 1) } label: {
                            Image(systemName: "chevron.down").font(.system(size: 9))
                        }
                        .buttonStyle(.plain).disabled(index >= total - 1)
                        .help("Move higher in Z-order (closer to front)")
                    }
                }

                if st.isEnabled {
                    HStack(spacing: 6) {
                        if slot.hasMultipleGroups {
                            Picker("Group", selection: Binding(
                                get: { dynamicSlotStates[stIndex].selectedGroupID },
                                set: { newGID in
                                    dynamicSlotStates[stIndex].selectedGroupID = newGID
                                    if let grp = slot.groups.first(where: { $0.id == newGID }),
                                       dynamicSlotStates[stIndex].selectedAssetID != nil {
                                        dynamicSlotStates[stIndex].selectedAssetID = grp.assets.first?.id
                                    }
                                    persistDynamicPreset()
                                }
                            )) {
                                ForEach(slot.groups) { grp in
                                    Text("\(grp.name) (\(grp.assets.count))").tag(grp.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 145)
                        }

                        let activeGroupAssets = slot.hasMultipleGroups
                            ? (slot.groups.first(where: { $0.id == st.selectedGroupID })?.assets ?? slot.allAssets)
                            : slot.allAssets
                        let filteredAssets = query.isEmpty || slot.name.lowercased().contains(query)
                            ? activeGroupAssets
                            : activeGroupAssets.filter { $0.name.lowercased().contains(query) }
                        let displayAssets = filteredAssets.isEmpty ? activeGroupAssets : filteredAssets

                        Picker("Asset", selection: Binding(
                            get: { dynamicSlotStates[stIndex].selectedAssetID },
                            set: { newAssetID in
                                dynamicSlotStates[stIndex].selectedAssetID = newAssetID
                                if let variant = currentDynamicVariant {
                                    DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &dynamicSlotStates)
                                }
                                persistDynamicPreset()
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
                                get: { dynamicSlotStates[stIndex].scale },
                                set: { dynamicSlotStates[stIndex].scale = $0; persistDynamicPreset() }
                            ), in: 0.25...2.0, step: 0.01)
                            Text("\(Int((st.scale * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        HStack(spacing: 8) {
                            Text("Offset X").foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                            Slider(value: Binding(
                                get: { dynamicSlotStates[stIndex].offsetX },
                                set: { dynamicSlotStates[stIndex].offsetX = $0; persistDynamicPreset() }
                            ), in: -600...600, step: 2)
                            Text("\(Int(st.offsetX.rounded()))").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        HStack(spacing: 8) {
                            Text("Offset Y").foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                            Slider(value: Binding(
                                get: { dynamicSlotStates[stIndex].offsetY },
                                set: { dynamicSlotStates[stIndex].offsetY = $0; persistDynamicPreset() }
                            ), in: -600...600, step: 2)
                            Text("\(Int(st.offsetY.rounded()))").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                        if hasCustomTransform {
                            HStack {
                                Spacer()
                                Button("Reset Slot Transform") {
                                    dynamicSlotStates[stIndex].scale = 1.0
                                    dynamicSlotStates[stIndex].offsetX = 0
                                    dynamicSlotStates[stIndex].offsetY = 0
                                    persistDynamicPreset()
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

    @ViewBuilder private func dynamicBatchControls(_ dynLib: DynamicClipartLibrary) -> some View {
        let est = batchEstimate
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("1. Dynamic Slot Combinations").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(est.overflowed
                         ? "\(est.capped.formatted()) of 10M+ combos"
                         : (est.total == est.capped ? "\(est.total.formatted()) combinations" : "\(est.capped.formatted()) of \(est.total.formatted())"))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle((est.capped > 1000 || est.overflowed) ? .orange : Color.accentColor)
                }

                HStack(spacing: 8) {
                    if dynLib.variants.count > 1 {
                        Picker("Variant", selection: $dynamicVariantID) {
                            ForEach(dynLib.variants) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden()
                        .onChange(of: dynamicVariantID) { applyDynamicVariant(savePreset: true) }
                    }
                    Spacer()
                    Button("Vary All") {
                        for i in dynamicSlotStates.indices where dynamicSlotStates[i].isEnabled {
                            dynamicSlotStates[i].varyInBatch = true
                        }
                    }
                    .controlSize(.small)
                    Button("Lock All") {
                        for i in dynamicSlotStates.indices {
                            dynamicSlotStates[i].varyInBatch = false
                        }
                    }
                    .controlSize(.small)
                }
            }

            VStack(spacing: 5) {
                ForEach(orderedDynamicSlots) { slot in
                    if let stIdx = dynamicSlotStates.firstIndex(where: { $0.slotID == slot.id }) {
                        let st = dynamicSlotStates[stIdx]
                        let poolCount = slot.hasMultipleGroups
                            ? (slot.groups.first(where: { $0.id == st.selectedGroupID })?.assets.count ?? slot.allAssets.count)
                            : slot.allAssets.count
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { dynamicSlotStates[stIdx].isEnabled },
                                set: { dynamicSlotStates[stIdx].isEnabled = $0 }
                            ))
                            .labelsHidden().controlSize(.mini)

                            Text(slot.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(st.isEnabled ? .primary : .secondary)
                                .lineLimit(1)

                            if let g = st.syncGroup {
                                Text("Link \(g)")
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.2), in: Capsule())
                            }
                            Spacer()

                            if st.isEnabled {
                                Picker("", selection: Binding(
                                    get: { dynamicSlotStates[stIdx].varyInBatch },
                                    set: { dynamicSlotStates[stIdx].varyInBatch = $0 }
                                )) {
                                    Text("Lock").tag(false)
                                    Text("Vary (\(poolCount))").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 140)

                                Toggle("+None", isOn: Binding(
                                    get: { dynamicSlotStates[stIdx].includeNoneInBatch },
                                    set: { dynamicSlotStates[stIdx].includeNoneInBatch = $0 }
                                ))
                                .controlSize(.mini)
                                .disabled(!st.varyInBatch)
                                .frame(width: 58, alignment: .leading)
                            } else {
                                Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }

            Divider()
            podExportSettingsSection(canvasSize: dynLib.canvasSize, estTotal: est.total, estCapped: est.capped, estOverflowed: est.overflowed)
        }
        .font(.system(size: 12))
    }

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
                    .help("Automatically scales & centers hats to the character's measured cranium, brow, and chin landmarks")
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
                .help("Removes isolated floating forehead pixels found on raw outfit PNGs (such as Man Firefighter)")
            if hatID != nil {
                HStack(spacing: 8) {
                    Text("Hat Scale").foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    Slider(value: $fitOptions.hatScaleMultiplier, in: 0.80...1.20, step: 0.01)
                    Text("\(Int((fitOptions.hatScaleMultiplier * 100).rounded()))%")
                        .monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    Text("Hat Y").foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    Slider(value: $fitOptions.hatOffsetY, in: -80...80, step: 2)
                    Text("\(Int(fitOptions.hatOffsetY.rounded())) px")
                        .monospacedDigit().frame(width: 46, alignment: .trailing)
                }
            }
        }
        .font(.system(size: 12))

        if currentJob?.borrowsBaseOutfits == true {
            Text("* This outfit folder only contains outer layers (overalls / vest), so base shirts are auto-borrowed from Casual & Truck Driver to prevent bare-chested renders.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(8)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder private func batchControls(_ lib: ClipartLibrary) -> some View {
        let est = batchEstimate
        VStack(alignment: .leading, spacing: 10) {
            // 1. Scope & Live Combination Counter
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("1. Combination Scope").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(est.total == est.capped
                         ? "\(est.total.formatted()) combinations"
                         : "\(est.capped.formatted()) of \(est.total.formatted())")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(est.capped > 1000 ? .orange : Color.accentColor)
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

            // Trait Filters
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

                if batchScope != .allLibrary {
                    HStack(spacing: 6) {
                        Text("Ages:").foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                        ForEach(gender.ageGroups) { age in
                            let on = batchAgeIDs.contains(age.id)
                            Button(age.name) {
                                if on { if batchAgeIDs.count > 1 { batchAgeIDs.remove(age.id) } }
                                else { batchAgeIDs.insert(age.id) }
                            }
                            .buttonStyle(.bordered)
                            .tint(on ? .accentColor : nil)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Toggle("All eyes", isOn: $batchAllEyes)
                    if batchScope == .currentJob {
                        Toggle("All base outfits", isOn: $batchAllBaseOutfits)
                    }
                    Toggle("Match uniform ↔ hat color", isOn: $batchMatchUniformHat)
                }
                HStack(spacing: 12) {
                    Toggle("No outer", isOn: $batchIncludeNoOuter)
                    Toggle("Outer layers", isOn: $batchIncludeAllOuters)
                    Toggle("No hat", isOn: $batchIncludeNoHat)
                    Toggle("Hats", isOn: $batchIncludeAllHats)
                }
                HStack(spacing: 12) {
                    Toggle("No acc.", isOn: $batchIncludeNoAcc)
                    Toggle("Accessories", isOn: $batchIncludeAllAcc)
                    Toggle("Anatomical Auto-Fit", isOn: $fitOptions.autoFit)
                }
            }

            Divider()
            podExportSettingsSection(canvasSize: lib.canvasSize, estTotal: est.total, estCapped: est.capped, estOverflowed: est.overflowed)
        }
        .font(.system(size: 12))
    }

    @ViewBuilder private func podExportSettingsSection(canvasSize: Int, estTotal: Int, estCapped: Int, estOverflowed: Bool) -> some View {
        // 2. File Format, Color Space, ICC Profile, DPI, Size & Quality Settings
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
                        Text("Original (\(canvasSize) px)").tag(0)
                        Text("4000 × 4000 px").tag(4000)
                        Text("3000 × 3000 px").tag(3000)
                        Text("1500 × 1500 px").tag(1500)
                        Text("1000 × 1000 px").tag(1000)
                    }
                    .labelsHidden().frame(width: 155)
                    Picker("DPI", selection: $exportSettings.dpi) {
                        ForEach(PODPrint.dpiPresets, id: \.self) { dpi in
                            Text("\(Int(dpi)) DPI").tag(dpi)
                        }
                    }
                    .labelsHidden().frame(width: 90)
                }
            }

            GridRow {
                Text("Quantity").foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Picker("Limit", selection: $batchLimit) {
                        Text(estOverflowed ? "All (cap 50k)" : "All (\(estTotal.formatted()))").tag(0)
                        Text("25").tag(25)
                        Text("50").tag(50)
                        Text("100").tag(100)
                        Text("250").tag(250)
                        Text("500").tag(500)
                        Text("1,000").tag(1000)
                    }
                    .labelsHidden().frame(width: 135)
                    Toggle("Shuffle sample", isOn: $batchRandomize)
                }
            }
        }

        HStack(spacing: 14) {
            Toggle("Organize in subfolders", isOn: $exportSettings.organizeSubfolders)
            Toggle("Export manifest.csv", isOn: $exportSettings.writeManifest)
        }

        if estCapped > 1000 {
            Text("Tip: Exporting \(estCapped.formatted()) high-res files may take several minutes and several GB of disk space. You can cap Quantity or Lock extra slots above anytime.")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        }
    }

    // MARK: Actions

    private func loadInitialFolder() {
        driveStreamAccounts = ClipartKit.googleDriveStreamAccounts()
        recentPacks = ClipartKit.recentFolders()
        refreshCacheSize()
        // Respect user's explicit "Close Pack" (empty string); only auto-open saved non-empty pack or first-time default.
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

    private func resetCurrentPack() {
        library = nil
        dynamicLibrary = nil
        dynamicVariantID = ""
        dynamicSlotOrder = []
        dynamicSlotStates = []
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
            pickFolder(startingAt: first.preferredStartURL)
            return
        }
        launchGoogleDriveApp()
    }

    private func launchGoogleDriveApp() {
        let driveApp = URL(fileURLWithPath: "/Applications/Google Drive.app")
        if FileManager.default.fileExists(atPath: driveApp.path) {
            NSWorkspace.shared.openApplication(at: driveApp, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            errorMessage = "Opened Google Drive.app — click the Google Drive icon in the macOS top menu bar → Avatar → Add another account to switch/add accounts, then click Refresh Mounted Drives."
        } else {
            errorMessage = "Google Drive for Desktop is not installed. Run `brew install --cask google-drive` in Terminal, or use Drive Link instead."
        }
    }

    private func handleFolderDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return }
            Task { @MainActor in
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
        ClipartKit.recordRecentFolder(url)
        recentPacks = ClipartKit.recentFolders()
        scanFolder(url)
    }

    private func importPipelineCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.message = "Choose a tasks CSV exported from Google Sheets (see drive_tasks_template.csv)"
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count > 1 else { return }
        var loaded: [ClipartKit.PipelineTaskItem] = []
        for line in lines.dropFirst() {
            // Simple CSV split handling quoted commas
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
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Use Folder"
            panel.message = "Some tasks have no Output Drive URL — choose a local output folder for those tasks"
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
                pipelineLog = "Pipeline queue finished (temp cache auto-cleaned)."
            }
        }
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

    private func scanFolder(_ url: URL) {
        isScanning = true
        errorMessage = nil
        exportSummary = nil
        dynamicSearchText = ""
        expandedTransformSlotID = nil
        Task {
            do {
                let (dynScanned, charScanned) = try await Task.detached(priority: .userInitiated) {
                    let dyn = try DynamicClipartKit.scan(root: url)
                    let charLib: ClipartLibrary? = dyn.supportsSpecializedCharacterMode
                        ? (try? ClipartKit.scan(root: url))
                        : nil
                    return (dyn, charLib)
                }.value
                await MainActor.run {
                    self.dynamicLibrary = dynScanned
                    self.library = charScanned
                    self.isScanning = false

                    // Restore persisted Dynamic preset if available for this folder
                    if let preset = DynamicClipartKit.loadPreset(for: url),
                       let matchedVariant = dynScanned.variants.first(where: { $0.id == preset.variantID }) {
                        self.dynamicVariantID = matchedVariant.id
                        self.applyDynamicVariant(preset: preset, savePreset: false)
                    } else if let firstVar = dynScanned.variants.first {
                        self.dynamicVariantID = firstVar.id
                        self.applyDynamicVariant(preset: nil, savePreset: false)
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

    private func applyDynamicVariant(preset: DynamicPackPreset? = nil, savePreset: Bool) {
        guard let variant = currentDynamicVariant else { return }
        let defaults = DynamicSlotState.defaultStates(for: variant.slots)
        if let preset, preset.variantID == variant.id {
            let savedMap = Dictionary(uniqueKeysWithValues: preset.slotStates.map { ($0.slotID, $0) })
            let validSlotIDs = Set(variant.slots.map(\.id))
            let order = preset.slotOrder.filter { validSlotIDs.contains($0) }
                + variant.slots.map(\.id).filter { !preset.slotOrder.contains($0) }
            self.dynamicSlotOrder = order
            self.dynamicSlotStates = defaults.map { def in
                guard var saved = savedMap[def.slotID],
                      let slot = variant.slots.first(where: { $0.id == def.slotID }) else { return def }
                // Validate saved asset & group still exist in current folder
                if !slot.groups.contains(where: { $0.id == saved.selectedGroupID }) {
                    saved.selectedGroupID = def.selectedGroupID
                }
                if let aid = saved.selectedAssetID, !slot.allAssets.contains(where: { $0.id == aid }) {
                    saved.selectedAssetID = def.selectedAssetID
                }
                return saved
            }
        } else {
            self.dynamicSlotOrder = variant.slots.map(\.id)
            self.dynamicSlotStates = defaults
            // Ensure at least 1 slot is visible & selected so initial preview is never blank
            if self.dynamicSlotStates.allSatisfy({ !$0.isEnabled || $0.selectedAssetID == nil }),
               let firstIdx = self.dynamicSlotStates.indices.first,
               let firstAsset = variant.slots.first?.allAssets.first {
                self.dynamicSlotStates[firstIdx].isEnabled = true
                self.dynamicSlotStates[firstIdx].selectedAssetID = firstAsset.id
            }
        }
        if savePreset { persistDynamicPreset() }
    }

    private func moveDynamicSlot(at index: Int, delta: Int) {
        let slots = orderedDynamicSlots
        let target = index + delta
        guard index >= 0, index < slots.count, target >= 0, target < slots.count else { return }
        var order = slots.map(\.id)
        order.swapAt(index, target)
        dynamicSlotOrder = order
        persistDynamicPreset()
    }

    private func persistDynamicPreset() {
        guard let root = dynamicLibrary?.rootURL, !dynamicVariantID.isEmpty else { return }
        let preset = DynamicPackPreset(variantID: dynamicVariantID, slotOrder: dynamicSlotOrder, slotStates: dynamicSlotStates)
        DynamicClipartKit.savePreset(preset, for: root)
    }

    private func resetDynamicLayout() {
        if let root = dynamicLibrary?.rootURL {
            DynamicClipartKit.clearPreset(for: root)
        }
        expandedTransformSlotID = nil
        applyDynamicVariant(preset: nil, savePreset: false)
    }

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

    private func randomizeCurrent() {
        if studioMode == .dynamic, let variant = currentDynamicVariant {
            var seenSync = Set<String>()
            var seenRanks = Set<Int>()
            for i in dynamicSlotStates.indices {
                guard dynamicSlotStates[i].isEnabled else { continue }
                guard let slot = variant.slots.first(where: { $0.id == dynamicSlotStates[i].slotID }) else { continue }
                if let g = dynamicSlotStates[i].syncGroup, !g.isEmpty, seenSync.contains(g) {
                    continue
                }
                let pool = slot.hasMultipleGroups
                    ? (slot.groups.first(where: { $0.id == dynamicSlotStates[i].selectedGroupID })?.assets ?? slot.allAssets)
                    : slot.allAssets
                let isDuplicateRank = !seenRanks.insert(slot.defaultZRank).inserted
                if (slot.defaultOptional || isDuplicateRank) && variant.slots.count > 1 && Bool.random() {
                    dynamicSlotStates[i].selectedAssetID = nil
                } else {
                    dynamicSlotStates[i].selectedAssetID = pool.randomElement()?.id
                }
                if let g = dynamicSlotStates[i].syncGroup, !g.isEmpty {
                    seenSync.insert(g)
                    DynamicClipartKit.propagateSyncLink(changedSlotID: slot.id, in: variant, states: &dynamicSlotStates)
                }
            }
            if dynamicSlotStates.allSatisfy({ !$0.isEnabled || $0.selectedAssetID == nil }),
               let firstIdx = dynamicSlotStates.indices.first,
               let firstAsset = variant.slots.first?.allAssets.randomElement() {
                dynamicSlotStates[firstIdx].selectedAssetID = firstAsset.id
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
            if job.borrowsBaseOutfits {
                outerLayerID = job.outerLayers.randomElement()?.id
            } else {
                outerLayerID = Bool.random() ? job.outerLayers.randomElement()?.id : nil
            }
            accessoryID = Bool.random() ? job.accessories.randomElement()?.id : nil
            if let base = job.baseOutfits.first(where: { $0.id == baseOutfitID }),
               let bIdx = base.indexCode,
               let matchingHat = job.hats.first(where: { $0.indexCode == bIdx }) {
                hatID = matchingHat.id
            } else {
                hatID = Bool.random() ? job.hats.randomElement()?.id : nil
            }
        }
    }

    private func startBatchExport() {
        let est = batchEstimate
        guard est.capped > 0 else { return }
        let modeSnapshot = studioMode
        let charLibSnapshot = library
        let dynVariantSnapshot = currentDynamicVariant
        let dynOrderSnapshot = dynamicSlotOrder
        let dynStatesSnapshot = dynamicSlotStates
        let randomizeSnapshot = batchRandomize
        let limitSnapshot = batchLimit
        guard (modeSnapshot == .dynamic && dynVariantSnapshot != nil) || (modeSnapshot == .character && charLibSnapshot != nil) else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose destination folder for \(est.capped.formatted()) \(exportSettings.format.rawValue) files (\(Int(exportSettings.dpi)) DPI)"
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        isExporting = true
        errorMessage = nil
        exportSummary = nil
        exportProgress = (0, est.capped, "Preparing \(est.capped.formatted()) combinations…")

        let filterSnapshot = batchFilter
        var settingsSnapshot = exportSettings
        if settingsSnapshot.cmykProfile == nil {
            settingsSnapshot.cmykProfile = session.proofProfile ?? CMYK.chosen
        }
        let canvasSize = activeCanvasSize

        exportTask = Task {
            do {
                let combos: [ClipartCombination] = await Task.detached(priority: .userInitiated) {
                    if modeSnapshot == .dynamic, let variant = dynVariantSnapshot {
                        return DynamicClipartKit.generateBatchCombinations(
                            variant: variant,
                            slotOrder: dynOrderSnapshot,
                            states: dynStatesSnapshot,
                            canvasSize: canvasSize,
                            randomize: randomizeSnapshot,
                            maxCount: limitSnapshot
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
                    Task { @MainActor in
                        exportProgress = (done, total, current)
                    }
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
