// Renders the BlobMusic app icon as a 1024x1024 PNG using AppKit.
// Usage: swift tools/make-icon.swift <output.png>
import AppKit

let size = 1024.0
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

let rect = NSRect(x: 0, y: 0, width: size, height: size)
let radius = size * 0.22
let shape = NSBezierPath(roundedRect: rect.insetBy(dx: size * 0.06, dy: size * 0.06),
                         xRadius: radius, yRadius: radius)
shape.addClip()

let gradient = NSGradient(colors: [
  NSColor(calibratedRed: 0.05, green: 0.20, blue: 0.22, alpha: 1),
  NSColor(calibratedRed: 0.02, green: 0.06, blue: 0.08, alpha: 1),
])
gradient?.draw(in: rect, angle: -55)

// Waveform bars
let bars = [0.28, 0.52, 0.86, 0.62, 1.0, 0.62, 0.86, 0.52, 0.28]
let barWidth = size * 0.055
let gap = size * 0.035
let totalWidth = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * gap
var x = (size - totalWidth) / 2
let centerY = size / 2
for value in bars {
  let height = size * 0.42 * CGFloat(value)
  let bar = NSBezierPath(roundedRect: NSRect(x: x, y: centerY - height / 2,
                                             width: barWidth, height: height),
                         xRadius: barWidth / 2, yRadius: barWidth / 2)
  NSColor(calibratedRed: 0.62, green: 0.96, blue: 0.88, alpha: 1).setFill()
  bar.fill()
  x += barWidth + gap
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
  FileHandle.standardError.write(Data("icon render failed\n".utf8))
  exit(1)
}
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
try png.write(to: URL(fileURLWithPath: output))
print("icon written to \(output)")
