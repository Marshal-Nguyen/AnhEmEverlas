import AppKit
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift vision_matte.swift <input.png> <output_mask.png>\n", stderr)
    exit(1)
}

let inURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])

guard let src = CGImageSourceCreateWithURL(inURL as CFURL, nil),
      let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Failed to read input image\n", stderr)
    exit(2)
}

let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
let request = VNGenerateForegroundInstanceMaskRequest()
try handler.perform([request])

guard let result = request.results?.first, !result.allInstances.isEmpty else {
    fputs("No foreground subject detected\n", stderr)
    exit(3)
}

let buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
let ciMask = CIImage(cvPixelBuffer: buffer)
let ciContext = CIContext()
let w = cgImage.width, h = cgImage.height

guard let grayCtx = CGContext(
    data: nil, width: w, height: h,
    bitsPerComponent: 8, bytesPerRow: w,
    space: CGColorSpaceCreateDeviceGray(),
    bitmapInfo: CGImageAlphaInfo.none.rawValue
) else { exit(4) }

let rect = CGRect(x: 0, y: 0, width: w, height: h)
guard let rendered = ciContext.createCGImage(ciMask, from: rect) else { exit(5) }
grayCtx.draw(rendered, in: rect)
guard let finalMask = grayCtx.makeImage() else { exit(6) }

guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(7) }
CGImageDestinationAddImage(dest, finalMask, nil)
guard CGImageDestinationFinalize(dest) else { exit(8) }
print("Wrote Vision neural subject mask: \(w)x\(h) -> \(args[2])")
