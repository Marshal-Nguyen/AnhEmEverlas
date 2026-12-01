import Foundation

// MARK: - Integrated Lark Clipart Catalog Browser & NAS → Google Drive Stream Path Resolver

nonisolated struct ClipartCatalogEntry: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let tags: [String]
    let tagart: String
    let detail: String
    let note: String
    let driveURL: String
    let nasPath: String
    let externalHints: [String]
    let previewFileToken: String
    let previewDownloadURL: String
    let previewName: String

    enum CodingKeys: String, CodingKey {
        case id, title, tags, tagart, detail, note
        case driveURL = "drive_url"
        case nasPath = "nas_path"
        case externalHints = "external_hints"
        case previewFileToken = "preview_file_token"
        case previewDownloadURL = "preview_download_url"
        case previewName = "preview_name"
    }

    var primaryTag: String {
        tags.first ?? "Other"
    }
}

nonisolated struct ClipartCatalogSnapshot: Codable, Sendable {
    let syncedAt: Int
    let count: Int
    let items: [ClipartCatalogEntry]

    enum CodingKeys: String, CodingKey {
        case syncedAt = "synced_at"
        case count, items
    }
}

nonisolated enum ClipartCatalogKit {
    static var cacheFileURL: URL {
        ClipartKit.driveCacheRoot.appendingPathComponent("lark_catalog.json")
    }

    static var thumbsDirURL: URL {
        ClipartKit.driveCacheRoot.appendingPathComponent("lark_thumbs", isDirectory: true)
    }

    private static var catalogScriptPath: String {
        let podDir = URL(fileURLWithPath: ClipartKit.driveSyncScriptPath).deletingLastPathComponent()
        return podDir.appendingPathComponent("lark_clipart_catalog.py").path
    }

    /// Loads cached catalog snapshot instantaneously from disk (zero network latency).
    static func loadCachedCatalog() -> ClipartCatalogSnapshot? {
        guard let data = try? Data(contentsOf: cacheFileURL) else { return nil }
        return try? JSONDecoder().decode(ClipartCatalogSnapshot.self, from: data)
    }

    /// Syncs all records from Everlastify's Lark Clipart Base via `pod/lark_clipart_catalog.py --sync`.
    static func syncFromLark() async throws -> ClipartCatalogSnapshot {
        guard FileManager.default.fileExists(atPath: catalogScriptPath) else {
            throw NSError(domain: "ClipartCatalog", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Missing catalog script at \(catalogScriptPath)"])
        }
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let py = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
            process.executableURL = URL(fileURLWithPath: py)
            process.arguments = [catalogScriptPath, "--sync"]
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Lark sync failed"
                throw NSError(domain: "ClipartCatalog", code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: msg])
            }
            guard let snap = loadCachedCatalog() else {
                throw NSError(domain: "ClipartCatalog", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "Synced catalog JSON could not be read."])
            }
            return snap
        }.value
    }

    /// Returns cached preview image URL for a record, or fetches it lazily from Lark API.
    static func fetchPreviewImage(for entry: ClipartCatalogEntry) async -> URL? {
        let fm = FileManager.default
        let ext = (entry.previewName as NSString).pathExtension.isEmpty ? "png" : (entry.previewName as NSString).pathExtension
        let candidate = thumbsDirURL.appendingPathComponent("\(entry.id).\(ext)")
        if fm.fileExists(atPath: candidate.path) { return candidate }
        guard !entry.previewDownloadURL.isEmpty, fm.fileExists(atPath: catalogScriptPath) else { return nil }
        return await Task.detached(priority: .utility) { () -> URL? in
            let process = Process()
            let py = fm.fileExists(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
            process.executableURL = URL(fileURLWithPath: py)
            process.arguments = [catalogScriptPath, "--thumb", entry.id]
            let outPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return nil }
                let out = String(data: (try? outPipe.fileHandleForReading.readToEnd()) ?? Data(), encoding: .utf8) ?? ""
                for line in out.split(separator: "\n") where line.hasPrefix("THUMB ") {
                    let path = String(line.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if fm.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
                }
            } catch {
                return nil
            }
            return nil
        }.value
    }

    /// Maps an Everlastify NAS path (e.g. `\\NASadmin\EVERLASTIFY\AT - 2026\PROJECT DOG\2D SNOOPY DOG`)
    /// directly onto any mounted Google Drive Stream Shared Drive (`AT - 2026/...`), handling macOS NFC/NFD Unicode safely.
    static func resolveMountedDrivePath(from nasPath: String) -> URL? {
        let cleaned = nasPath
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: "/").map(String.init)
        guard let atIdx = parts.firstIndex(where: { $0.caseInsensitiveCompare("AT - 2026") == .orderedSame }) else {
            return nil
        }
        let relSegments = Array(parts[(atIdx + 1)...])
        guard !relSegments.isEmpty else { return nil }

        let fm = FileManager.default
        let accounts = ClipartKit.googleDriveStreamAccounts()
        for acct in accounts {
            let rootSubs = (try? fm.contentsOfDirectory(at: acct.rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for sharedContainer in rootSubs {
                let candidateAT = sharedContainer.appendingPathComponent("AT - 2026", isDirectory: true)
                guard fm.fileExists(atPath: candidateAT.path) else { continue }
                if let resolved = resolveSegments(relSegments, startingAt: candidateAT, fm: fm) {
                    return resolved
                }
            }
        }
        return nil
    }

    /// Resolves path segments case-insensitively and NFC/NFD-insensitively inside a mounted Drive directory.
    private static func resolveSegments(_ segments: [String], startingAt base: URL, fm: FileManager) -> URL? {
        var cur = base
        for seg in segments {
            let direct = cur.appendingPathComponent(seg, isDirectory: true)
            if fm.fileExists(atPath: direct.path) {
                cur = direct
                continue
            }
            let nfd = cur.appendingPathComponent(seg.decomposedStringWithCanonicalMapping, isDirectory: true)
            if fm.fileExists(atPath: nfd.path) {
                cur = nfd
                continue
            }
            // Fast case/diacritic-insensitive fallback within this single directory
            let targetKey = DynamicClipartKit.normalizedKey(seg)
            let children = (try? fm.contentsOfDirectory(at: cur, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            if let hit = children.first(where: { DynamicClipartKit.normalizedKey($0.lastPathComponent) == targetKey }) {
                cur = hit
            } else {
                return nil
            }
        }
        return cur
    }

    /// Resolves any mounted local/Drive Stream external Hair folder hints extracted from `Detail (slide)`.
    static func resolveExternalHints(for entry: ClipartCatalogEntry) -> [(label: String, localURL: URL?, driveURL: String?)] {
        entry.externalHints.map { hint in
            if hint.hasPrefix("http") {
                return (label: "Drive External Folder", localURL: nil, driveURL: hint)
            } else {
                let local = resolveMountedDrivePath(from: hint)
                let label = (hint.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
                return (label: label.isEmpty ? "External Folder" : label, localURL: local, driveURL: nil)
            }
        }
    }
}
