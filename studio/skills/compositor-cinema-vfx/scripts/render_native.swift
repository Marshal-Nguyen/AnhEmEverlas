import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders exact Compositor-compatible Text and Shape PNGs using AppKit/CoreGraphics
// so every text & shape layer stays 100% live-editable with zero visual jump.

struct TextRunColor: Decodable {
    let location: Int
    let length: Int
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
}

struct TextRunFont: Decodable {
    let location: Int
    let length: Int
    let fontName: String
}

struct TextSpec: Decodable {
    let output: String
    let content: String
    let fontName: String
    let fontSize: CGFloat
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alignment: String
    let tracking: CGFloat
    let leading: CGFloat
    let boxWidth: CGFloat?
    let boxHeight: CGFloat?
    let colorRuns: [TextRunColor]?
    let fontRuns: [TextRunFont]?
}

struct ShapeSpec: Decodable {
    let output: String
    let kind: String // Rectangle, Ellipse, Line
    let width: Int
    let height: Int
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let cornerRadius: CGFloat
    let smoothing: Bool?
    let strokeWidth: CGFloat?
    let strokeRed: CGFloat?
    let strokeGreen: CGFloat?
    let strokeBlue: CGFloat?
    let lineWidth: CGFloat?
    let startX: CGFloat?
    let startY: CGFloat?
    let endX: CGFloat?
    let endY: CGFloat?
    let lineStyle: String?
    let lineCap: String?
}

struct RenderJob: Decodable {
    let texts: [TextSpec]
    let shapes: [ShapeSpec]
}

func savePNG(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "render", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed destination \(path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "render", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed finalize \(path)"])
    }
}

func makeContext(width: Int, height: Int) -> CGContext {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.setShouldSmoothFonts(true)
    return ctx
}

func renderText(_ spec: TextSpec) throws -> (Int, Int) {
    let paragraph = NSMutableParagraphStyle()
    switch spec.alignment {
    case "Center": paragraph.alignment = .center
    case "Right": paragraph.alignment = .right
    default: paragraph.alignment = .left
    }
    let lineHeight = spec.leading > 0 ? spec.leading : spec.fontSize * 1.2
    paragraph.minimumLineHeight = lineHeight
    paragraph.maximumLineHeight = lineHeight
    paragraph.lineBreakMode = .byWordWrapping

    let baseFont = NSFont(name: spec.fontName, size: spec.fontSize) ?? NSFont.systemFont(ofSize: spec.fontSize)
    let baseColor = NSColor(srgbRed: spec.red, green: spec.green, blue: spec.blue, alpha: 1)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: baseFont,
        .foregroundColor: baseColor,
        .paragraphStyle: paragraph,
        .kern: spec.tracking,
    ]
    let str = NSMutableAttributedString(string: spec.content, attributes: attrs)
    for r in spec.fontRuns ?? [] {
        if r.location >= 0 && r.location + r.length <= str.length {
            let f = NSFont(name: r.fontName, size: spec.fontSize) ?? baseFont
            str.addAttribute(.font, value: f, range: NSRange(location: r.location, length: r.length))
        }
    }
    for r in spec.colorRuns ?? [] {
        if r.location >= 0 && r.location + r.length <= str.length {
            let c = NSColor(srgbRed: r.red, green: r.green, blue: r.blue, alpha: 1)
            str.addAttribute(.foregroundColor, value: c, range: NSRange(location: r.location, length: r.length))
        }
    }

    let padding: CGFloat = 12
    let boxW: CGFloat
    let boxH: CGFloat
    if let bw = spec.boxWidth, let bh = spec.boxHeight {
        boxW = ceil(bw)
        boxH = ceil(bh)
    } else {
        let measured = str.boundingRect(
            with: CGSize(width: 100_000, height: 100_000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let line = ceil(lineHeight)
        boxW = max(16, ceil(measured.width + padding * 2 + spec.fontSize * 0.1))
        boxH = max(16, ceil(max(measured.height, line) + padding * 2))
    }

    let w = Int(boxW), h = Int(boxH)
    let ctx = makeContext(width: w, height: h)
    // Flip context vertically so y grows downward (matching BrushRaster.context)
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    let storage = NSTextStorage(attributedString: str)
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: max(1, boxW - 2 * padding), height: max(1, boxH - 2 * padding)))
    container.lineFragmentPadding = 0
    storage.addLayoutManager(layout)
    layout.addTextContainer(container)
    let glyphs = layout.glyphRange(for: container)
    layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: padding, y: padding))
    NSGraphicsContext.restoreGraphicsState()

    try savePNG(ctx.makeImage()!, to: spec.output)
    return (w, h)
}

