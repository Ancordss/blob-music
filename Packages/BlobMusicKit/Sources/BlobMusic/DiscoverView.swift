import SwiftUI
import Core

struct DiscoverView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Descubrir").font(.system(size: 28, weight: .semibold))
            Text("\(model.plugins.count) plugins · \(model.rows.count) catálogos")
              .font(.system(size: 11)).foregroundStyle(.secondary)
          }
          Spacer()
          if model.loadingPlugins { ProgressView().controlSize(.small) }
          Button("Recargar") { Task { await model.reloadPlugins() } }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
        }

        if !model.pluginErrors.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(model.pluginErrors, id: \.self) { error in
              Text(error).font(.system(size: 11)).foregroundStyle(.orange)
            }
          }
        }

        if model.rows.isEmpty && !model.loadingPlugins {
          Text("Sin catálogos. Revisa que los plugins estén corriendo en Plugins.")
            .font(.system(size: 13)).foregroundStyle(.secondary)
        }

        ForEach(model.rows) { row in
          VStack(alignment: .leading, spacing: 8) {
            Text(row.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(row.items) { item in
              Button { Task { await model.open(item) } } label: {
                HStack(spacing: 12) {
                  RoundedRectangle(cornerRadius: 6)
                    .fill(model.currentTint.opacity(0.55))
                    .frame(width: 36, height: 36)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.system(size: 13.5, weight: .medium))
                    Text(item.artist ?? item.type).font(.system(size: 11)).foregroundStyle(.secondary)
                  }
                  Spacer()
                  Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6).padding(.horizontal, 8)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
      .padding(28)
    }
  }
}

struct SearchView: View {
  @EnvironmentObject private var model: AppModel

  private var results: [PluginItems.Item] {
    model.searchResults.isEmpty ? model.filteredItems : model.searchResults
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Buscar").font(.system(size: 28, weight: .semibold))
      HStack(spacing: 8) {
        TextField("Título o artista…", text: Binding(get: { model.query }, set: { model.query = $0 }))
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 420)
          .onSubmit { Task { await model.runSearch() } }
        Button("Buscar") { Task { await model.runSearch() } }
        if model.searching { ProgressView().controlSize(.small) }
      }

      if model.query.isEmpty {
        Text("Escribe y pulsa Buscar: consulta en paralelo a todos los plugins.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      } else if results.isEmpty && !model.searching {
        Text("Sin resultados en \(model.plugins.count) plugins.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }

      ScrollView {
        VStack(spacing: 0) {
          ForEach(results) { item in
            Button { Task { await model.open(item) } } label: {
              HStack {
                Text(item.name)
                Text(item.artist ?? "").foregroundStyle(.secondary).font(.system(size: 11))
                Spacer()
                Text(item.type).font(.system(size: 10)).foregroundStyle(.tertiary)
              }
              .padding(.vertical, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider()
          }
        }
      }
      Spacer()
    }
    .padding(28)
  }
}
