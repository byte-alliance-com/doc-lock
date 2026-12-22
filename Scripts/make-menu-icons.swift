// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Turns the menu bar artwork into menu-bar-sized PNGs.
// Usage: swift Scripts/make-menu-icons.swift <output-dir> <Name>=<artwork.svg>...
//
// Each artwork is a black glyph on a transparent background. The empty margin
// around the glyphs is cropped away, using one crop for all of them so they
// line up when the app swaps one for another, and each is written as
// <Name>.png and <Name>@2x.png with the glyph 16 points tall.
import AppKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-menu-icons: \(message)\n".utf8))
    exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else { fail("usage: make-menu-icons.swift <output-dir> <Name>=<artwork.svg>...") }
let outputDirectory = URL(fileURLWithPath: arguments[0], isDirectory: true)

var artworks: [(name: String, image: NSImage)] = []
for argument in arguments.dropFirst() {
    let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { fail("expected <Name>=<file>, got \(argument)") }
    guard let image = NSImage(contentsOf: URL(fileURLWithPath: parts[1])), image.isValid,
          image.size.width > 0, image.size.height > 0 else { fail("cannot read \(parts[1])") }
    artworks.append((parts[0], image))
}
let artworkSize = artworks[0].image.size
guard artworks.allSatisfy({ $0.image.size == artworkSize }) else { fail("the artworks must all be the same size") }

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

/// Draws into a new bitmap whose coordinates run in points, y upwards.
func render(pixelsWide: Int, pixelsHigh: Int, _ draw: (CGContext) -> Void) -> CGContext {
    guard let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8,
                                  bytesPerRow: pixelsWide * 4, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("cannot create bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    draw(context)
    NSGraphicsContext.restoreGraphicsState()
    return context
}

/// The part of an artwork that is not transparent, in the artwork's own
/// coordinates (y upwards).
func inkBounds(of image: NSImage) -> CGRect {
    let probeScale = 1024 / max(artworkSize.width, artworkSize.height)
    let wide = Int((artworkSize.width * probeScale).rounded()), high = Int((artworkSize.height * probeScale).rounded())
    let context = render(pixelsWide: wide, pixelsHigh: high) { context in
        context.scaleBy(x: probeScale, y: probeScale)
        image.draw(in: CGRect(origin: .zero, size: artworkSize))
    }
    let pixels = context.data!.bindMemory(to: UInt8.self, capacity: wide * high * 4)
    var minX = wide, maxX = -1, minY = high, maxY = -1
    for y in 0..<high {
        for x in 0..<wide where pixels[(y * wide + x) * 4 + 3] > 8 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    guard maxX >= minX else { fail("an artwork is completely transparent") }
    guard maxX - minX < wide - 1 || maxY - minY < high - 1 else {
        fail("an artwork has no transparent background; supply black artwork on transparency")
    }
    // Bitmap rows run top to bottom; flip to y-upwards.
    return CGRect(x: CGFloat(minX) / probeScale, y: CGFloat(high - 1 - maxY) / probeScale,
                  width: CGFloat(maxX - minX + 1) / probeScale, height: CGFloat(maxY - minY + 1) / probeScale)
}

let bounds = artworks.map { inkBounds(of: $0.image) }.reduce(CGRect.null) { $0.union($1) }

// Menu bar metrics, in points.
let glyphHeight: CGFloat = 16
let maxGlyphWidth: CGFloat = 22
let padding: CGFloat = 1

let scale = min(glyphHeight / bounds.height, maxGlyphWidth / bounds.width)
let glyph = CGSize(width: bounds.width * scale, height: bounds.height * scale)
let imageSize = CGSize(width: ceil(glyph.width) + padding * 2, height: ceil(glyph.height) + padding * 2)

try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
for (name, image) in artworks {
    for (pixelScale, suffix) in [(CGFloat(1), ""), (CGFloat(2), "@2x")] {
        let context = render(pixelsWide: Int(imageSize.width * pixelScale), pixelsHigh: Int(imageSize.height * pixelScale)) { context in
            context.interpolationQuality = .high
            context.scaleBy(x: pixelScale, y: pixelScale)
            context.translateBy(x: (imageSize.width - glyph.width) / 2 - bounds.minX * scale,
                                y: (imageSize.height - glyph.height) / 2 - bounds.minY * scale)
            context.scaleBy(x: scale, y: scale)
            image.draw(in: CGRect(origin: .zero, size: artworkSize))
        }
        guard let result = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else {
            fail("cannot encode \(name)")
        }
        let url = outputDirectory.appendingPathComponent("\(name)\(suffix).png")
        do { try png.write(to: url) } catch { fail("cannot write \(url.path): \(error.localizedDescription)") }
    }
}
print("Menu bar icons: \(Int(imageSize.width))×\(Int(imageSize.height)) points")
