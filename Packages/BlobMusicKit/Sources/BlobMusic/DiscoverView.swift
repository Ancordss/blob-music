import SwiftUI
import Core

struct DiscoverView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack(alignment: .firstTextBaseline) {
          Text("Descubrir").font(.system(size: 28, weight: .semibold))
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

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Buscar").font(.system(size: 28, weight: .semibold))
      TextField("Título o artista…", text: Binding(get: { model.query }, set: { model.query = $0 }))
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: 420)

      if model.query.isEmpty {
        Text("Escribe para filtrar lo que publican tus plugins.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      } else if model.filteredItems.isEmpty {
        Text("Sin resultados en \(model.plugins.count) plugins.").font(.system(size: 12))
          .foregroundStyle(.secondary)
      }

      ScrollView {
        VStack(spacing: 0) {
          ForEach(model.filteredItems) { item in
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
