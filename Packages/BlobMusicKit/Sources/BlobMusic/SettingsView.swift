import SwiftUI
import Core

/// Ajustes: preferencias generales, plugins (instalación, habilitar/quitar y
/// la configuración que cada plugin declara) y datos de la app. Es el único
/// lugar donde vive la configuración: los plugins no se gestionan en el rail.
struct SettingsView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ScrollView {
      ContentColumn(spacing: 22) {
        PageHeader(title: "Ajustes", subtitle: "Preferencias, plugins y debrid de cada plugin") {
          Picker("Sección", selection: $model.settingsSection) {
            ForEach(SettingsSection.allCases) { section in
              Text(section.title).tag(section)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .frame(width: 320)
        }

        switch model.settingsSection {
        case .general: GeneralSettings()
        case .plugins: PluginsSettings()
        case .about: AboutSettings()
        }
      }
    }
    .onAppear { model.refreshAudioOutput() }
  }
}

// MARK: - General

private struct GeneralSettings: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      SettingsSectionCard(title: "Apariencia") {
        Picker("Tema", selection: $model.theme) {
          ForEach(Theme.allCases) { theme in
            Text(theme.title).tag(theme)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
        Text("El reproductor usa siempre su propio fondo; el tema afecta a las pantallas de lista y a los ajustes.")
          .font(.system(size: 11)).foregroundStyle(.tertiary)
      }

      SettingsSectionCard(title: "Audio (DSP)") {
        info("Motor de reproducción", "AVPlayer · streaming HTTP")
        info("Salida del sistema", model.audioOutputDescription)
        Text("La app reproduce la URL que entrega el plugin. El debrid y el resampling viven fuera de la app: el plugin decide la fuente y el sistema elige la salida.")
          .font(.system(size: 11)).foregroundStyle(.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func info(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        .frame(width: 170, alignment: .leading)
      Text(value).font(.system(size: 11.5))
      Spacer(minLength: 0)
    }
  }
}

// MARK: - Plugins

private struct PluginsSettings: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("Plugins instalados")
          .font(.system(size: 13, weight: .semibold))
        Text("\(model.enabledPluginCount) de \(model.plugins.count) activos")
          .font(.system(size: 10)).foregroundStyle(.tertiary)
        Spacer()
        if model.loadingPlugins { ProgressView().controlSize(.small) }
        Button("Recargar") { Task { await model.reloadPlugins() } }
          .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
      }

