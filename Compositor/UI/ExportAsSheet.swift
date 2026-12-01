import SwiftUI
import UniformTypeIdentifiers

/// File › Export As…: the flattened canvas, or frame timelines driving it, sized and previewed as written.
struct ExportAsSheet: View {
    let raster: ExportRaster
    /// The same flattened at 16 bits a channel, when the document has a 16-bit layer to keep.
    let deepRaster: ExportRaster?
    /// The same flattened in half floats, when the document has an HDR layer: what an EXR is written from, the only
    /// format offered that keeps light brighter than white. Without one, EXR isn't offered.
    let hdrRaster: ExportRaster?
    /// The document's layers, which Channel Pack and GIF read; without it, neither is offered.
    let snapshot: ProjectSnapshot?
    private var formats: [ExportFormat] {
        ExportFormat.allCases.filter { ($0 != .exr || hdrRaster != nil) && (($0 != .channelPack && $0 != .gif && $0 != .psd) || snapshot != nil) }
    }
    let session: EditorSession
    let finish: ((data: Data, format: ExportFormat)?) -> Void
    @State private var format: ExportFormat
    @State private var options: JPEGOptions
    @State private var gifOptions: GIFExportOptions
    @State private var width: Int
    @State private var height: Int
    /// Channel Pack's red, green, blue and alpha, in that order.
    @State private var channels: [ChannelPack.Source]
    /// Each document's last Channel Pack choices, while the app is open.
    @MainActor private static var channelChoices: [UUID: [ChannelPack.Source]] = [:]
    /// JPEG's quality from the last export, which the next one starts from.
    private static let qualityKey = "jpegExportQuality"

    init(raster: ExportRaster, deepRaster: ExportRaster? = nil, hdrRaster: ExportRaster? = nil, snapshot: ProjectSnapshot? = nil,
         session: EditorSession, format: ExportFormat, podPreset: Bool = false, finish: @escaping ((data: Data, format: ExportFormat)?) -> Void) {
        self.raster = raster
        self.snapshot = snapshot
        self.deepRaster = deepRaster
        self.hdrRaster = hdrRaster
        let layers = snapshot?.manifest.layers ?? []
        let remembered = snapshot.flatMap { Self.channelChoices[$0.manifest.documentID] }?
            .filter { if case .layer(let id) = $0 { layers.contains { $0.id == id } } else { true } }
        _channels = State(initialValue: remembered?.count == 4 ? remembered!
                          : ChannelPack.Channel.allCases.map { ChannelPack.defaultSource(for: $0, in: layers) })
        self.session = session
        self.finish = finish
        var start = JPEGOptions()
        if let saved = UserDefaults.standard.object(forKey: Self.qualityKey) as? Double, saved.isFinite {
            start.quality = min(1, max(0, saved))
        }
        let resolvedFormat: ExportFormat = (format == .exr && hdrRaster == nil) || ((format == .channelPack || format == .psd) && snapshot == nil) ? .png : format
        _options = State(initialValue: start)
        _gifOptions = State(initialValue: GIFExportOptions())
        _format = State(initialValue: resolvedFormat)
        _width = State(initialValue: raster.image.width)
        _height = State(initialValue: raster.image.height)
        _exportDPI = State(initialValue: podPreset ? 300 : (raster.resolution > 0 ? raster.resolution : 72))
        let startCMYK = podPreset && (resolvedFormat == .tiff || resolvedFormat == .pdf || resolvedFormat == .jpeg)
        _cmyk = State(initialValue: startCMYK)
        _podCMYK = State(initialValue: PODCMYKOptions(tacLimit: podPreset ? session.tacLimit : nil, lockPureBlack: podPreset))
    }

