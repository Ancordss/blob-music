import SwiftUI
import Playback

struct QueueList: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(model.nav == .library ? "BIBLIOTECA" : "COLA")
        .font(.system(size: 9)).tracking(1.8).foregroundStyle(.tertiary)
        .padding(.bottom, 12)

      if model.items.isEmpty {
        Text("Sin pistas. Copia audio en ~/Music/blob-music")
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
      } else {
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
              Button { Task { await model.play(index) } } label: { row(item) }
                .buttonStyle(.plain)
            }
          }
          .padding(.bottom, 8)
        }
      }
    }
    .frame(maxWidth: 620, maxHeight: .infinity, alignment: .top)
    .padding(.horizontal, 24)
    .padding(.top, 8)
  }

  private func row(_ item: QueueItem) -> some View {
    let isCurrent = model.currentItem?.id == item.id
    return HStack(spacing: 12) {
      RoundedRectangle(cornerRadius: 7)
        .fill(AppModel.tint(for: item.identity.title, saturation: 0.5, brightness: 0.4))
        .frame(width: 34, height: 34)
      VStack(alignment: .leading, spacing: 2) {
        Text(item.identity.title)
          .font(.system(size: 12.5, weight: isCurrent ? .semibold : .regular))
          .lineLimit(1)
        Text(item.identity.artistCredit)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      Text(item.sources.first?.tier.label ?? "—")
        .font(.system(size: 10.5).monospacedDigit())
        .foregroundStyle(isCurrent ? Color.green : Color.secondary.opacity(0.7))
    }
    .padding(.horizontal, 10).padding(.vertical, 7)
    .background(isCurrent ? Color.white.opacity(0.09) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10))
    .contentShape(Rectangle())
  }
}