func smoothedRectPath(in rect: CGRect, radius: CGFloat) -> CGPath {
    let r = min(max(0, radius), rect.width / 2, rect.height / 2)
    guard r > 0 else { return CGPath(rect: rect, transform: nil) }
    let smoothing = min(CGFloat(0.6), max(0, min(rect.width, rect.height) / (2 * r) - 1))
    guard smoothing > 0 else {
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }
    let reach = (1 + smoothing) * r
    let angle = smoothing * .pi / 4
    let tangent = r * tan(angle / 2)
    let c = tangent * cos(angle)
    let d = tangent * sin(angle)
    let arcLength = r * sqrt(2) * sin((1 - smoothing) * .pi / 4)
    let b = (reach - arcLength - c - d) / 3
    let a = 2 * b
    let path = CGMutablePath()
    let corners = [
        CGPoint(x: rect.maxX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.maxY),
        CGPoint(x: rect.minX, y: rect.maxY),
        CGPoint(x: rect.minX, y: rect.minY),
    ]
    for (index, corner) in corners.enumerated() {
        let rotation = CGFloat(index) * .pi / 2
        let transform = CGAffineTransform(translationX: corner.x, y: corner.y).rotated(by: rotation)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(transform) }
        let start = point(-reach, 0)
        if index == 0 { path.move(to: start) } else { path.addLine(to: start) }
        path.addCurve(to: point(-reach + a + b + c, d),
                      control1: point(-reach + a, 0), control2: point(-reach + a + b, 0))
        path.addArc(center: CGPoint(x: -r, y: r), radius: r,
                    startAngle: -.pi / 2 + angle, endAngle: -angle, clockwise: false, transform: transform)
        path.addCurve(to: point(0, reach), control1: point(0, reach - a - b), control2: point(0, reach - a))
    }
    path.closeSubpath()
    return path
}

func renderShape(_ spec: ShapeSpec) throws {
    let w = spec.width, h = spec.height
    let ctx = makeContext(width: w, height: h)
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    let rect = CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h))
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let fillColor = CGColor(colorSpace: cs, components: [spec.red, spec.green, spec.blue, 1])!

    if spec.kind == "Line" {
        let lw = spec.lineWidth ?? 2
        let sx = (spec.startX ?? 0) * CGFloat(w)
        let sy = (spec.startY ?? 0.5) * CGFloat(h)
        let ex = (spec.endX ?? 1) * CGFloat(w)
        let ey = (spec.endY ?? 0.5) * CGFloat(h)
        ctx.setStrokeColor(fillColor)
        ctx.setFillColor(fillColor)
        ctx.setLineWidth(lw)
        let style = spec.lineStyle ?? "Solid"
        let cap = spec.lineCap ?? "Round"
        if style == "Dotted" {
            let len = hypot(ex - sx, ey - sy)
            let dx = len > 0 ? (ex - sx) / len : 1
            let dy = len > 0 ? (ey - sy) / len : 0
            let step = lw * 2
            var pos: CGFloat = 0
            while pos <= len {
                let cx = sx + dx * pos
                let cy = sy + dy * pos
                if cap == "Round" {
                    ctx.fillEllipse(in: CGRect(x: cx - lw/2, y: cy - lw/2, width: lw, height: lw))
                } else {
                    ctx.fill(CGRect(x: cx - lw/2, y: cy - lw/2, width: lw, height: lw))
                }
                pos += step
            }
        } else {
            ctx.setLineCap(cap == "Round" ? .round : .square)
            if style == "Dashed" { ctx.setLineDash(phase: 0, lengths: [lw * 3, lw * 2]) }
            else if style == "Long Dash" { ctx.setLineDash(phase: 0, lengths: [lw * 7, lw * 2]) }
            ctx.move(to: CGPoint(x: sx, y: sy))
            ctx.addLine(to: CGPoint(x: ex, y: ey))
            ctx.strokePath()
        }
    } else {
        let path: CGPath
        if spec.kind == "Ellipse" {
            path = CGPath(ellipseIn: rect, transform: nil)
        } else if spec.smoothing == true {
            path = smoothedRectPath(in: rect, radius: spec.cornerRadius)
        } else if spec.cornerRadius > 0 {
            let r = min(spec.cornerRadius, rect.width / 2, rect.height / 2)
            path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        } else {
            path = CGPath(rect: rect, transform: nil)
        }
        ctx.addPath(path)
        ctx.setFillColor(fillColor)
        ctx.fillPath()

        if let sw = spec.strokeWidth, sw > 0,
           let sr = spec.strokeRed, let sg = spec.strokeGreen, let sb = spec.strokeBlue {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(colorSpace: cs, components: [sr, sg, sb, 1])!)
            ctx.setLineWidth(sw * 2)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    try savePNG(ctx.makeImage()!, to: spec.output)
}

let args = CommandLine.arguments
guard args.count >= 2 else { exit(1) }
let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let job = try JSONDecoder().decode(RenderJob.self, from: data)
var sizes: [String: [Int]] = [:]
for t in job.texts {
    let (w, h) = try renderText(t)
    sizes[t.output] = [w, h]
}
for s in job.shapes {
    try renderShape(s)
}
let outData = try JSONSerialization.data(withJSONObject: sizes, options: [])
print(String(data: outData, encoding: .utf8)!)
