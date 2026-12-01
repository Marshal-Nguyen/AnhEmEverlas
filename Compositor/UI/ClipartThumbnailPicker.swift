import AppKit
import SwiftUI

/// Async thumbnail tile backed by `ClipartThumbnailCache`.
struct ClipartAsyncThumbView: View {
    let url: URL
    var size: CGFloat = 68

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.06))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(3)
            } else {
                ProgressView().controlSize(.mini)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            if let hit = ClipartThumbnailCache.shared.cachedImage(for: url, maxPixel: Int(size * 2)) {
                image = hit
            } else {
                image = await ClipartThumbnailCache.shared.thumbnail(for: url, maxPixel: Int(size * 2))
            }
        }
    }
}

/// Visual Thumbnail Grid Picker supporting:
/// - Single-item selection (Customize tab) with live search & alphabet/group jump pills (`A | B | C | D-F...`)
/// - Multi-item Whitelist selection (Batch Export tab) to pick exact breeds/outfits/colors and prevent combination explosions!
struct ClipartThumbnailPickerPopover: View {
    let slot: DynamicSlot
    let shapeKey: String?
    let multiSelectMode: Bool
    @Binding var selectedGroupID: String
    @Binding var selectedAssetID: String?
    @Binding var whitelistedAssetIDs: [String]
    let onCommit: () -> Void

    @State private var searchText: String = ""
    @State private var activeGroupFilter: String = "__ALL__"

    private var eligibleGroups: [DynamicAssetGroup] {
        slot.groupsMatching(shapeKey: shapeKey)
    }

    private var visibleAssets: [ClipartAsset] {
        let pool: [ClipartAsset]
        if activeGroupFilter == "__ALL__" {
            pool = eligibleGroups.flatMap(\.assets)
        } else if let g = eligibleGroups.first(where: { $0.id == activeGroupFilter }) {
            pool = g.assets
        } else {
            pool = eligibleGroups.flatMap(\.assets)
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return pool }
        return pool.filter { $0.name.lowercased().contains(q) }
    }

    private let columns = [GridItem(.adaptive(minimum: 76, maximum: 88), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(multiSelectMode ? "Whitelist Items — \(slot.name)" : "Pick \(slot.name)")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if multiSelectMode {
                    Text(whitelistedAssetIDs.isEmpty ? "All (\(eligibleGroups.flatMap(\.assets).count))" : "\(whitelistedAssetIDs.count) selected")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(whitelistedAssetIDs.isEmpty ? .secondary : Color.accentColor)
                    if !whitelistedAssetIDs.isEmpty {
                        Button("Clear (Use All)") {
                            whitelistedAssetIDs = []
                            onCommit()
                        }
                        .controlSize(.small)
                    }
                    Button("Select Visible") {
                        let visibleIDs = visibleAssets.prefix(50).map(\.id)
                        var set = Set(whitelistedAssetIDs)
                        for id in visibleIDs { set.insert(id) }
                        whitelistedAssetIDs = Array(set)
                        onCommit()
                    }
                    .controlSize(.small)
                } else {
                    Button("None") {
                        selectedAssetID = nil
                        onCommit()
                    }
                    .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
                TextField("Search \(slot.name) by name (e.g. Corgi, Golden, 001)…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if eligibleGroups.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        filterPill(title: "All (\(eligibleGroups.reduce(0) { $0 + $1.assets.count }))", id: "__ALL__")
                        ForEach(eligibleGroups) { grp in
                            filterPill(title: "\(grp.name) (\(grp.assets.count))", id: grp.id)
                        }
                    }
                }
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(visibleAssets) { asset in
                        let isChosen = multiSelectMode
                            ? whitelistedAssetIDs.contains(asset.id)
                            : (selectedAssetID == asset.id)
                        Button {
                            if multiSelectMode {
                                if let idx = whitelistedAssetIDs.firstIndex(of: asset.id) {
                                    whitelistedAssetIDs.remove(at: idx)
                                } else {
                                    whitelistedAssetIDs.append(asset.id)
                                }
                            } else {
                                if let g = eligibleGroups.first(where: { $0.assets.contains(asset) }) {
                                    selectedGroupID = g.id
                                }
                                selectedAssetID = asset.id
                            }
                            onCommit()
                        } label: {
                            VStack(spacing: 3) {
                                ZStack(alignment: .topTrailing) {
                                    ClipartAsyncThumbView(url: asset.url, size: 68)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(isChosen ? Color.accentColor : Color.white.opacity(0.08),
                                                              lineWidth: isChosen ? 2 : 1)
                                        )
                                    if isChosen {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Color.accentColor)
                                            .background(Circle().fill(Color.black.opacity(0.75)))
                                            .padding(3)
                                    }
                                }
                                Text(asset.name)
                                    .font(.system(size: 9))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(isChosen ? .primary : .secondary)
                                    .frame(width: 74, height: 24, alignment: .top)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 300)
        }
        .padding(12)
        .frame(width: 480)
        .onAppear {
            if !slot.isCatalogBucket && eligibleGroups.count > 1 && eligibleGroups.contains(where: { $0.id == selectedGroupID }) {
                activeGroupFilter = selectedGroupID
            } else {
                activeGroupFilter = "__ALL__"
            }
        }
    }

    private func filterPill(title: String, id: String) -> some View {
        let active = activeGroupFilter == id
        return Button(title) { activeGroupFilter = id }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: active ? .semibold : .regular))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(active ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.07), in: Capsule())
    }
}
