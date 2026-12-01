import SwiftUI
import UniformTypeIdentifiers

/// An in-window classic menu bar (File, Edit, Image, Layer, Select, Filter, View, POD) paired with one-click
/// CMYK & POD pre-flight controls on the right. Each menu is isolated into its own view struct so Swift Observation
/// only re-evaluates the specific menu whose dependencies changed.
struct WindowMenuBar: View {
    let session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?

    var body: some View {
        HStack(spacing: 2) {
            Group {
                WindowFileMenu(session: session, applicationDelegate: applicationDelegate)
                WindowEditMenu(session: session, applicationDelegate: applicationDelegate)
                WindowImageMenu(session: session, applicationDelegate: applicationDelegate)
                WindowLayerMenu(session: session)
                WindowSelectMenu(session: session)
                WindowFilterMenu(session: session)
                WindowViewMenu(session: session, applicationDelegate: applicationDelegate)
                WindowPODMenu(session: session, applicationDelegate: applicationDelegate)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            Spacer(minLength: 12)
            PODQuickStrip(session: session, applicationDelegate: applicationDelegate)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color(white: 0.115))
        .accessibilityIdentifier("windowMenuBar")
    }
}

private struct WindowFileMenu: View {
    let session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    private var hasDocument: Bool { session.document != nil }
    private var canStartProject: Bool { applicationDelegate?.projects.canStart ?? false }

