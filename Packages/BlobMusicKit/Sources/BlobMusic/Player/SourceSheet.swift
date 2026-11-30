import SwiftUI
import Core

struct SourceSheet: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Capsule()
        .fill(.white.opacity(0.28))
        .frame(width: 38, height: 4)
        .frame(maxWidth: .infinity)

      HStack(alignment: .firstTextBaseline) {
        Text("Fuentes · \(model.inspectedTitle)")
          .font(.system(size: 14, weight: .semibold))
          .lineLimit(1)
        Spacer()
        Text("LADDER")
          .font(.system(size: 9)).tracking(1.6).foregroundStyle(.tertiary)
      }

      if model.sheetSources.isEmpty {
        Text("Esta pista no tiene fuentes disponibles.")
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          .padding(.vertical, 8)
      } else {
        ForEach(model.sheetSources) { source in
          row(source)
        }
      }

      capabilities

      HStack(spacing: 10) {
        Button("Fijar \(model.selectedProviderName) para esta pista") { model.pin() }
          .buttonStyle(.borderedProminent)
          .disabled(model.sheetSources.isEmpty)
        Button("Cerrar") { model.sheetOpen = false }
          .buttonStyle(.bordered)
      }
      .padding(.top, 4)
    }
    .padding(18)
    .frame(maxWidth: 720)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.14)))
    .shadow(color: .black.opacity(0.55), radius: 40, y: 24)
  }

  private func row(_ source: AppModel.SheetSource) -> some View {
    let selected = source.providerId == model.selectedProviderId
    return Button { model.selectedProviderId = source.providerId } label: {
      HStack(spacing: 12) {
        Text(source.badge)
          .font(.system(size: 9))
          .frame(width: 22, height: 22)
          .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
        Text(source.providerName).font(.system(size: 12.5))
        Spacer()
        Text(source.tierLabel).font(.system(size: 11.5).monospacedDigit())
        Text(source.methodLabel)
          .font(.system(size: 10))
          .foregroundStyle(.tertiary)
          .frame(width: 150, alignment: .trailing)
        Image(systemName: selected ? "checkmark" : "minus")
          .font(.system(size: 11))
          .foregroundStyle(selected ? Color.green : Color.secondary.opacity(0.5))
      }
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 13)
          .fill(selected ? Color.green.opacity(0.10) : Color.white.opacity(0.05))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 13)
          .strokeBorder(selected ? Color.green.opacity(0.4) : Color.white.opacity(0.08))
      )
    }
    .buttonStyle(.plain)
  }

  private var capabilities: some View {
    let active = Self.capabilityNames.filter { model.controller.activeCapabilities.contains($0.0) }
    return VStack(alignment: .leading, spacing: 6) {
      Text("CAPACIDADES DEL TRANSPORTE")
        .font(.system(size: 9)).tracking(1.6).foregroundStyle(.tertiary)
      if active.isEmpty {
        Text("Sin transporte activo.").font(.system(size: 11)).foregroundStyle(.secondary)
      } else {
        HStack(spacing: 6) {
          ForEach(active, id: \.1) { _, name in
            Text(name)
              .font(.system(size: 10))
              .padding(.horizontal, 9).padding(.vertical, 4)
              .background(.white.opacity(0.08), in: Capsule())
              .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
          }
        }
      }
    }
    .padding(.top, 2)
  }

  private static let capabilityNames: [(TransportCapabilities, String)] = [
    (.seek, "seek"), (.gapless, "gapless"), (.rateMatch, "rate match"),
    (.appVolume, "volumen app"), (.equalizer, "EQ"), (.crossfade, "crossfade"),
    (.qualityControl, "control de calidad"), (.hostQueue, "cola del host"),
  ]
}