    /// What's written depends on these; a change makes a new preview.
    struct Settings: Equatable {
        var format: ExportFormat
        var options: JPEGOptions
        var gifOptions: GIFExportOptions
        var width: Int
        var height: Int
        var exportDPI: Double
        var sixteenBit: Bool
        /// In this CMYK profile's inks, for print (JPEG, TIFF and PDF); nil for RGB.
        var cmyk: CMYKProfile?
        var podCMYK: PODCMYKOptions = PODCMYKOptions()
        var alphaMode: PODAlphaMode = .smooth
        var halftoneLPI: Double = 45
        /// Channel Pack's sources; empty for the other formats.
        var channels: [ChannelPack.Source] = []
    }
    struct Encoded {
        let id = UUID()
        let settings: Settings
        let data: Data
        let preview: CGImage
        var durations: [TimeInterval] = []
    }
    private var settings: Settings {
        Settings(format: format, options: options, gifOptions: gifOptions, width: width, height: height,
                 exportDPI: takesDPI ? exportDPI : raster.resolution,
                 sixteenBit: sixteenBit && format == .png && alphaMode == .smooth && deepRaster != nil,
                 cmyk: cmyk && takesCMYK ? profile : nil,
                 podCMYK: cmyk && takesCMYK ? podCMYK : PODCMYKOptions(),
                 alphaMode: format == .png ? alphaMode : .smooth,
                 halftoneLPI: format == .png && alphaMode == .halftone45 ? halftoneLPI : 45,
                 channels: format == .channelPack ? channels : [])
    }
    /// The formats that can be written in a printer's inks.
    private var takesCMYK: Bool { format == .jpeg || format == .tiff || format == .pdf }
    /// The formats that embed print DPI metadata or PDF page sizing.
    private var takesDPI: Bool { format == .png || format == .jpeg || format == .tiff || format == .pdf }
    /// CMYK for print: off by default unless opened via Export Print / POD.
    @State private var cmyk: Bool
    /// Output print resolution in DPI.
    @State private var exportDPI: Double
    /// Press TAC cap & pure-K black lock options for CMYK exports.
    @State private var podCMYK: PODCMYKOptions
    /// DTG/DTF alpha handling for PNG exports.
    @State private var alphaMode: PODAlphaMode = .smooth
    /// Halftone screen frequency in lines per inch when `alphaMode == .halftone45`.
    @State private var halftoneLPI: Double = 45
    /// Live pre-flight metrics for the current export settings.
    @State private var preflight: PODPreflightReport?
    /// The CMYK profile, as View › CMYK › Profile sets it.
    private var profile: CMYKProfile? { session.proofProfile ?? CMYK.chosen }
    /// A PNG at 16 bits a channel: off by default, it's about twice the size.
    @State private var sixteenBit = false
    @State private var result: Encoded?
    @State private var error: String?
    @State private var gifProgress: (completed: Int, total: Int)?
    @State private var gifPreviewImage: CGImage?
    @State private var gifPreviewIndex = 0
    @State private var isGIFPreviewPlaying = true
    private var isReady: Bool { result?.settings == settings && error == nil }
    /// The preview's zoom, 1 being 100%; nil fits the whole image.
    @State private var zoom: Double?
    @Environment(\.displayScale) private var displayScale
    private var shownZoom: Double {
        zoom ?? JPEGPreview.fitZoom(width: width, height: height, in: JPEGPreview.frame, displayScale: displayScale)
    }

