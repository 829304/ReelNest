import AppKit

// Finder positions the actual draggable icons at (162, 215) and (478, 215).
let canvas = NSRect(x: 0, y: 0, width: 640, height: 380)
let image = NSImage(size: canvas.size)
image.lockFocusFlipped(true)
func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
NSGradient(starting: color(0x18152E), ending: color(0x112540))!.draw(in: canvas, angle: 20)
func label(_ text: String, _ y: CGFloat, _ size: CGFloat, _ rgb: Int, bold: Bool = false) {
    let style: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
        .foregroundColor: color(rgb)
    ]
    let x = (canvas.width - text.size(withAttributes: style).width) / 2
    text.draw(at: NSPoint(x: x, y: y), withAttributes: style)
}
label("安装 ReelNest", 36, 29, 0xFFFFFF, bold: true)
label("将 ReelNest 拖到右侧的「应用程序」文件夹", 86, 16, 0xCCD4F4)
let arrow = NSBezierPath()
arrow.lineWidth = 4
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 276, y: 215))
arrow.line(to: NSPoint(x: 364, y: 215))
arrow.move(to: NSPoint(x: 348, y: 199))
arrow.line(to: NSPoint(x: 364, y: 215))
arrow.line(to: NSPoint(x: 348, y: 231))
color(0xA599FF).setStroke()
arrow.stroke()
label("ReelNest   /   " + CommandLine.arguments[1], 335, 13, 0xB2BEE5)
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: CommandLine.arguments[2]))
