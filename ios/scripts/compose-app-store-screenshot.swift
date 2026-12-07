// Composes one App Store screenshot from a simulator capture (vault.md §12):
//   swift compose-app-store-screenshot.swift <capture.png> <caption> <display-mask.pdf> <out.png> light|dark
// The canvas is the capture's size: 1320 × 2868 (6.9") or 1206 × 2622 (6.3"). At 6.9": the
// capture scaled to 82 % (1082 × 2352), centred, its bottom on the canvas's bottom edge, its top
// corners cut to the display's own shape (the simulator's framebuffer mask, scaled with it). The
// caption above it: SF Pro Display Semibold 88/104 px, text.default, centred, at most 2 lines in
// 1120 px, starting 160 px from the top. At 6.3" every size and offset scales by 1206 / 1320. No
// frame, accents or badges. Colours are HaliteUI's Vault tokens for the captures' appearance: in
// dark, the canvas is app.vault.subtle with no outline; in light, surface.sunken with a 2 px
// border.subtle outline. macOS only (CoreText draws the system font, SF Pro Display at this size).
import AppKit
import CoreText
import Foundation

let args = CommandLine.arguments
guard args.count == 6, ["light", "dark"].contains(args[5]) else {
    FileHandle.standardError.write("usage: compose-app-store-screenshot.swift <capture.png> <caption> <mask.pdf> <out.png> light|dark\n".data(using: .utf8)!)
    exit(2)
}
let (capturePath, caption, maskPath, outPath) = (args[1], args[2], args[3], args[4])
let dark = args[5] == "dark"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("\(message)\n".data(using: .utf8)!)
    exit(1)
}
func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
}

// HaliteUI, Vault, in the captures' appearance. Dark (§12, ux/mobile 4d8f2a0): the canvas is
// app.vault.subtle (accentSubtle), whose hue sets the black capture edges apart, with no outline;
// light: surface.sunken with the border.subtle outline.
let canvasColour = dark ? rgb(0x00, 0x35, 0x3C) : rgb(0xEF, 0xF3, 0xF4)
let outlineColour: CGColor? = dark ? nil : rgb(0xD7, 0xDC, 0xDD)
let textDefault = dark ? rgb(0xE4, 0xEB, 0xED) : rgb(0x14, 0x20, 0x23)


guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: capturePath) as CFURL, nil),
      let capture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("can't read \(capturePath)") }
let width = capture.width, height = capture.height
guard (width, height) == (1320, 2868) || (width, height) == (1206, 2622) else {
    fail("\(capturePath) is \(width) × \(height): capture on the 6.9\" (1320 × 2868) or 6.3\" (1206 × 2622) simulator")
}
/// §12's sizes are for 1320 px wide; a smaller canvas scales them.
let k = CGFloat(width) / 1320
let shotWidth = Int((CGFloat(width) * 0.82).rounded()), shotHeight = Int((CGFloat(height) * 0.82).rounded())
let border: CGFloat = 2
let fontSize = 88 * k, lineHeight = 104 * k
let captionWidth = 1120 * k, captionTop = 160 * k

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
/// gray: the clip mask; opaque: RGB with no alpha channel, for the file written (App Store Connect
/// takes no alpha in screenshots); otherwise RGBA, for the display mask and the composition.
func context(gray: Bool = false, opaque: Bool = false) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: gray ? CGColorSpaceCreateDeviceGray() : srgb,
              bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue
                : opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// The clip: the display's shape (opaque where the screen shows) for the top half, square below.
guard let pdf = CGPDFDocument(URL(fileURLWithPath: maskPath) as CFURL), let page = pdf.page(at: 1) else {
    fail("can't read \(maskPath)")
}
let shape = context()
let box = page.getBoxRect(.mediaBox)
shape.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
shape.translateBy(x: -box.minX, y: -box.minY)
shape.drawPDFPage(page)
let mask = context(gray: true)
do {
    // The mask PDF's alpha becomes the grey mask (white: draw).
    let alpha = shape.data!.assumingMemoryBound(to: UInt8.self)
    let grey = mask.data!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<height {
        for x in 0..<width {
            grey[y * mask.bytesPerRow + x] = alpha[y * shape.bytesPerRow + x * 4 + 3]
        }
    }
    mask.setFillColor(gray: 1, alpha: 1)
    mask.fill(CGRect(x: 0, y: 0, width: width, height: height / 2)) // bottom half: square corners
}
let clip = mask.makeImage()!

