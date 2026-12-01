import SwiftUI
import AppKit

/// Carga la portada con caché y reintento: `AsyncImage` a veces falla al
/// reconstruirse (cambio de calidad, scroll) y dejaba el hueco con iniciales.
@MainActor
final class ArtLoader: ObservableObject {
  @Published var image: NSImage?
  private var current: String?
  nonisolated(unsafe) private static let cache = NSCache<NSString, NSImage>()

  func load(_ raw: String?) {
    guard let raw, let url = URL(string: raw) else {
      image = nil
      current = nil
      return
    }
    if raw == current, image != nil { return }
    current = raw
    if let cached = Self.cache.object(forKey: raw as NSString) {
      image = cached
      return
    }
    image = nil
    Task {
      guard let data = await Self.fetch(url) else { return }
      guard self.current == raw else { return }
      if let picture = NSImage(data: data) {
        Self.cache.setObject(picture, forKey: raw as NSString, cost: data.count)
        image = picture
      }
    }
  }

  private static func fetch(_ url: URL) async -> Data? {
    for _ in 0..<2 {
      if let (data, response) = try? await URLSession.shared.data(from: url),
         ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 {
        return data
      }
      try? await Task.sleep(nanoseconds: 400_000_000)
    }
    return nil
  }
}

struct CoverStage: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var art = ArtLoader()
  var maxSide: CGFloat = 430

  var body: some View {
    GeometryReader { geometry in
      let side = max(160, min(geometry.size.height * 0.52, geometry.size.width - 120, maxSide))
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        cover(side: side)
        Text(model.nowTitle)
          .font(.system(size: 22, weight: .semibold))
          .lineLimit(1)
          .padding(.top, 24)
        Text(model.subtitle)
          .font(.system(size: 13))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .padding(.top, 5)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder
  private func cover(side: CGFloat) -> some View {
    Group {
      if let picture = art.image {
        Image(nsImage: picture).resizable().scaledToFill()
      } else {
        placeholder
      }
    }
    .id(model.selected?.poster ?? model.nowTitle)
    .transition(.opacity)
    .animation(.easeInOut(duration: 0.38), value: model.selected?.poster)
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: 22))
    .overlay {
      RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.10))
    }
    .shadow(color: .black.opacity(0.55), radius: 34, y: 18)
    .shadow(color: model.currentTint.opacity(0.22), radius: 48)
    .onAppear { art.load(model.selected?.poster) }
    .onChange(of: model.selected?.poster) { _, poster in art.load(poster) }
  }

  private var placeholder: some View {
    ZStack(alignment: .bottomLeading) {
      LinearGradient(colors: [model.currentTint, .black.opacity(0.85)],
                     startPoint: .top, endPoint: .bottom)
      Text(initials)
        .font(.system(size: 64, weight: .semibold))
        .foregroundStyle(.white.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      Text(t("BLOB-MUSIC"))
        .font(.system(size: 9)).tracking(2.2)
        .foregroundStyle(.white.opacity(0.55))
        .padding(16)
    }
  }

  private var initials: String {
    model.nowTitle.split(separator: " ")
      .filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
      .prefix(2)
      .compactMap { $0.first }.map(String.init).joined().uppercased()
  }
}