    var body: some View { sheet.roundedControls().panelSurface() }
    @ViewBuilder private var sheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Export As").font(.title2.bold()).modifier(PanelTitleColor())
                Spacer()
                if format == .gif, let result, result.durations.count > 1 {
                    Button {
                        if !isGIFPreviewPlaying, gifPreviewIndex == result.durations.count - 1, !gifOptions.loopsForever {
                            gifPreviewIndex = 0
                            gifPreviewImage = result.preview
                        }
                        isGIFPreviewPlaying.toggle()
                    } label: { Image(systemName: isGIFPreviewPlaying ? "pause.fill" : "play.fill").foregroundStyle(.white) }
                        .disabled(!isReady)
                        .help(isGIFPreviewPlaying ? "Pause the animation preview." : "Play the animation preview.")
                        .accessibilityLabel(isGIFPreviewPlaying ? "Pause animation preview" : "Play animation preview")
                }
                Button("Fit") { zoom = nil }.disabled(zoom == nil)
                    .help("Show the whole image (⌘0)")
                Button { zoomBy(1) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(JPEGPreview.step(from: shownZoom, in: 1) == nil)
                    .help("Zoom in (⌘+), now \(percent). At 100% each pixel of the export is one pixel of the screen")
                Button { zoomBy(-1) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(JPEGPreview.step(from: shownZoom, in: -1) == nil)
                    .help("Zoom out (⌘−), now \(percent)")
            }
            .padding(.bottom, -8)
            ZStack {
                Color(white: 0.12)
                if let result {
                    JPEGPreview(image: result.settings.format == .gif ? gifPreviewImage ?? result.preview : result.preview,
                                pixelWidth: result.settings.width, pixelHeight: result.settings.height, zoom: $zoom)
                }
                if !isReady && error == nil {
                    ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
            }.frame(width: JPEGPreview.frame.width, height: JPEGPreview.frame.height).clipped()
                .help("Enabled masks apply here, as on the canvas. Drag or scroll to move around; double-click switches between Fit and 100%.")
            if takesDPI, let preflight {
                preflightBanner(preflight)
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Format")
                    // The everyday formats side by side, JPEG first; the rest (PDF, and EXR with an HDR layer) in a menu beside them,
                    // which takes the chosen one's name.
                    HStack(spacing: 12) {
                        let primaryFormats: [ExportFormat] = snapshot != nil ? [.jpeg, .png, .psd] : [.jpeg, .png]
                        CompositorSegmentedPicker("Format", selection: $format,
                                                 options: primaryFormats) {
                            Text($0.rawValue)
                        }.fixedSize()
                        moreFormats
                    }
                }
                // A Photoshop file keeps every layer as it is, at the document's size.
                if format != .psd {
                GridRow {
                    Text("Size")
                    HStack(spacing: 6) {
                        sizeField(width, set: setWidth).help("Width in pixels; the height follows, keeping the proportions")
                        Text("×").foregroundStyle(.secondary)
                        sizeField(height, set: setHeight).help("Height in pixels; the width follows, keeping the proportions")
                        Text("px").foregroundStyle(.secondary)
                        Menu("\(scalePercent)%") {
                            ForEach([25, 50, 75, 100, 200], id: \.self) { percent in
                                Button("\(percent)%") { setScale(Double(percent) / 100) }
                            }
                        }
                        .fixedSize().help("Scale the export: the document stays as it is")
                        if takesDPI {
                            Text("·").foregroundStyle(.secondary)
                            Menu("\(Int(exportDPI.rounded())) DPI") {
                                let docDPI = raster.resolution > 0 ? raster.resolution : 72
                                if !PODPrint.dpiPresets.contains(where: { abs($0 - docDPI) < 0.5 }) {
                                    Toggle("Document (\(Int(docDPI.rounded())) DPI)", isOn: Binding(
                                        get: { abs(exportDPI - docDPI) < 0.5 },
                                        set: { if $0 { exportDPI = docDPI } }))
                                    Divider()
                                }
                                ForEach(PODPrint.dpiPresets, id: \.self) { dpi in
                                    Toggle("\(Int(dpi)) DPI\(dpi == 300 ? " (POD Print)" : "")", isOn: Binding(
                                        get: { abs(exportDPI - dpi) < 0.5 },
                                        set: { if $0 { exportDPI = dpi } }))
                                }
                            }
                            .fixedSize()
                            .help("Print resolution metadata stamped into the exported file (300 DPI recommended for POD/offset)")
                        }
                    }
                }
                }
                if format == .psd, let notes = snapshot.flatMap({ PSDWriter.summary(PSDWriter.notes(for: $0)) }) {
                    GridRow {
                        Text("Changes")
                        Text(notes).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 420, alignment: .leading)
                    }
                }
                if format == .jpeg {
                    GridRow {
                        Text("Quality")
                        HStack {
                            AppSlider(value: $options.quality, in: 0...1, step: 0.01).frame(width: 300)
                            Text("\(Int((options.quality * 100).rounded()))%").monospacedDigit().frame(width: 45, alignment: .trailing)
                        }
                    }
                }
                if format == .png {
                    GridRow {
                        Text("DTG / DTF")
                        HStack(spacing: 10) {
                            Menu(alphaMode.rawValue) {
                                ForEach(PODAlphaMode.allCases) { mode in
                                    Toggle(mode.rawValue, isOn: Binding(
                                        get: { alphaMode == mode },
                                        set: { if $0 { alphaMode = mode } }))
                                }
                            }
                            .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                            .help("Handle semi-transparent pixels for garment printing: Hard Edge removes white-underbase halos; 45° Halftone converts soft glows into crisp dots")
                            if alphaMode == .halftone45 {
                                Menu("\(Int(halftoneLPI)) LPI") {
                                    ForEach(PODPrint.halftoneLPIPresets, id: \.self) { lpi in
                                        Toggle("\(Int(lpi)) LPI", isOn: Binding(
                                            get: { abs(halftoneLPI - lpi) < 0.5 },
                                            set: { if $0 { halftoneLPI = lpi } }))
                                    }
                                }
                                .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                                .help("Halftone dot screen frequency (45 LPI is the standard balance for DTG/DTF dark garments)")
                            }
                        }
                    }
                }
                if format == .png, deepRaster != nil, alphaMode == .smooth {
                    GridRow {
                        Text("Depth")
                        Toggle("16 bits per channel", isOn: $sixteenBit)
                            .toggleStyle(.checkbox)
                            .help("Keep the 16-bit layers' full precision, in a file about twice the size")
                    }
                }
                if takesCMYK {
                    GridRow {
                        Text("Color")
                        HStack(spacing: 10) {
                            colorMenu
                            if cmyk {
                                Menu(profile.map { PODPrint.shortProfileName($0.name) } ?? "Choose Profile") {
                                    let current = profile
                                    ForEach(CMYK.installed()) { item in
                                        Toggle(item.name, isOn: Binding(
                                            get: { current?.name == item.name },
                                            set: { if $0 { session.proofProfile = item } }))
                                    }
                                    Divider()
                                    Button("Load Profile…") { loadProfile() }
                                }
                                .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                                .help("CMYK ICC profile embedded into the exported print file")
                            }
                        }
                    }
                }
                if takesCMYK && cmyk {
                    GridRow {
                        Text("Ink Limit")
                        HStack(spacing: 12) {
                            Menu(podCMYK.tacLimit.map { "TAC ≤ \($0)%" } ?? "TAC: Profile Default") {
                                Toggle("Profile Default", isOn: Binding(
                                    get: { podCMYK.tacLimit == nil },
                                    set: { if $0 { podCMYK.tacLimit = nil } }))
                                Divider()
                                ForEach(PODPrint.tacLimitPresets, id: \.self) { limit in
                                    Toggle("Cap at \(limit)%", isOn: Binding(
                                        get: { podCMYK.tacLimit == limit },
                                        set: { if $0 { podCMYK.tacLimit = limit } }))
                                }
                            }
                            .menuStyle(.button).buttonStyle(.bordered).fixedSize()
                            .help("Cap Total Area Coverage (C+M+Y+K) to prevent ink bleed and drying issues on press")
                            Toggle("Lock Pure Black (100% K)", isOn: $podCMYK.lockPureBlack)
                                .help("Force near-black text and shadows to pure K ink (0/0/0/100) for razor-sharp registration")
                        }
                    }
                }
                if format == .channelPack {
                    ForEach(Array(ChannelPack.Channel.allCases.enumerated()), id: \.offset) { index, channel in
                        GridRow {
                            Text(channel.rawValue)
                            channelPicker(index, channel: channel)
                        }
                    }
                }
                if format == .pdf {
                    GridRow {
                        Text("Page")
                        Text(pageSize).foregroundStyle(.secondary)
                    }
                }
                if format == .gif {
                    GridRow {
                        Text("Loop")
                        CompositorSegmentedPicker("Loop", selection: $gifOptions.loopsForever,
                                                 options: [true, false]) {
                            $0 ? Text("Forever") : Text("Once")
                        }.fixedSize()
                            .disabled(!gifHasAnimation)
                    }
                    GridRow {
                        Text("Transparency")
                        Toggle("Keep transparent areas", isOn: $gifOptions.keepsTransparency)
                            .toggleStyle(.checkbox)
                            .help("GIF keeps fully transparent or opaque pixels; soft edges use a 50% threshold.")
                    }
                    GridRow {
                        Text("Frames")
                        Text(gifSummary).foregroundStyle(.secondary)
                    }
                }
                // JPEG has no transparency, and a PDF's page shows through it, so both fill it with a color.
                if format == .jpeg || format == .pdf || (format == .tiff && cmyk) || (format == .gif && !gifOptions.keepsTransparency) {
                    GridRow {
                        Text("Background")
                        DialogColorSwatch(title: "Export Background", color: format == .gif ? gifMatte : matte, session: session)
                            .help("Color that fills transparent areas")
                    }
                }
            }
            HStack(spacing: 12) {
                Text(exportFooterSummary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if isReady, let result {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(result.data.count), countStyle: .file)).monospacedDigit()
                } else if error == nil {
                    Text(format == .gif ? gifProgress.map { "Encoding frame \(min($0.completed + 1, $0.total)) of \($0.total)…" } ?? "Updating…" : "Updating…")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Button("Cancel") { DialogColorSwatch.closePicker(session); finish(nil) }.configuredNativeShortcut(.escape)
                Button("Export…") {
                    DialogColorSwatch.closePicker(session)
                    if format == .jpeg { UserDefaults.standard.set(options.quality, forKey: Self.qualityKey) }
                    if format == .channelPack, let snapshot { Self.channelChoices[snapshot.manifest.documentID] = channels }
                    if let result { finish((result.data, result.settings.format)) }
                }
                    .configuredNativeShortcut(.return)
                    .disabled(!isReady)
            }
            if let error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).frame(maxWidth: JPEGPreview.frame.width, alignment: .leading) }
        }
        .padding(24)
        .onAppear {
            setScale(Double(width) / Double(raster.image.width))
            session.previewZoom = { command in
                switch command {
                case .zoomIn: zoomBy(1)
                case .zoomOut: zoomBy(-1)
                case .fit: zoom = nil
                case .actual: zoom = 1
                }
            }
        }
        .onDisappear { session.previewZoom = nil }
        .onChange(of: format) { setScale(Double(width) / Double(raster.image.width)) }
        .task(id: settings) {
            let requested = settings
            error = nil
            gifProgress = nil
            do {
                try await Task.sleep(for: .milliseconds(200))
                if requested.format == .gif, let snapshot {
                    let encoded = try await GIFExporter.shared.encode(snapshot, width: requested.width, height: requested.height,
                        options: requested.gifOptions) { completed, total in
                            await MainActor.run {
                                if settings == requested { gifProgress = (completed, total) }
                            }
                        }
                    try Task.checkCancellation()
                    gifPreviewIndex = 0
                    gifPreviewImage = encoded.preview
                    isGIFPreviewPlaying = true
                    result = Encoded(settings: requested, data: encoded.data, preview: encoded.preview, durations: encoded.durations)
                    return
                }
                if requested.format == .psd, let snapshot {
                    let written = try await ImageExporter.shared.psdData(snapshot)
                    try Task.checkCancellation()
                    result = Encoded(settings: requested, data: written.data, preview: written.preview)
                    return
                }
                if requested.format == .channelPack, let snapshot {
                    let packed = try await ImageExporter.shared.channelPack(snapshot, sources: requested.channels,
                                                                            width: requested.width, height: requested.height)
                    try Task.checkCancellation()
                    result = Encoded(settings: requested, data: packed.data, preview: packed.preview)
                    return
                }
                let source = requested.format == .exr ? hdrRaster ?? raster : requested.sixteenBit ? deepRaster ?? raster : raster
                var sized = try await ImageExporter.shared.resized(source, width: requested.width, height: requested.height)
                if takesDPI { sized.resolution = requested.exportDPI }
                let data: Data, preview: CGImage
                switch requested.format {
                case .jpeg:
                    let encoded = try await ImageExporter.shared.jpeg(sized, options: requested.options, cmyk: requested.cmyk, podCMYK: requested.podCMYK)
                    (data, preview) = (encoded.data, encoded.preview)
                case .tiff:
                    let matte = CGColor(srgbRed: requested.options.red, green: requested.options.green, blue: requested.options.blue, alpha: 1)
                    (data, preview) = try await ImageExporter.shared.tiffData(sized, cmyk: requested.cmyk, matte: matte, podCMYK: requested.podCMYK)
                case .png:
                    (data, preview) = try await ImageExporter.shared.pngData(sized, alphaMode: requested.alphaMode, halftoneLPI: requested.halftoneLPI)
                case .channelPack:
                    (data, preview) = (try await ImageExporter.shared.pngData(sized), sized.image)
                // Shown as everything is, brighter than white as white.
                case .exr: (data, preview) = (try await ImageExporter.shared.exrData(sized), try DeepLayer.dithered(sized.image))
                case .pdf:
                    let background = CGColor(srgbRed: requested.options.red, green: requested.options.green,
                                             blue: requested.options.blue, alpha: 1)
                    data = try await ImageExporter.shared.pdfData(sized, background: background, cmyk: requested.cmyk, podCMYK: requested.podCMYK)
                    if let cmyk = requested.cmyk {
                        preview = try PODPrint.convertCMYK(sized.image, to: cmyk, over: background, options: requested.podCMYK)
                    } else {
                        preview = try await ImageExporter.shared.flattened(sized, over: background)
                    }
                case .gif, .psd: return
                }
                try Task.checkCancellation()
                result = Encoded(settings: requested, data: data, preview: preview)
            } catch is CancellationError {
                // A newer setting superseded this preview.
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
        .task(id: PreflightRequest(profileName: profile?.name, tacLimit: podCMYK.tacLimit ?? session.tacLimit,
                                   alphaMode: format == .png ? alphaMode : .smooth,
                                   red: options.red, green: options.green, blue: options.blue)) {
            guard takesDPI else { return }
            let image = raster.image
            let activeProfile = profile
            let limit = podCMYK.tacLimit ?? session.tacLimit
            let matteColor = CGColor(srgbRed: options.red, green: options.green, blue: options.blue, alpha: 1)
            let mode = format == .png ? alphaMode : .smooth
            let dpi = exportDPI
            let lpi = halftoneLPI
            let report = await Task.detached(priority: .utility) {
                let inspected = (try? PODPrint.applyAlphaMode(image, mode: mode, dpi: dpi, lpi: lpi)) ?? image
                return PODPrint.analyze(inspected, profile: activeProfile, tacLimit: limit, matte: matteColor)
            }.value
            if !Task.isCancelled { preflight = report }
        }
        .task(id: GIFPreviewRequest(resultID: result?.id, isPlaying: isGIFPreviewPlaying, isReady: isReady)) {
            guard isReady, isGIFPreviewPlaying, let result, result.settings.format == .gif,
                  result.durations.count > 1 else { return }
            do {
                try await GIFPreviewPlayback.play(durations: result.durations, startingAt: gifPreviewIndex,
                                                   loops: result.settings.gifOptions.loopsForever) { index in
                    let image = try await GIFExporter.shared.preview(result.data, index: index)
                    try Task.checkCancellation()
                    gifPreviewIndex = index
                    gifPreviewImage = image
                }
                isGIFPreviewPlaying = false
            } catch is CancellationError {
                // A setting changed, playback paused, or the dialog closed.
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private struct GIFPreviewRequest: Equatable {
        let resultID: UUID?
        let isPlaying: Bool
        let isReady: Bool
    }
    private var gifSchedule: GIFExportSchedule? { snapshot.flatMap { try? GIFExportSchedule($0, options: gifOptions) } }
    private var gifHasAnimation: Bool {
        guard let snapshot else { return false }
        return snapshot.gifExportLayers.contains { (snapshot.animations[$0.id]?.frames.count ?? 0) > 1 }
    }
    private var gifSummary: String {
        guard !(snapshot?.gifExportLayers ?? []).isEmpty else { return "1 frame · Still canvas" }
        guard let schedule = gifSchedule else { return "—" }
        let count = "\(schedule.frames.count) \(schedule.frames.count == 1 ? "frame" : "frames")"
        let durations = schedule.durations
        return "\(count) · \(durations.reduce(0, +).formatted(.number.precision(.fractionLength(0...2)))) s"
    }

    /// RGB or CMYK: one small menu, as few need CMYK. The profile CMYK goes through is View › CMYK › Profile's, named in
    /// the line under the settings.
    private var colorMenu: some View {
        Menu(cmyk ? "CMYK" : "RGB") {
            Toggle("RGB", isOn: Binding(get: { !cmyk }, set: { if $0 { cmyk = false } }))
            Toggle("CMYK", isOn: Binding(get: { cmyk }, set: { if $0 { cmyk = true } }))
        }
        .menuStyle(.button).buttonStyle(.bordered).fixedSize()
        .help("CMYK writes a printer's inks through the profile in View › CMYK › Profile")
    }

    private func loadProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icc") ?? .data, UTType(filenameExtension: "icm") ?? .data]
        panel.message = "Choose a CMYK ICC profile, such as the one your printer gave you"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { session.proofProfile = try CMYK.load(url) }
        catch { self.error = error.localizedDescription }
    }

    /// Animation formats, TIFF, PDF, and EXR with an HDR layer: a menu beside PNG and JPEG, blue with the chosen one's name while it's chosen,
    /// as the selected segment beside it would be.
    @ViewBuilder private var moreFormats: some View {
        let others = formats.filter { $0 != .png && $0 != .jpeg && $0 != .psd }
        let chosen = others.contains(format)
        let menu = Menu {
            Picker("More formats", selection: $format) {
                ForEach(others, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Text(chosen ? format.rawValue : "More")
        }
        .menuStyle(.button).fixedSize()
        .help("Other formats: TIFF, PDF and GIF\(others.contains(.exr) ? ", EXR to keep light brighter than white" : ""), Channel Pack for game textures, and PSD to keep the layers for Photoshop")
        if chosen { menu.buttonStyle(.borderedProminent) } else { menu.buttonStyle(.bordered) }
    }

    /// A channel's source: one of the document's layers or groups, top first, or solid black or white.
    private func channelPicker(_ index: Int, channel: ChannelPack.Channel) -> some View {
        let layers = snapshot?.manifest.layers ?? []
        return Picker(channel.rawValue, selection: $channels[index]) {
            Text("Black").tag(ChannelPack.Source.black)
            Text("White").tag(ChannelPack.Source.white)
            Divider()
            ForEach(layers.reversed().filter { $0.adjustment == nil }, id: \.id) { layer in
                Text(layer.name).tag(ChannelPack.Source.layer(layer.id))
            }
        }
        .labelsHidden().frame(width: 260)
        .help("What fills the \(channel.rawValue.lowercased()) channel: a layer or group read as grayscale, or solid black or white")
    }

    private func sizeField(_ value: Int, set: @escaping (Int) -> Void) -> some View {
        TextField("", value: Binding(get: { value }, set: set), format: .number.grouping(.never))
            .frame(width: 64).multilineTextAlignment(.trailing)
    }
    /// Both sides follow one, keeping the canvas's proportions, within the export limits.
    private func setWidth(_ value: Int) { setScale(Double(value) / Double(raster.image.width)) }
    private func setHeight(_ value: Int) { setScale(Double(value) / Double(raster.image.height)) }
    private func setScale(_ scale: Double) {
        let maximumSide = DocumentLimits.maxSide
        let largest = min(Double(maximumSide) / Double(max(raster.image.width, raster.image.height)),
                          (Double(DocumentLimits.maxSurfacePixels) / Double(raster.image.width * raster.image.height)).squareRoot())
        let clamped = min(largest, max(0.01, scale.isFinite ? scale : 1))
        width = max(1, Int((Double(raster.image.width) * clamped).rounded()))
        height = max(1, Int((Double(raster.image.height) * clamped).rounded()))
    }
    private var scalePercent: Int { Int((Double(width) / Double(raster.image.width) * 100).rounded()) }
    /// The PDF page: the export's pixels at the document's resolution.
    private struct PreflightRequest: Equatable {
        let profileName: String?
        let tacLimit: Int
        let alphaMode: PODAlphaMode
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
    }

    private func preflightBanner(_ report: PODPreflightReport) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checklist")
                .foregroundStyle(.secondary)
            preflightPill(
                label: "Out-of-Gamut",
                value: String(format: "%.1f%%", report.outOfGamutPercent),
                color: report.hasGamutWarning ? .orange : .green
            )
            preflightPill(
                label: "Max TAC",
                value: String(format: "%.0f%%", report.maxTACPercent),
                color: report.hasTACHazard ? .red : .green
            )
            preflightPill(
                label: "DTG Semi-α",
                value: String(format: "%.1f%%", report.semiAlphaPercent),
                color: report.hasAlphaHazard ? .pink : .green
            )
            Spacer()
            Text(profile.map { PODPrint.shortProfileName($0.name) } ?? "No ICC")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11).monospacedDigit())
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: JPEGPreview.frame.width)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func preflightPill(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold)
        }
    }

    private var exportFooterSummary: String {
        switch format {
        case .psd: return "Layers, folders and masks kept · sRGB"
        case .channelPack: return "Each channel from a layer, read as grayscale · PNG"
        case .gif: return "Up to 256 colors · sRGB"
        case .exr: return "Brighter than white kept · Transparency kept"
        case .png:
            let dpi = "\(Int(exportDPI.rounded())) DPI"
            switch alphaMode {
            case .smooth: return "Transparency kept · \(dpi) · sRGB"
            case .hardEdge: return "DTG Hard Edge · \(dpi) · sRGB"
            case .halftone45: return "DTG 45° Halftone (\(Int(halftoneLPI)) LPI) · \(dpi) · sRGB"
            }
        case .jpeg, .tiff, .pdf:
            let dpi = "\(Int(exportDPI.rounded())) DPI"
            if cmyk {
                let name = profile.map { PODPrint.shortProfileName($0.name) } ?? "No profile"
                let tac = podCMYK.tacLimit.map { " · TAC ≤ \($0)%" } ?? ""
                return "CMYK – \(name) · \(dpi)\(tac)"
            }
            return format == .tiff ? "Transparency kept · \(dpi) · sRGB" : "\(dpi) · sRGB"
        }
    }

    private var pageSize: String {
        let dpi = exportDPI > 0 ? exportDPI : 72
        let inches = { (pixels: Int) in (Double(pixels) / dpi).formatted(.number.precision(.fractionLength(0...2))) }
        return "\(inches(width)) × \(inches(height)) in at \(Int(dpi.rounded())) DPI"
    }
    private var percent: String { "\(Int((shownZoom * 100).rounded()))%" }
    private func zoomBy(_ direction: Int) {
        if let next = JPEGPreview.step(from: shownZoom, in: direction) { zoom = next }
    }
    private var matte: Binding<PaletteColor> {
        Binding(get: { PaletteColor(red: options.red, green: options.green, blue: options.blue) },
                set: { options.red = $0.red; options.green = $0.green; options.blue = $0.blue })
    }
    private var gifMatte: Binding<PaletteColor> {
        Binding(get: { PaletteColor(red: gifOptions.red, green: gifOptions.green, blue: gifOptions.blue) },
                set: { gifOptions.red = $0.red; gifOptions.green = $0.green; gifOptions.blue = $0.blue })
    }
}

