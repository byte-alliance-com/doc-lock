// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Turns the icon artwork into a 1024×1024 macOS app icon PNG.
// Usage: swift Scripts/make-icon.swift <artwork.png> <output.png>
//
// The artwork is a rounded-square plate, either on a transparent background or
// on a flat one (such as white). A flat background is cut away: the plate's
// edges and corner radius are measured from the pixels and everything outside
// is made transparent. The plate is then placed on the standard macOS icon
// grid (824 points wide on a 1024 canvas) with a soft drop shadow.
import AppKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 3 else { fail("usage: make-icon.swift <artwork.png> <output.png>") }
let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let data = try? Data(contentsOf: sourceURL),
      let image = NSBitmapImageRep(data: data)?.cgImage else { fail("cannot read \(sourceURL.path)") }

// Decode into a plain RGBA buffer. Row 0 is the top of the image.
let width = image.width, height = image.height
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let buffer = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                             bytesPerRow: width * 4, space: colorSpace,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let raw = buffer.data else { fail("cannot decode artwork") }
buffer.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
let pixels = raw.bindMemory(to: UInt8.self, capacity: width * height * 4)

func pixel(_ x: Int, _ y: Int) -> [Int] {
    let i = (y * width + x) * 4
    return [Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]), Int(pixels[i + 3])]
}

/// The plate in image pixels (top-left origin) and its corner radius, or nil
/// if the artwork already has a transparent background.
func measurePlate() -> (rect: CGRect, radius: CGFloat)? {
    let background = pixel(0, 0)
    guard background[3] > 250 else { return nil }

    // A pixel belongs to the plate when it is clearly not the background.
    // The threshold is high enough to skip soft shadows and glows around it.
    func isPlate(_ x: Int, _ y: Int) -> Bool {
        let p = pixel(x, y)
        return (0..<3).contains { abs(p[$0] - background[$0]) > 96 }
    }

    let midX = width / 2, midY = height / 2
    guard let left = (0..<width).first(where: { isPlate($0, midY) }),
          let right = (0..<width).last(where: { isPlate($0, midY) }),
          let top = (0..<height).first(where: { isPlate(midX, $0) }),
          let bottom = (0..<height).last(where: { isPlate(midX, $0) }),
          right > left, bottom > top else { fail("cannot find the icon plate in the artwork") }

    // Walk in along each corner's diagonal until the plate starts. For a
    // circular corner of radius r that distance is r × (1 − 1/√2).
    let reach = min(right - left, bottom - top) / 2
    var radius: CGFloat = 0
    for (cornerX, cornerY, stepX, stepY) in [(left, top, 1, 1), (right, top, -1, 1),
                                             (left, bottom, 1, -1), (right, bottom, -1, -1)] {
        let inset = (0..<reach).first { isPlate(cornerX + $0 * stepX, cornerY + $0 * stepY) } ?? 0
        radius = max(radius, CGFloat(inset) / (1 - 1 / 2.0.squareRoot()))
    }
    let rect = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    return (rect, min(radius, min(rect.width, rect.height) / 2))
}

let canvas: CGFloat = 1024
let plateSide: CGFloat = 824
guard let output = CGContext(data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8,
                             bytesPerRow: 0, space: colorSpace,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("cannot create canvas") }
output.interpolationQuality = .high

if let (plate, radius) = measurePlate() {
    // Trim a couple of pixels so none of the blended edge survives.
    let trim: CGFloat = 2
    // Core Graphics measures y from the bottom of the image.
    let plateRect = CGRect(x: plate.minX, y: CGFloat(height) - plate.maxY, width: plate.width, height: plate.height)
        .insetBy(dx: trim, dy: trim)
    let scale = plateSide / max(plateRect.width, plateRect.height)
    let target = CGRect(x: (canvas - plateRect.width * scale) / 2, y: (canvas - plateRect.height * scale) / 2,
                        width: plateRect.width * scale, height: plateRect.height * scale)
    let targetRadius = (radius - trim) * scale
    let shape = CGPath(roundedRect: target, cornerWidth: targetRadius, cornerHeight: targetRadius, transform: nil)

    // Drop shadow, cast by the plate's shape.
    output.saveGState()
    output.setShadow(offset: CGSize(width: 0, height: -10), blur: 22,
                     color: CGColor(gray: 0, alpha: 0.35))
    output.addPath(shape)
    output.setFillColor(CGColor(gray: 0, alpha: 1))
    output.fillPath()
    output.restoreGState()

    // The artwork, clipped to the plate.
    output.addPath(shape)
    output.clip()
    output.translateBy(x: target.minX - plateRect.minX * scale, y: target.minY - plateRect.minY * scale)
    output.scaleBy(x: scale, y: scale)
    output.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
} else {
    // Already transparent: use it as it is, scaled to fill the canvas.
    let scale = canvas / CGFloat(max(width, height))
    let size = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
    output.draw(image, in: CGRect(x: (canvas - size.width) / 2, y: (canvas - size.height) / 2,
                                  width: size.width, height: size.height))
}

guard let result = output.makeImage(),
      let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else {
    fail("cannot encode the icon")
}
do {
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
} catch {
    fail("cannot write \(CommandLine.arguments[2]): \(error.localizedDescription)")
}
