import AppKit
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = root.appendingPathComponent("Sources/YubaiApp/App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
func render(_ size: Int, opaque: Bool = false) throws -> Data {
    // The flattened iOS App Store icon must have no alpha channel.
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: opaque ? 3 : 4, hasAlpha: !opaque, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform(); transform.scale(by: scale); transform.concat()
    let rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
    NSColor(calibratedRed: 0.09, green: 0.31, blue: 0.26, alpha: 1).setFill(); NSBezierPath(rect: rect).fill() // NSRect.fill() traps in an offscreen bitmap context with the current Xcode
    let gradient = NSGradient(starting: NSColor(calibratedRed: 0.18, green: 0.48, blue: 0.38, alpha: 1), ending: NSColor(calibratedRed: 0.06, green: 0.25, blue: 0.22, alpha: 1))!
    gradient.draw(in: rect, angle: -55)
    let circle = NSBezierPath(ovalIn: NSRect(x: 222, y: 222, width: 580, height: 580))
    NSColor(calibratedWhite: 0.98, alpha: 0.97).setFill(); circle.fill()
    let half = NSBezierPath(); half.move(to: NSPoint(x: 512, y: 222)); half.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 290, startAngle: -90, endAngle: 90, clockwise: false); half.close()
    NSColor(calibratedRed: 0.68, green: 0.83, blue: 0.69, alpha: 1).setFill(); half.fill()
    let slit = NSBezierPath(roundedRect: NSRect(x: 494, y: 186, width: 36, height: 652), xRadius: 18, yRadius: 18)
    NSColor(calibratedRed: 0.12, green: 0.37, blue: 0.30, alpha: 1).setFill(); slit.fill()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
// Only the default (no `appearances`) iOS 1024 entry is this script's. Every other entry, such as the
// dark and tinted icons, and their images stay as they are. The manifest is read and checked before
// anything is written, so a damaged one stops the script instead of dropping those icons.
struct ManifestError: Error, CustomStringConvertible { let description: String }
let contentsURL = iconset.appendingPathComponent("Contents.json")
var content: [String: Any] = ["info": ["author": "xcode", "version": 1]]
var images: [[String: Any]] = []
if FileManager.default.fileExists(atPath: contentsURL.path) {
    guard let existing = try JSONSerialization.jsonObject(with: Data(contentsOf: contentsURL)) as? [String: Any] else {
        throw ManifestError(description: "AppIcon Contents.json is not a JSON object")
    }
    content = existing
    if let list = existing["images"] {
        guard let objects = list as? [[String: Any]] else {
            throw ManifestError(description: "AppIcon Contents.json images is not a list of objects")
        }
        images = objects
    }
}
let generated: [String: Any] = ["filename": "Icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]
if let index = images.firstIndex(where: {
    $0["appearances"] == nil && $0["size"] as? String == "1024x1024" && ($0["platform"] as? String ?? "ios") == "ios"
}) {
    images[index] = generated
} else {
    images.insert(generated, at: 0)
}
content["images"] = images
let manifest = try JSONSerialization.data(withJSONObject: content, options: [.prettyPrinted, .sortedKeys])
try render(1024, opaque: true).write(to: iconset.appendingPathComponent("Icon-1024.png"))
try manifest.write(to: contentsURL)
let assetsContents = iconset.deletingLastPathComponent().appendingPathComponent("Contents.json")
if !FileManager.default.fileExists(atPath: assetsContents.path) {
    try Data("{\"info\":{\"author\":\"xcode\",\"version\":1}}".utf8).write(to: assetsContents)
}