let canvas = context()
canvas.setFillColor(canvasColour)
canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))

// The capture, its bottom on the canvas's bottom edge (CoreGraphics counts y from the bottom).
let shotRect = CGRect(x: CGFloat(width - shotWidth) / 2, y: 0, width: CGFloat(shotWidth), height: CGFloat(shotHeight))
if let outlineColour {
    canvas.saveGState()
    canvas.clip(to: shotRect.insetBy(dx: -border, dy: -border), mask: clip)
    canvas.setFillColor(outlineColour)
    canvas.fill(shotRect.insetBy(dx: -border, dy: -border))
    canvas.restoreGState()
}
canvas.saveGState()
canvas.clip(to: shotRect, mask: clip)
canvas.interpolationQuality = .high
canvas.draw(capture, in: shotRect)
canvas.restoreGState()

// The caption.
let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
paragraph.minimumLineHeight = lineHeight
paragraph.maximumLineHeight = lineHeight
let attributes: [NSAttributedString.Key: Any] = [.font: font]
func lineWidth(_ s: String) -> CGFloat {
    CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes)), nil, nil, nil)
}
// One line if it fits; else two lines broken where they come out most even, so no word is left
// alone on the second line.
var wrapped = caption
if lineWidth(caption) > captionWidth {
    // "Face ID" stays together (a no-break space between the words).
    let words = caption.replacingOccurrences(of: "Face ID", with: "Face\u{00A0}ID").split(separator: " ").map(String.init)
    let splits = (1..<words.count).map { (words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")) }
    guard let best = splits.filter({ lineWidth($0.0) <= captionWidth && lineWidth($0.1) <= captionWidth })
        .min(by: { max(lineWidth($0.0), lineWidth($0.1)) < max(lineWidth($1.0), lineWidth($1.1)) }) else {
        fail("\"\(caption)\" needs more than 2 lines in \(Int(captionWidth)) px")
    }
    wrapped = best.0 + "\n" + best.1
}
let text = NSAttributedString(string: wrapped, attributes: [
    .font: font, .foregroundColor: NSColor(cgColor: textDefault)!, .paragraphStyle: paragraph,
])
let frameRect = CGRect(x: (CGFloat(width) - captionWidth) / 2, y: CGFloat(height) - captionTop - 2 * lineHeight,
                       width: captionWidth, height: 2 * lineHeight)
let setter = CTFramesetterCreateWithAttributedString(text)
let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: frameRect, transform: nil), nil)
let visible = CTFrameGetVisibleStringRange(frame)
guard visible.length == text.length else { fail("\"\(caption)\" needs more than 2 lines in \(Int(captionWidth)) px") }
let lines = CFArrayGetCount(CTFrameGetLines(frame))
canvas.textMatrix = .identity
CTFrameDraw(frame, canvas)

guard let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, "public.png" as CFString, 1, nil) else {
    fail("can't write \(outPath)")
}
// Composed with alpha as before, then copied 1:1 into RGB with no alpha channel: every pixel is
// opaque, so the copy is exact (composing straight into RGB rounds some edges differently).
let flat = context(opaque: true)
flat.interpolationQuality = .none
flat.draw(canvas.makeImage()!, in: CGRect(x: 0, y: 0, width: width, height: height))
CGImageDestinationAddImage(out, flat.makeImage()!, nil)
guard CGImageDestinationFinalize(out) else { fail("can't write \(outPath)") }
print("\(outPath): \(width) × \(height), caption on \(lines) line\(lines == 1 ? "" : "s")")
