import SwiftUI
import ImageIO
import CoreGraphics

/// Colores de una portada: se queda con el tono más vivo de la imagen y lo
/// apaga para fondo y lo aviva para acentos.
enum CoverPalette {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var cache: [String: (Color, Color)] = [:]

  static func cached(_ key: String) -> (Color, Color)? {
    lock.lock(); defer { lock.unlock() }
    return cache[key]
  }

  static func store(_ key: String, _ value: (Color, Color)) {
    lock.lock(); defer { lock.unlock() }
    if cache.count > 200 { cache.removeAll() }
    cache[key] = value
  }

  static func resolve(url: URL) async -> (Color, Color)? {
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return extract(from: data)
  }

  /// Muestrea a 32×32 y agrupa por tono, pesando saturación.
  static func extract(from data: Data) -> (Color, Color)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

    let side = 32
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    guard let context = CGContext(data: &pixels, width: side, height: side,
                                  bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

    var buckets = [Double](repeating: 0, count: 12)
    var sums = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: 12)

    for index in stride(from: 0, to: pixels.count, by: 4) {
      let r = Double(pixels[index]) / 255
      let g = Double(pixels[index + 1]) / 255
      let b = Double(pixels[index + 2]) / 255
      let (h, s, v) = hsb(r, g, b)
      guard s > 0.15, v > 0.12 else { continue }
      let bucket = min(11, Int(h * 12))
      let weight = s * v
      buckets[bucket] += weight
      sums[bucket].r += r * weight
      sums[bucket].g += g * weight
      sums[bucket].b += b * weight
    }

    guard let best = buckets.indices.max(by: { buckets[$0] < buckets[$1] }),
          buckets[best] > 0 else { return nil }

    let total = buckets[best]
    let base = Color(red: sums[best].r / total,
                     green: sums[best].g / total,
                     blue: sums[best].b / total)

    // Fondo apagado y acento más vivo, derivados del mismo tono.
    let (hue, sat, _) = hsb(sums[best].r / total, sums[best].g / total, sums[best].b / total)
    return (shade(hue: hue, saturation: min(max(sat, 0.32), 0.62), brightness: 0.32),
            shade(hue: hue, saturation: min(max(sat, 0.45), 0.85), brightness: 0.72))
  }

  private static func shade(hue: Double, saturation: Double, brightness: Double) -> Color {
    let (r, g, b) = rgb(hue, saturation, brightness)
    return Color(red: r, green: g, blue: b)
  }

  private static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
    let maxV = max(r, g, b), minV = min(r, g, b)
    let delta = maxV - minV
    var hue = 0.0
    if delta > 0 {
      if maxV == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
      else if maxV == g { hue = (b - r) / delta + 2 }
      else { hue = (r - g) / delta + 4 }
      hue /= 6
      if hue < 0 { hue += 1 }
    }
    let saturation = maxV == 0 ? 0 : delta / maxV
    return (hue, saturation, maxV)
  }

  private static func rgb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> (Double, Double, Double) {
    let c = brightness * saturation
    let x = c * (1 - abs((hue * 6).truncatingRemainder(dividingBy: 2) - 1))
    let m = brightness - c
    let sector = Int(hue * 6) % 6
    let values: (Double, Double, Double)
    switch sector {
    case 0: values = (c, x, 0)
    case 1: values = (x, c, 0)
    case 2: values = (0, c, x)
    case 3: values = (0, x, c)
    case 4: values = (x, 0, c)
    default: values = (c, 0, x)
    }
    return (values.0 + m, values.1 + m, values.2 + m)
  }
}
