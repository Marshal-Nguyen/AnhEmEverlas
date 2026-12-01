import AppKit
import SwiftUI

// MARK: - Tab: Integrated Lark Clipart Catalog Browser (711 Packs)

struct ClipartCatalogTabView: View {
    @Binding var snapshot: ClipartCatalogSnapshot?
    @Binding var isSyncing: Bool
    let onSync: () -> Void
    let onOpenLocal: (URL, ClipartCatalogEntry) -> Void
    let onOpenDriveLink: (String, ClipartCatalogEntry) -> Void

    @State private var searchText: String = ""
    @State private var selectedTag: String = "All"
    @State private var previewEntry: ClipartCatalogEntry? = nil
    @State private var previewImageURL: URL? = nil
    @State private var isLoadingPreview: Bool = false

    private let tagOptions = ["All", "Human", "Dog", "Cat", "Other"]

    private var filteredItems: [ClipartCatalogEntry] {
        guard let items = snapshot?.items else { return [] }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { entry in
            let tagMatch = selectedTag == "All" || entry.tags.contains(where: { $0.caseInsensitiveCompare(selectedTag) == .orderedSame })
                || (selectedTag == "Other" && entry.tags.isEmpty)
            guard tagMatch else { return false }
            guard !q.isEmpty else { return true }
            return entry.title.lowercased().contains(q)
                || entry.tagart.lowercased().contains(q)
                || entry.detail.lowercased().contains(q)
                || entry.note.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Everlastify Lark Clipart Catalog")
                        .font(.headline)
                    Text(snapshot.map { "\($0.count) art packs cached · 1-click open via mounted Google Drive Stream (zero disk bloat)" }
                         ?? "Sync your Lark Clipart Base to browse all 711+ Human, Dog, Cat & Other packs directly.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    onSync()
                } label: {
                    if isSyncing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Syncing…")
                        }
                    } else {
                        Label(snapshot == nil ? "Sync Lark Base" : "Refresh Lark", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSyncing)
            }

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
                    TextField("Search title, artist tag (e.g. snoopy, gemstone, bestie, family)…", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(tagOptions, id: \.self) { tag in
                        let active = selectedTag == tag
                        Button(tag) { selectedTag = tag }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(active ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.07), in: Capsule())
                    }
                }