/// The export, fitted or zoomed (1 is 100%: one image pixel per screen pixel, as the canvas counts it), where it
/// can be dragged or scrolled around. Double-click switches between Fit and 100%.
struct JPEGPreview: View {
    static let frame = CGSize(width: 560, height: 330)
    static let steps: [Double] = [0.25, 0.5, 1, 2, 4, 8]
    let image: CGImage
    /// The exported image's size, which the preview may have been decoded smaller than.
    let pixelWidth: Int
    let pixelHeight: Int
    @Binding var zoom: Double?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var position = ScrollPosition()
    @State private var offset = CGPoint.zero
    @State private var dragStart: CGPoint?

    /// The zoom at which the whole image fits `frame`.
    static func fitZoom(width: Int, height: Int, in frame: CGSize, displayScale: CGFloat) -> Double {
        let points = CGSize(width: CGFloat(width) / max(1, displayScale), height: CGFloat(height) / max(1, displayScale))
        return Double(min(frame.width / points.width, frame.height / points.height))
    }
    /// The next zoom step past `zoom` in `direction` (1 in, −1 out), or nil at the end.
    static func step(from zoom: Double, in direction: Int) -> Double? {
        direction > 0 ? steps.first { $0 > zoom * 1.001 } : steps.last { $0 < zoom * 0.999 }
    }

