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
        PageHeader(title: t("Settings"), subtitle: t("Preferences, plugins and each plugin’s debrid")) {
          Picker(t("Section"), selection: $model.settingsSection) {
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
      SettingsSectionCard(title: t("Language")) {
        Picker(t("Language"), selection: $model.language) {
          ForEach(AppLanguage.allCases) { language in
            Text(language.label).tag(language)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
        Text(t("English is the default; the app switches as soon as you pick."))
          .font(.system(size: 11)).foregroundStyle(.tertiary)
      }

      SettingsSectionCard(title: t("Appearance")) {
        Picker(t("Theme"), selection: $model.theme) {
          ForEach(Theme.allCases) { theme in
            Text(theme.title).tag(theme)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
        Text(t("The player always uses its own backdrop; the theme applies to list screens and settings."))
          .font(.system(size: 11)).foregroundStyle(.tertiary)
      }

      SettingsSectionCard(title: "Audio (DSP)") {
        info(t("Playback engine"), "AVPlayer · streaming HTTP")
        info(t("System output"), model.audioOutputDescription)
        Text(t("The app plays the URL the plugin returns. Debrid and resampling live outside the app: the plugin picks the source and the system picks the output."))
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
        Text(t("Installed plugins"))
          .font(.system(size: 13, weight: .semibold))
        Text(L10n.f("%d of %d enabled", model.enabledPluginCount, model.plugins.count))
          .font(.system(size: 10)).foregroundStyle(.tertiary)
        Spacer()
        if model.loadingPlugins { ProgressView().controlSize(.small) }
        Button(t("Reload")) { Task { await model.reloadPlugins() } }
          .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
      }

      if model.plugins.isEmpty && !model.loadingPlugins {
        Text(t("No plugins installed. Paste a manifest URL below."))
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }

      ForEach(model.plugins) { plugin in
        PluginSettingsCard(plugin: plugin)
      }

      HStack(spacing: 8) {
        TextField("https://plugin.example/manifest.json", text: $model.newPluginURL)
          .textFieldStyle(.roundedBorder)
          .onSubmit { install() }
        Button(t("Install")) { install() }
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

/// Un plugin con su interruptor, su origen y el enlace a su propia página de
/// configuración. La app no guarda credenciales: cada plugin las administra.
private struct PluginSettingsCard: View {
  @EnvironmentObject private var model: AppModel
  let plugin: InstalledPlugin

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
        Toggle(t("Enabled"), isOn: Binding(
          get: { plugin.enabled },
          set: { enabled in Task { await model.setPluginEnabled(enabled, for: plugin.id) } }))
          .toggleStyle(.switch)
          .controlSize(.mini)
          .tint(.green)
        Button(t("Remove")) { Task { await model.removePlugin(plugin.id) } }
          .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.orange)
      }

      Divider().opacity(0.5)

      HStack(spacing: 12) {
        Button {
          model.openConfig(for: plugin)
        } label: {
          Label(t("Configure in plugin"), systemImage: "gearshape")
            .font(.system(size: 11.5))
        }
        Text(plugin.manifest.configUrl ?? "/")
          .font(.system(size: 10, design: .monospaced))
          .foregroundStyle(.tertiary)
        Spacer()
      }
    }
    .card()
  }
}

// MARK: - Acerca de

private struct AboutSettings: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      SettingsSectionCard(title: "BlobMusic") {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(L10n.f("Version %@", Core.BlobMusic.version))
            .font(.system(size: 13, weight: .medium))
          Spacer()
        }
        Text(t("Plugin-based music client: each plugin publishes catalogs and sources, and the app plays whatever the plugin returns as a direct URL."))
          .font(.system(size: 11.5)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Divider().opacity(0.5)
        HStack(spacing: 24) {
          stat("\(model.plugins.count)", "plugins")
          stat("\(model.enabledPluginCount)", t("active"))
          stat("\(model.rows.count)", t("catalogs"))
        }
      }

      SettingsSectionCard(title: t("Configuration")) {
        Text(t("Each plugin has its own configuration page and stores its credentials. The app only installs and removes plugins: it never stores their keys or settings."))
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
