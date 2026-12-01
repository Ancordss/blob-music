import SwiftUI
import Core

/// Búsqueda global completa: consulta todos los plugins que declaran el extra
/// `search` y agrupa el resultado por plugin, para que se vea de dónde sale
/// cada pista.
struct SearchView: View {
  @EnvironmentObject private var model: AppModel
  @FocusState private var searchFocused: Bool

  private var genreRecommendations: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(t("Recommendations by genre"))
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(model.genres, id: \.self) { genre in
            Button(genre.uppercased()) {
              Task { await model.loadGenre(genre) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 13).frame(height: 30)
            .background(model.activeGenre == genre
                        ? Color.primary.opacity(0.14) : Color.primary.opacity(0.05), in: Capsule())
            .foregroundStyle(model.activeGenre == genre ? Color.primary : Color.secondary)
          }
        }
        .padding(.vertical, 2)
      }
      .defaultScrollAnchor(.leading)

      if model.genreLoading {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text(L10n.f("searching %@…", model.activeGenre))
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
      } else {
        ForEach(model.genreTracks) { item in
          MediaRow(item: item, pluginId: model.genrePluginId ?? "")
          Divider().opacity(0.4)
        }
      }
    }
    .card()
    .task {
      if model.genreTracks.isEmpty { await model.loadGenre(model.activeGenre) }
    }
  }

  private static func title(for type: String) -> String {
    switch type {
    case "album": return t("ALBUMS")
    case "artist": return t("ARTISTS")
    default: return t("SONGS")
    }
  }

  var body: some View {
    ScrollView {
      ContentColumn(spacing: 22) {
        PageHeader(title: t("Search"), subtitle: subtitle)

        GlobalSearchField(focused: $searchFocused)

        if model.query.isEmpty {
          genreRecommendations
        } else if model.searching && model.searchGroups.isEmpty {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L10n.f("querying %d plugins…", model.enabledPluginCount))
              .font(.system(size: 12)).foregroundStyle(.secondary)
          }
        } else if model.searchGroups.isEmpty {
          Text(L10n.f("No results in %d active plugins.", model.enabledPluginCount))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }

        ForEach(model.searchGroups) { group in
          VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
              Text(group.pluginName)
                .font(.system(size: 13, weight: .semibold))
              Text(L10n.f("%d results", group.items.count))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
              Spacer()
            }
            ForEach(["track", "album", "artist"], id: \.self) { type in
              var seen = Set<String>()
              let items = group.items.filter {
                guard $0.type == type else { return false }
                let key = $0.name.lowercased().filter { $0.isLetter || $0.isNumber }
                return seen.insert(key).inserted
              }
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
          Text(L10n.f("search failed in %@", id)).font(.system(size: 11)).foregroundStyle(.orange)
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
      return L10n.f("%d active plugins", model.enabledPluginCount)
    }
    let total = model.searchGroups.reduce(0) { $0 + $1.items.count }
    return L10n.f("%d results in %d plugins", total, model.searchGroups.count)
  }
}