    var body: some View {
        Menu("File") {
            Button("New Canvas…") {
                applicationDelegate?.showEditor?()
                Task { await applicationDelegate?.projects.newCanvas() }
            }.disabled(!canStartProject)
            Button("Open Project…") {
                applicationDelegate?.showEditor?()
                Task { await applicationDelegate?.projects.open() }
            }.disabled(!canStartProject)
            Menu("Open Recent") {
                ForEach(RecentProjects.shared.urls, id: \.self) { url in
                    Button(url.deletingPathExtension().lastPathComponent) {
                        applicationDelegate?.showEditor?()
                        Task { await applicationDelegate?.projects.open(url) }
                    }
                }
                Divider()
                Button("Clear Menu") { RecentProjects.shared.clear() }
                    .disabled(RecentProjects.shared.urls.isEmpty)
            }.disabled(!canStartProject)
            Button("Import…") { session.showsImporter = true }
                .disabled(session.levels != nil || session.showsBusy || session.isImporting || session.showsNewDocument)
            Divider()
            Button("Save") { Task { await applicationDelegate?.projects.save() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Save As…") { Task { await applicationDelegate?.projects.save(asNew: true) } }
                .disabled(!hasDocument || !canStartProject)
            Divider()
            Button("Export PNG…") { Task { await applicationDelegate?.projects.exportPNG() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Export Photoshop (.psd)…") { Task { await applicationDelegate?.projects.exportPSD() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Export As…") { Task { await applicationDelegate?.projects.exportAs() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Export Print / POD (300 DPI)…") { Task { await applicationDelegate?.projects.exportAs(podPreset: true) } }
                .disabled(!hasDocument || !canStartProject)
            Button("Batch Export Clipart Combinations…") { Task { await applicationDelegate?.projects.clipartBuilder(initialTab: .batch) } }
                .disabled(!canStartProject)
            Divider()
            Button("Close Project") {
                if let window = applicationDelegate?.projects.window {
                    Task { await applicationDelegate?.projects.close(window) }
                }
            }.disabled(!canStartProject)
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowEditMenu: View {
    let session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Menu("Edit") {
            Button(session.history.canUndo ? "Undo \(session.history.undoName)" : "Undo") { session.undo() }
                .disabled(!session.canUndo)
            Button(session.history.canRedo ? "Redo \(session.history.redoName)" : "Redo") { session.redo() }
                .disabled(!session.canRedo)
            Divider()
            Button("Cut") {
                if session.selection != nil, session.canCopyPixels { Task { await session.cutSelection() } }
            }.disabled(session.selection == nil || !session.canCopyPixels)
            Button("Copy") { session.copySelection() }
                .disabled(!session.canCopyPixels && !session.canCopyLayer)
            Button("Copy Merged") { session.copyMergedSelection() }
                .disabled(!session.canCopyMerged)
            Button("Paste") {
                if session.canPasteImageAsNewCanvas { Task { await session.pasteImageAsNewCanvas() } }
                else if applicationDelegate?.workspace.pasteCopiedLayer() == true { }
                else if session.canPaste { session.paste() }
            }.disabled(!session.canPaste && !session.canPasteImageAsNewCanvas)
            Divider()
            Button("Fill with Foreground Color") { Task { await session.fillSelection(with: .foreground) } }
                .disabled(!session.canEditPixels)
            Button("Fill with Background Color") { Task { await session.fillSelection(with: .background) } }
                .disabled(!session.canEditPixels)
            Button("Clear Selection Pixels") { Task { await session.clearSelectedPixels() } }
                .disabled(session.selection == nil || !session.canEditPixels)
            Button("Content-Aware Fill…") { session.beginFilter(.contentAwareFill) }
                .disabled(!session.canContentAwareFill)
            Divider()
            Button("Settings & Shortcuts…") { openSettings() }
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowImageMenu: View {
    let session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    private var hasDocument: Bool { session.document != nil }
    private var canStartProject: Bool { applicationDelegate?.projects.canStart ?? false }

    var body: some View {
        Menu("Image") {
            Button("Curves…") { session.beginFilter(.curves) }
                .disabled(!session.canAdjustColors || session.hueSaturation != nil)
            Button("Levels…") { session.beginLevels() }
                .disabled(!session.canAdjustColors || session.hueSaturation != nil)
            Button("Hue/Saturation…") { session.beginHueSaturation() }
                .disabled(!session.canAdjustColors)
            ForEach([FilterKind.blackWhite, .colorBalance, .exposure, .gradientMap, .grain], id: \.self) { kind in
                Button("\(kind.rawValue)…") { session.beginFilter(kind) }
                    .disabled(!session.canAdjustColors || session.hueSaturation != nil)
            }
            Button(session.isMaskSelected ? "Invert Mask" : "Invert") { Task { await session.invertPixels() } }
                .disabled(!session.canInvert)
            Divider()
            Button("Canvas Size…") { Task { await applicationDelegate?.projects.canvasSize() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Image Size…") { Task { await applicationDelegate?.projects.imageSize() } }
                .disabled(!hasDocument || !canStartProject)
            Button("Trim…") { Task { await applicationDelegate?.projects.trim() } }
                .disabled(!hasDocument || !canStartProject)
            Divider()
            Button("Rotate Canvas 90° Clockwise") { session.rotateCanvas(clockwise: true) }
                .disabled(!session.canEditLayers)
            Button("Rotate Canvas 90° Counterclockwise") { session.rotateCanvas(clockwise: false) }
                .disabled(!session.canEditLayers)
            Button("Flip Canvas Horizontal") { session.flipCanvas(horizontally: true) }
                .disabled(!session.canEditLayers)
            Button("Flip Canvas Vertical") { session.flipCanvas(horizontally: false) }
                .disabled(!session.canEditLayers)
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowLayerMenu: View {
    let session: EditorSession
    private var hasDocument: Bool { session.document != nil }

    var body: some View {
        Menu("Layer") {
            Menu("New Adjustment Layer") {
                ForEach(AdjustmentKind.imageAdjustments, id: \.self) { kind in
                    Button(kind.rawValue + (kind.isEditable ? "…" : "")) { session.addAdjustment(kind) }
                }
                Divider()
                ForEach(AdjustmentKind.filters, id: \.self) { kind in
                    Button(kind.rawValue + "…") { session.addAdjustment(kind) }
                }
            }.disabled(!session.canEditLayers || !hasDocument)
            Button("Edit Adjustment…") { session.adjustmentEditingID = session.activeLayerID }
                .disabled(!session.canEditLayers || session.activeLayer?.adjustment == nil)
            Divider()
            Button(session.canTransformSelection ? "Transform Selection" : "Transform Layer") { session.transformCommand() }
                .disabled(!session.canTransform && !session.canTransformSelection)
            Button(session.selection == nil ? "Duplicate Layer" : "Layer via Copy") { session.layerViaCopy() }
                .disabled(!session.canCopyPixels && !(session.selection == nil && session.canEditLayers && session.activeLayer != nil))
            Button(session.selectedClippingTitle) { session.toggleSelectedClipping() }
                .disabled(!session.canToggleSelectedClipping)
            Divider()
            Button("Group Selected Layers") { session.groupSelectedLayers() }
                .disabled(!session.canEditLayers)
            Button("Ungroup Layers") { session.ungroupLayers() }
                .disabled(!session.canUngroupLayers)
            Button("New Blank Layer") { session.addBlankLayer() }
                .disabled(!session.canEditLayers)
            Button("Rename Layer…") { session.renamingLayerID = session.activeLayerID }
                .disabled(!session.canEditLayers || session.activeLayer == nil)
            Button(session.visibilityTitle) { session.toggleSelectedLayersVisibility() }
                .disabled(!session.canEditLayers || session.activeLayer == nil)
            Divider()
            Button(session.mergeTitle) { session.mergeLayers() }
                .disabled(!session.canMergeLayers)
            Button("Flip Layer Horizontal") { session.flipLayers(horizontally: true) }
                .disabled(!session.canTransform)
            Button("Flip Layer Vertical") { session.flipLayers(horizontally: false) }
                .disabled(!session.canTransform)
            Menu("Align") {
                ForEach(LayerAlignment.allCases, id: \.self) { alignment in
                    Button(alignment.rawValue) { session.alignLayers(alignment) }
                }
            }.disabled(!session.canAlignLayers)
            Menu("Distribute") {
                ForEach(LayerDistribution.allCases, id: \.self) { distribution in
                    Button(distribution.rawValue) { session.distributeLayers(distribution) }
                }
            }.disabled(!session.canDistributeLayers)
            Divider()
            Button("Delete Layer") { session.deleteLayerOrMask() }
                .disabled(!session.canEditLayers || session.activeLayer == nil)
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowSelectMenu: View {
    let session: EditorSession
    private var hasDocument: Bool { session.document != nil }

    var body: some View {
        Menu("Select") {
            Button("All") { session.selectAll() }.disabled(!hasDocument)
            Button("Deselect") { session.deselect() }
                .disabled(session.selection == nil || !session.canEditSelection)
            Button("Inverse") { session.invertSelection() }
                .disabled(session.selection == nil || !session.canEditSelection)
            Button("Layer's Pixels") {
                if let id = session.activeLayerID { session.loadLayerSelection(layerID: id) }
            }.disabled(session.activeLayer?.asset == nil || !session.canEditSelection)
            Button("Subject") { Task { await session.selectSubject() } }
                .disabled(!session.canSelectSubject)
            Button("Color Range…") { session.beginColorRange() }
                .disabled(!session.canSelectColorRange)
            Divider()
            Button("Expand…") { session.promptSelectionAmount(.expand) }.disabled(!session.canModifySelection)
            Button("Contract…") { session.promptSelectionAmount(.contract) }.disabled(!session.canModifySelection)
            Button("Feather…") { session.promptSelectionAmount(.feather) }.disabled(!session.canModifySelection)
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowFilterMenu: View {
    let session: EditorSession
    private static let layeredFilters = AdjustmentKind.filters.compactMap(\.filterKind)
    private static let otherFilters = FilterKind.allCases.filter {
        $0 != .contentAwareFill && !$0.isImageAdjustment && !layeredFilters.contains($0)
    }

    var body: some View {
        Menu("Filter") {
            Button(session.lastFilter.map { "Last Filter: " + $0.rawValue } ?? "Last Filter") {
                Task { await session.repeatLastFilter() }
            }.disabled(!session.canRepeatLastFilter)
            Divider()
            ForEach(Self.layeredFilters, id: \.self) { kind in
                Button("\(kind.rawValue)…") { session.beginFilter(kind) }
                    .disabled(!(kind == .vignette ? session.canVignette : session.canAdjustColors) || session.hueSaturation != nil)
            }
            Divider()
            ForEach(Self.otherFilters, id: \.self) { kind in
                Button("\(kind.rawValue)…") { session.beginFilter(kind) }
                    .disabled(!(kind == .vignette ? session.canVignette : session.canAdjustColors) || session.hueSaturation != nil)
            }
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowViewMenu: View {
    @Bindable var session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    @AppStorage("navigator.visible") private var showsNavigator = false
    private var hasDocument: Bool { session.document != nil }

    var body: some View {
        Menu("View") {
            Button("Search Commands…") {
                CommandPaletteController.shared.toggle(session: session, over: applicationDelegate?.projects.window)
            }
            Toggle("Toggle Fullscreen", isOn: Binding(get: { session.canvasOnly },
                                                      set: { _ in applicationDelegate?.toggleCanvasOnly() }))
                .disabled(!session.canToggleCanvasOnly)
            Divider()
            Button("Fit Canvas") { session.fit() }.disabled(!hasDocument)
            Button("Actual Pixels") { session.zoom(to: 1) }.disabled(!hasDocument)
            Button("Zoom In") { session.zoomKeyboard(by: 1) }.disabled(!hasDocument)
            Button("Zoom Out") { session.zoomKeyboard(by: -1) }.disabled(!hasDocument)
            Divider()
            Toggle("Navigator (300% and above)", isOn: $showsNavigator)
            Toggle("Pixel Grid (800% and above)", isOn: $session.showsPixelGrid)
            Toggle("Rulers", isOn: $session.showsRulers).disabled(!hasDocument)
            Menu("Show") {
                Toggle("Grid", isOn: $session.showsGrid).disabled(!hasDocument)
                Toggle("Guides", isOn: $session.showsGuides).disabled(!hasDocument)
                Toggle("Distances", isOn: $session.showsDistances).disabled(!hasDocument)
            }
            Button("Grid Settings…") { Task { await applicationDelegate?.projects.gridSettings() } }
                .disabled(!hasDocument)
            Divider()
            Toggle("Snap", isOn: $session.snapEnabled).disabled(!hasDocument)
            Toggle("Lock Guides", isOn: $session.locksGuides).disabled(!hasDocument)
            Button("Clear Guides") { session.clearGuides() }.disabled(!session.canClearGuides)
        }
        .padding(.horizontal, 6)
    }
}

private struct WindowPODMenu: View {
    @Bindable var session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    private var hasDocument: Bool { session.document != nil }
    private var canStartProject: Bool { applicationDelegate?.projects.canStart ?? false }
    private var activeProfile: CMYKProfile? { session.proofProfile ?? CMYK.chosen }

    var body: some View {
        Menu("POD") {
            Toggle("CMYK Proof Colors", isOn: $session.proofsColors).disabled(!hasDocument)
            Toggle("CMYK Gamut Warning", isOn: $session.showsGamutWarning).disabled(!hasDocument)
            Toggle("TAC Ink Coverage (>\(session.tacLimit)%)", isOn: $session.showsTACWarning).disabled(!hasDocument)
            Toggle("DTG/DTF Semi-Alpha Hazard", isOn: $session.showsAlphaHazard).disabled(!hasDocument)
            Divider()
            Menu("TAC Ink Limit (\(session.tacLimit)%)") {
                ForEach(PODPrint.tacLimitPresets, id: \.self) { limit in
                    Toggle("\(limit)%", isOn: Binding(get: { session.tacLimit == limit },
                                                      set: { if $0 { session.tacLimit = limit } }))
                }
            }
            Menu("ICC Profile") {
                CMYKProfileMenuItems(session: session, currentName: activeProfile?.name)
            }
            Divider()
            Button("Reset All Overlays") {
                session.proofsColors = false
                session.showsGamutWarning = false
                session.showsTACWarning = false
                session.showsAlphaHazard = false
            }
            .disabled(!session.proofsColors && !session.showsGamutWarning && !session.showsTACWarning && !session.showsAlphaHazard)
            Divider()
            Button("Clipart Variant Studio…") {
                Task { await applicationDelegate?.projects.clipartBuilder(initialTab: .customize) }
            }.disabled(!canStartProject)
            Button("Batch Export All Clipart Combinations…") {
                Task { await applicationDelegate?.projects.clipartBuilder(initialTab: .batch) }
            }.disabled(!canStartProject)
            Button("Export Photoshop (.psd)…") {
                Task { await applicationDelegate?.projects.exportPSD() }
            }.disabled(!hasDocument || !canStartProject)
            Button("Export Print / POD (300 DPI)…") {
                Task { await applicationDelegate?.projects.exportAs(podPreset: true) }
            }.disabled(!hasDocument || !canStartProject)
        }
        .padding(.horizontal, 6)
    }
}

private struct PODQuickStrip: View {
    @Bindable var session: EditorSession
    var applicationDelegate: CompositorApplicationDelegate?
    @Environment(\.openSettings) private var openSettings
    private var hasDocument: Bool { session.document != nil }
    private var canStartProject: Bool { applicationDelegate?.projects.canStart ?? false }
    private var activeProfile: CMYKProfile? { session.proofProfile ?? CMYK.chosen }

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                CMYKProfileMenuItems(session: session, currentName: activeProfile?.name)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "printer")
                        .font(.system(size: 10, weight: .medium))
                    Text(activeProfile.map { PODPrint.shortProfileName($0.name) } ?? "CMYK Profile")
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Active CMYK ICC Profile: \(activeProfile?.name ?? "None")")

            quickToggle(title: "Proof", isOn: $session.proofsColors, tint: .blue,
                        help: "Soft-proof CMYK colors on canvas using the selected ICC profile")
            quickToggle(title: "Gamut", isOn: $session.showsGamutWarning, tint: .orange,
                        help: "Highlight out-of-gamut colors that this CMYK profile cannot print")
            quickToggle(title: "TAC \(session.tacLimit)%", isOn: $session.showsTACWarning, tint: .red,
                        help: "Heatmap of Total Ink Coverage (C+M+Y+K) exceeding \(session.tacLimit)%")
            quickToggle(title: "DTG α", isOn: $session.showsAlphaHazard, tint: .pink,
                        help: "Highlight semi-transparent alpha pixels (2%–98%) that cause white-underbase halos in DTG/DTF")

            Button {
                Task { await applicationDelegate?.projects.clipartBuilder() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Clipart")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(.white.opacity(canStartProject ? 0.12 : 0.05), in: Capsule())
                .foregroundStyle(canStartProject ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!canStartProject)
            .help("Open Clipart Variant Studio: combine modular body/face/eyes/outfit parts and batch export 300 DPI POD files")

            Button {
                Task { await applicationDelegate?.projects.exportPSD() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Export PSD")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(hasDocument ? Color.indigo.opacity(0.85) : .white.opacity(0.06), in: Capsule())
                .foregroundStyle(hasDocument ? .white : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!hasDocument || !canStartProject)
            .help("Export layered Adobe Photoshop (.psd) preserving all layers, groups, masks, visibility, and DPI (⇧⌘P)")

            Button {
                Task { await applicationDelegate?.projects.exportAs(podPreset: true) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Export POD")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(hasDocument ? Color.accentColor.opacity(0.85) : .white.opacity(0.06), in: Capsule())
                .foregroundStyle(hasDocument ? .white : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!hasDocument || !canStartProject)
            .help("Open Export As with 300 DPI print / POD settings (CMYK TIFF/PDF or DTG Halftone PNG)")

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 20)
                    .background(.white.opacity(0.08), in: Capsule())
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .help("Settings — Appearance, Local MCP Control (Antigravity / ChatGPT / Claude) & Shortcuts (⌘,)")
        }
    }

    private func quickToggle(title: String, isOn: Binding<Bool>, tint: Color, help: String) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isOn.wrappedValue ? .semibold : .regular))
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(isOn.wrappedValue ? tint.opacity(0.82) : .white.opacity(hasDocument ? 0.08 : 0.04), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .white : (hasDocument ? .primary : .secondary))
        }
        .buttonStyle(.plain)
        .disabled(!hasDocument)
        .help(help)
    }
}

private struct CMYKProfileMenuItems: View {
    let session: EditorSession
    let currentName: String?

    var body: some View {
        ForEach(CMYK.installed()) { profile in
            Toggle(profile.name, isOn: Binding(get: { currentName == profile.name },
                                               set: { if $0 { session.proofProfile = profile } }))
        }
        Divider()
        Button("Load Profile…") { loadCMYKProfile() }
    }

    private func loadCMYKProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icc") ?? .data, UTType(filenameExtension: "icm") ?? .data]
        panel.message = "Choose a CMYK ICC profile, such as the one your printer gave you"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { session.proofProfile = try CMYK.load(url) }
        catch { session.importError = error.localizedDescription }
    }
}