    var body: some View {
        GeometryReader { geometry in
            if let zoom {
                let size = shownSize(zoom)
                ScrollView([.horizontal, .vertical]) {
                    // Nearest-neighbor from 100% up, so each pixel of the JPEG and its artifacts shows as it is.
                    Image(decorative: image, scale: 1).resizable().interpolation(zoom >= 1 ? .none : .high)
                        .frame(width: size.width, height: size.height)
                        .background { checkerboard }
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                }
                .scrollIndicators(.visible)
                .scrollPosition($position)
                .onScrollGeometryChange(for: CGPoint.self, of: { $0.contentOffset }) { _, new in offset = new }
                .gesture(DragGesture(minimumDistance: 1)
                    .onChanged { drag in
                        let start = dragStart ?? offset
                        dragStart = start
                        position.scrollTo(point: CGPoint(x: start.x - drag.translation.width, y: start.y - drag.translation.height))
                    }
                    .onEnded { _ in dragStart = nil })
                .onTapGesture(count: 2) { self.zoom = nil }
                .onAppear { keepCentered(from: nil, to: zoom, in: geometry.size) }
                .onChange(of: zoom) { old, new in keepCentered(from: old, to: new, in: geometry.size) }
                .pointerStyle(dragStart == nil ? .grabIdle : .grabActive)
            } else {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .background { checkerboard }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { self.zoom = 1 }
            }
        }
    }

