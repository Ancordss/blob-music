import SwiftUI
import Core

struct StreamSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.opacity(0.22).ignoresSafeArea()
        .onTapGesture { model.dismissStreams() }

      VStack(alignment: .leading, spacing: 12) {
        Capsule().fill(.secondary.opacity(0.4)).frame(width: 38, height: 4)
          .frame(maxWidth: .infinity)

        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 2) {
            Text(model.selected?.name ?? "").font(.system(size: 15, weight: .semibold))
            Text([model.selected?.artist, sourceCountText(model.streams.count)]
              .compactMap { $0 }.joined(separator: " · "))
              .font(.system(size: 11)).foregroundStyle(.secondary)
          }
          Spacer()
          Button { model.dismissStreams() } label: { Image(systemName: "xmark") }
            .buttonStyle(.plain).foregroundStyle(.secondary)
        }

        if model.streamsLoading {
          HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t("querying plugins…")).font(.system(size: 12)).foregroundStyle(.secondary) }
        } else if model.streams.isEmpty {
          Text(t("No plugin returned sources for this track."))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }

        ForEach(model.streams, id: \.self) { candidate in
          Button {
            Task {
              await model.play(candidate, keepPosition: true)
              model.dismissStreams()
            }
          } label: {
            row(candidate)
          }
          .buttonStyle(.plain)
          .disabled(candidate.entry.url == nil)
        }

        if let error = model.errorMessage {
          Text(error).font(.system(size: 11)).foregroundStyle(.orange)
        }
      }
      .padding(18)
      .frame(maxWidth: 720)
      .glassPanel(base: model.backdropBase, tint: model.currentTint)
      .padding(20)
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
    .animation(.easeOut(duration: 0.2), value: model.streams.count)
  }

  /// Dos letras del origen de la fuente (plugin o nombre de la fuente).
  private static func badge(for candidate: StreamCandidate) -> String {
    let source = candidate.entry.name ?? candidate.pluginId
    let initials = source.split(separator: " ")
      .compactMap { $0.first.map(String.init) }
      .joined()
    if initials.count >= 2 { return String(initials.prefix(2)).uppercased() }
    return String(source.prefix(2)).uppercased()
  }

  /// Las URLs de debrid llevan la clave en la query (`?token=…`): en pantalla
  /// se muestra origen y ruta, nunca el secreto.

  @ViewBuilder
  private func row(_ candidate: StreamCandidate) -> some View {
    let playable = candidate.entry.url != nil
    let queued = !playable && candidate.entry.infoHash == nil
    HStack(spacing: 12) {
      Text(Self.badge(for: candidate))
        .font(.system(size: 9))
        .frame(width: 24, height: 24)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
      VStack(alignment: .leading, spacing: 2) {
        Text(candidate.entry.title ?? candidate.label)
          .font(.system(size: 12.5)).lineLimit(2)
        Text(candidate.entry.url.map(Self.withoutQuery) ?? candidate.entry.infoHash ?? "—")
          .font(.system(size: 9.5)).foregroundStyle(.tertiary).lineLimit(1)
        if !playable && !queued {
          Text(t("no URL: the plugin must resolve it with its debrid (plugin page)"))
            .font(.system(size: 9)).foregroundStyle(.orange.opacity(0.9)).lineLimit(1)
        }
      }
      Spacer()
      Text(playable ? t("direct") : (queued ? t("queued") : t("torrent")))
        .font(.system(size: 9)).foregroundStyle(.secondary)
      Image(systemName: playable ? "play.fill" : (queued ? "clock" : "exclamationmark.triangle"))
        .font(.system(size: 11))
        .foregroundStyle(playable ? Color.primary : (queued ? Color.secondary : Color.orange))
    }
    .padding(10)
    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
    .contentShape(RoundedRectangle(cornerRadius: 11))
  }

  private static func withoutQuery(_ raw: String) -> String {
    guard let url = URL(string: raw),
          var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      return raw
    }
    components.query = nil
    components.fragment = nil
    return (components.host ?? "") + components.path
  }
}
