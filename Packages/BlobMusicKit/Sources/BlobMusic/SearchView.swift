import SwiftUI
import Core

/// Búsqueda global completa: consulta todos los plugins que declaran el extra
/// `search` y agrupa el resultado por plugin, para que se vea de dónde sale
/// cada pista.
struct SearchView: View {
  @EnvironmentObject private var model: AppModel
  @FocusState private var searchFocused: Bool

  private static func title(for type: String) -> String {
    switch type {
    case "album": return "ÁLBUMES"
    case "artist": return "ARTISTAS"
    default: return "CANCIONES"
    }
  }

  var body: some View {
    ScrollView {
      ContentColumn(spacing: 22) {
        PageHeader(title: "Buscar", subtitle: subtitle)

        GlobalSearchField(focused: $searchFocused)

        if model.query.isEmpty {
          Text("Escribe y pulsa Intro: se consulta a todos los plugins a la vez.")
            .font(.system(size: 12)).foregroundStyle(.secondary)
        } else if model.searching && model.searchGroups.isEmpty {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("consultando \(model.enabledPluginCount) plugins…")
              .font(.system(size: 12)).foregroundStyle(.secondary)
          }
        } else if model.searchGroups.isEmpty {
          Text("Sin resultados en \(model.enabledPluginCount) plugins activos.")
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }

        ForEach(model.searchGroups) { group in
          VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
              Text(group.pluginName)
                .font(.system(size: 13, weight: .semibold))
              Text("\(group.items.count) resultados")
                .font(.system(size: 10)).foregroundStyle(.tertiary)
              Spacer()
            }
            ForEach(["track", "album", "artist"], id: \.self) { type in
              let items = group.items.filter { $0.type == type }
              if !items.isEmpty {
                Text(Self.title(for: type))
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundStyle(.tertiary)
                  .padding(.top, 6)
                ForEach(items) { item in
                  MediaRow(item: item, pluginId: group.pluginId)
                  Divider().opacity(0.4)
                }
              }
            }
          }
          .card()
        }

        ForEach(model.searchFailures, id: \.self) { id in
          Text("búsqueda falló en \(id)").font(.system(size: 11)).foregroundStyle(.orange)
        }
      }
    }
    .onAppear {
      if model.consumeSearchFocus() { searchFocused = true }
    }
    .onChange(of: model.searchFocusTick) { _, _ in
      if model.consumeSearchFocus() { searchFocused = true }
    }
  }

  private var subtitle: String {
    guard !model.searchGroups.isEmpty else {
      return "\(model.enabledPluginCount) plugins activos"
    }
    let total = model.searchGroups.reduce(0) { $0 + $1.items.count }
    return "\(total) resultados en \(model.searchGroups.count) plugins"
  }
}
