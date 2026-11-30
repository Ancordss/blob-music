import SwiftUI
import Core

struct PluginsView: View {
  @EnvironmentObject private var model: AppModel
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        Text("Plugins").font(.system(size: 28, weight: .semibold))

        VStack(alignment: .leading, spacing: 10) {
          ForEach(model.plugins) { plugin in
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 2) {
                Text(plugin.manifest.name).font(.system(size: 13, weight: .medium))
                Text(plugin.base.absoluteString).font(.system(size: 10)).foregroundStyle(.secondary)
                Text(plugin.manifest.resources.map(\.rawValue).joined(separator: " · "))
                  .font(.system(size: 10)).foregroundStyle(.tertiary)
              }
              Spacer()
              Button("Quitar") { Task { await model.removePlugin(plugin.id) } }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.orange)
            }
            .padding(10)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
          }
        }

        HStack(spacing: 8) {
          TextField("https://plugin.example/manifest.json", text: $model.newPluginURL)
            .textFieldStyle(.roundedBorder)
          Button("Instalar") {
            Task { await model.addPlugin(model.newPluginURL); model.newPluginURL = "" }
          }
        }
        .frame(maxWidth: 560)

        Divider().padding(.vertical, 4)

        Text("Debrid").font(.system(size: 16, weight: .semibold))
        HStack(spacing: 8) {
          SecureField("TorBox API key", text: $model.tokenDraft)
            .textFieldStyle(.roundedBorder)
          Button("Guardar") {
            model.torboxToken = model.tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            model.debridStatus = model.torboxToken.isEmpty ? "sin conectar" : "conectado"
          }
        }
        .frame(maxWidth: 560)
        Text(model.torboxToken.isEmpty
             ? "Sin clave: las fuentes torrent no se pueden reproducir."
             : "Clave cargada (\(model.torboxToken.prefix(4))…)")
          .font(.system(size: 11)).foregroundStyle(.secondary)

        if let error = model.errorMessage {
          Text(error).font(.system(size: 12)).foregroundStyle(.orange)
        }
      }
      .padding(28)
    }
    .onAppear { model.tokenDraft = model.torboxToken }
  }
}