    /// The canvas's checkerboard behind the image, 10-point squares of two grays, so a transparent PNG shows where its
    /// edges are and what's see-through. A small tile repeated, however far the preview is zoomed.
    private var checkerboard: Image {
        return colorScheme == .light ? Self.lightCheckerboard : Self.darkCheckerboard
    }
    private static let lightCheckerboard = grayCheckerboard(CompositorAppearance.lightCheckerboard)
    private static let darkCheckerboard = grayCheckerboard(CompositorAppearance.darkCheckerboard)

    private static func grayCheckerboard(_ tones: (base: CGFloat, alternate: CGFloat)) -> Image {
        checkerboardTile((NSColor(white: tones.base, alpha: 1), NSColor(white: tones.alternate, alpha: 1)))
    }

    private static func checkerboardTile(_ tones: (base: NSColor, alternate: NSColor)) -> Image {
        let tile = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            tones.base.setFill()
            NSRect(x: 0, y: 0, width: 20, height: 20).fill()
            tones.alternate.setFill()
            NSRect(x: 0, y: 10, width: 10, height: 10).fill()
            NSRect(x: 10, y: 0, width: 10, height: 10).fill()
            return true
        }
        return Image(nsImage: tile).resizable(resizingMode: .tile)
    }

    /// The image's size on screen at `zoom`, in points.
    private func shownSize(_ zoom: Double) -> CGSize {
        CGSize(width: CGFloat(pixelWidth) / max(1, displayScale) * zoom, height: CGFloat(pixelHeight) / max(1, displayScale) * zoom)
    }

    /// Zooming keeps the middle of the view on the same part of the image; coming from Fit, it starts at the center.
    private func keepCentered(from old: Double?, to new: Double?, in view: CGSize) {
        guard let new else { return }
        let size = shownSize(new)
        var middle = CGPoint(x: size.width / 2, y: size.height / 2)
        if let old {
            let before = shownSize(old)
            let fx = before.width > 0 ? (offset.x + min(view.width, before.width) / 2) / before.width : 0.5
            let fy = before.height > 0 ? (offset.y + min(view.height, before.height) / 2) / before.height : 0.5
            middle = CGPoint(x: fx * size.width, y: fy * size.height)
        }
        position.scrollTo(point: CGPoint(x: min(max(0, middle.x - view.width / 2), max(0, size.width - view.width)),
                                         y: min(max(0, middle.y - view.height / 2), max(0, size.height - view.height))))
    }
}