      if model.plugins.isEmpty && !model.loadingPlugins {
        Text("Ningún plugin instalado. Pega la URL de un manifiesto abajo.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }

      ForEach(model.plugins) { plugin in
        PluginSettingsCard(plugin: plugin)
      }

      HStack(spacing: 8) {
        TextField("https://plugin.example/manifest.json", text: $model.newPluginURL)
          .textFieldStyle(.roundedBorder)
          .onSubmit { install() }
        Button("Instalar") { install() }
          .disabled(model.newPluginURL.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      .frame(maxWidth: 560)

      ForEach(model.pluginErrors, id: \.self) { error in
        Text(error).font(.system(size: 11)).foregroundStyle(.orange)
      }
    }
  }

  private func install() {
    let raw = model.newPluginURL
    Task {
      await model.addPlugin(raw)
      model.newPluginURL = ""
    }
  }
}

/// Borrador del formulario de un plugin. Es `ObservableObject` y no `@State`
/// porque este toolchain (Command Line Tools) no trae el plugin de macros de
/// SwiftUI; el resto de la app usa la misma estrategia.
private final class ConfigDraft: ObservableObject {
  @Published var values: [String: String] = [:]
  @Published var storedKeys: Set<String> = []
  @Published var saved = false

  func load(plugin: InstalledPlugin, store: PluginConfigStore) {
    storedKeys = Set((plugin.manifest.config ?? []).map(\.key).filter {
      store.value($0, forPluginId: plugin.id) != nil
    })
  }
}

/// Un plugin con su interruptor, su origen y el formulario que genera el
/// bloque `config` de su manifiesto.
private struct PluginSettingsCard: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var draft = ConfigDraft()
  let plugin: InstalledPlugin

  private var fields: [ConfigField] { plugin.manifest.config ?? [] }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(plugin.manifest.name).font(.system(size: 14, weight: .semibold))
            Text(plugin.manifest.version)
              .font(.system(size: 9)).foregroundStyle(.tertiary)
          }
          Text(plugin.base.absoluteString)
            .font(.system(size: 10)).foregroundStyle(.secondary)
          Text("\(plugin.manifest.id) · \(plugin.manifest.resources.map(\.rawValue).joined(separator: " · "))")
            .font(.system(size: 10)).foregroundStyle(.tertiary)
          if let description = plugin.manifest.description {
            Text(description).font(.system(size: 11)).foregroundStyle(.secondary)
              .padding(.top, 2)
          }
        }
        Spacer(minLength: 0)
        Toggle("Habilitado", isOn: Binding(
          get: { plugin.enabled },
          set: { enabled in Task { await model.setPluginEnabled(enabled, for: plugin.id) } }))
          .toggleStyle(.switch)
          .controlSize(.mini)
          .tint(.green)
        Button("Quitar") { Task { await model.removePlugin(plugin.id) } }
          .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.orange)
      }

      Divider().opacity(0.5)

      if fields.isEmpty {
        Text("Este plugin no pide configuración.")
          .font(.system(size: 11)).foregroundStyle(.tertiary)
      } else {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(fields) { field in
            fieldRow(field)
          }
          HStack(spacing: 12) {
            Button("Guardar") {
              model.saveConfig(draft.values, for: plugin)
              draft.values = [:]
              draft.load(plugin: plugin, store: model.config)
              draft.saved = true
            }
            .disabled(draft.values.isEmpty)
            Button("Borrar todo") {
              model.clearConfig(for: plugin)
              draft.values = [:]
              draft.load(plugin: plugin, store: model.config)
              draft.saved = false
            }
            .disabled(draft.storedKeys.isEmpty)
            if draft.saved {
              Text("Guardado").font(.system(size: 10)).foregroundStyle(.green)
            }
            Spacer()
          }
        }
      }
    }
    .card()
    .onAppear { draft.load(plugin: plugin, store: model.config) }
  }

  private func fieldRow(_ field: ConfigField) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        Text(field.label).font(.system(size: 11))
        if field.required == true {
          Text("obligatorio · o en .env").font(.system(size: 8.5))
            .foregroundStyle(.orange)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(.orange.opacity(0.14), in: Capsule())
        }
        if draft.storedKeys.contains(field.key) {
          Label("guardado", systemImage: "checkmark.circle.fill")
            .font(.system(size: 8.5))
            .foregroundStyle(.green)
        }
        Spacer()
      }
      Group {
        if field.secret == true {
          SecureField(field.placeholder ?? "valor", text: binding(field.key))
        } else {
          TextField(field.placeholder ?? "valor", text: binding(field.key))
        }
      }
      .textFieldStyle(.roundedBorder)
      .frame(maxWidth: 420)
    }
  }

  private func binding(_ key: String) -> Binding<String> {
    Binding(get: { draft.values[key] ?? "" },
            set: { draft.values[key] = $0; draft.saved = false })
  }
}

// MARK: - Acerca de

private struct AboutSettings: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      SettingsSectionCard(title: "BlobMusic") {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("Versión \(Core.BlobMusic.version)")
            .font(.system(size: 13, weight: .medium))
          Spacer()
        }
        Text("Cliente de música por plugins: cada plugin publica catálogos y fuentes, y la app reproduce lo que el plugin entrega como URL directa.")
          .font(.system(size: 11.5)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Divider().opacity(0.5)
        HStack(spacing: 24) {
          stat("\(model.plugins.count)", "plugins")
          stat("\(model.enabledPluginCount)", "activos")
          stat("\(model.rows.count)", "catálogos")
        }
      }

      SettingsSectionCard(title: "Configuración") {
        Text("Los valores de configuración de cada plugin se guardan por plugin y se envían en la cabecera X-Blob-Config de cada petición. Las claves marcadas como secretas se muestran siempre enmascaradas.")
          .font(.system(size: 11.5)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func stat(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value).font(.system(size: 20, weight: .semibold))
      Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
    }
  }
}

// MARK: - Piezas comunes

private struct SettingsSectionCard<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.system(size: 13, weight: .semibold))
      content
    }
    .card()
  }
}