                Text("\(filteredItems.count) shown")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .trailing)
            }

            if filteredItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(snapshot == nil ? "No cached Lark catalog yet. Click Sync Lark Base above." : "No clipart packs match your filter.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 360, maxHeight: 360)
                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredItems.prefix(150)) { entry in
                            catalogRow(entry)
                        }
                        if filteredItems.count > 150 {
                            Text("Showing first 150 of \(filteredItems.count) matches — narrow your search to view more.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .frame(height: 380)
            }
        }
        .frame(width: 920, height: 475)
        .popover(item: $previewEntry) { entry in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(entry.title).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(entry.primaryTag)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.2), in: Capsule())
                }
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06))
                    if isLoadingPreview {
                        ProgressView()
                    } else if let url = previewImageURL, let ns = NSImage(contentsOf: url) {
                        Image(nsImage: ns).resizable().scaledToFit().padding(6)
                    } else {
                        Text("No preview attachment available").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 360, height: 280)
                if !entry.detail.isEmpty {
                    Text(entry.detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(5)
                }
            }
            .padding(12)
            .frame(width: 384)
        }
    }

    private func catalogRow(_ entry: ClipartCatalogEntry) -> some View {
        let mountedURL = ClipartCatalogKit.resolveMountedDrivePath(from: entry.nasPath)
        let summaryNote = [entry.detail, entry.note]
            .map { $0.replacingOccurrences(of: "\n", with: " · ").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " | ")

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(entry.primaryTag)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(tagColor(entry.primaryTag).opacity(0.22), in: Capsule())
                    if mountedURL != nil {
                        Text("Drive Stream")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.green.opacity(0.14), in: Capsule())
                    } else if !entry.driveURL.isEmpty {
                        Text("Drive Link")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.blue.opacity(0.14), in: Capsule())
                    }
                    if !entry.externalHints.isEmpty {
                        Text("+\(entry.externalHints.count) Ext Link")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.orange.opacity(0.16), in: Capsule())
                    }
                }
                if !summaryNote.isEmpty {
                    Text(summaryNote)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer()
            if !entry.previewDownloadURL.isEmpty {
                Button {
                    previewEntry = entry
                    previewImageURL = nil
                    isLoadingPreview = true
                    Task {
                        let url = await ClipartCatalogKit.fetchPreviewImage(for: entry)
                        await MainActor.run {
                            previewImageURL = url
                            isLoadingPreview = false
                        }
                    }
                } label: {
                    Image(systemName: "photo")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("View artist preview.png from Lark")
            }

            if let local = mountedURL {
                Button("Open Instant") {
                    onOpenLocal(local, entry)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else if !entry.driveURL.isEmpty && entry.driveURL.hasPrefix("http") {
                Button("Fetch Drive") {
                    onOpenDriveLink(entry.driveURL, entry)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Text("No Drive link")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }

    private func tagColor(_ tag: String) -> Color {
        switch tag.lowercased() {
        case "human": return .blue
        case "dog": return .orange
        case "cat": return .purple
        default: return .teal
        }
    }
}

// MARK: - Explicit Composition & Canvas Frame Settings Panel

struct ClipartCompositionSettingsView: View {
    @Binding var layout: ClipartSceneLayoutSettings
    let subjectCount: Int
    let recipes: [ClipartCompositionRecipe]
    let onApplyRecipe: (ClipartCompositionRecipe) -> Void
    let onSaveRecipe: (String) -> Void

    @State private var showsSavePrompt = false
    @State private var newRecipeName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Label("Composition & Output Frame", systemImage: "rectangle.3.group")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Menu {
                    Section("Apply Saved Recipe") {
                        ForEach(recipes) { recipe in
                            Button("\(recipe.name) (\(recipe.subjectCount)x · \(recipe.layout.framePreset.rawValue))") {
                                onApplyRecipe(recipe)
                            }
                        }
                    }
                    Divider()
                    Button("Save Current Setup as Recipe…") {
                        newRecipeName = "\(layout.mode.rawValue) \(subjectCount)x (\(layout.framePreset.rawValue))"
                        showsSavePrompt = true
                    }
                } label: {
                    Label("Recipes", systemImage: "bookmark")
                        .font(.system(size: 10, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 6) {
                Picker("Layout", selection: $layout.mode) {
                    ForEach(ClipartSceneLayoutMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Text("Frame").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                Picker("Frame", selection: $layout.framePreset) {
                    ForEach(ClipartCanvasFramePreset.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .controlSize(.small)

                Text("Margin").foregroundStyle(.secondary)
                Slider(value: $layout.marginPercent, in: 0...15, step: 1).frame(width: 68)
                Text("\(Int(layout.marginPercent))%").monospacedDigit().frame(width: 28, alignment: .trailing)
            }

            if layout.framePreset == .custom {
                HStack(spacing: 6) {
                    Text("W×H").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                    TextField("W", value: $layout.customWidth, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 64)
                    Text("×").foregroundStyle(.secondary)
                    TextField("H", value: $layout.customHeight, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 64)
                    Text("px").foregroundStyle(.secondary)
                }
            }

            if layout.mode == .autoLineup || layout.mode == .balancedGrid {
                HStack(spacing: 6) {
                    Text("Align").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                    Picker("Align", selection: $layout.verticalAlign) {
                        ForEach(ClipartVerticalAlign.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).frame(width: 118)

                    Picker("Scale", selection: $layout.scaleMode) {
                        ForEach(ClipartScaleMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).frame(width: 96)

                    Picker("Facing", selection: $layout.facingRule) {
                        ForEach(ClipartFacingRule.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().controlSize(.small)
                }

                HStack(spacing: 6) {
                    Text("Gap").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                    Slider(value: $layout.spacingPx, in: -200...250, step: 4)
                    Text("\(Int(layout.spacingPx)) px").monospacedDigit().frame(width: 46, alignment: .trailing)
                    if layout.mode == .balancedGrid {
                        Text("Cols").foregroundStyle(.secondary)
                        Picker("Cols", selection: $layout.gridMaxColumns) {
                            Text("Auto").tag(0)
                            ForEach(2...5, id: \.self) { c in Text("\(c)").tag(c) }
                        }
                        .labelsHidden().controlSize(.small).frame(width: 58)
                    }
                }
            }

            if showsSavePrompt {
                HStack(spacing: 6) {
                    TextField("Recipe name…", text: $newRecipeName)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        let clean = newRecipeName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty { onSaveRecipe(clean) }
                        showsSavePrompt = false
                    }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    Button("Cancel") { showsSavePrompt = false }.controlSize(.small)
                }
            }
        }
        .font(.system(size: 11))
        .padding(8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}
