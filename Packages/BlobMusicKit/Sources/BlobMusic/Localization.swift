import Foundation

/// Languages the UI can render. English is the default.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
  case en, es

  public var id: String { rawValue }

  /// Name shown in the picker, always written in that language.
  public var label: String {
    switch self {
    case .en: "English"
    case .es: "Español"
    }
  }
}

/// Tiny, dependency-free string table. Source strings are English; the
/// table only carries the Spanish alternative.
public enum L10n {
  nonisolated(unsafe) public static var language: AppLanguage = .en

  public static func t(_ english: String) -> String {
    guard language != .en else { return english }
    return spanish[english] ?? english
  }

  /// `t` + `String.format`, for the few sentences that carry numbers.
  public static func f(_ english: String, _ args: CVarArg...) -> String {
    String(format: t(english), arguments: args)
  }

  private static let spanish: [String: String] = [
    "ALBUMS": "ÁLBUMES",
    "Language": "Idioma",
    "English is the default; the app switches as soon as you pick.": "El inglés es el idioma por defecto; la app cambia en cuanto eliges.",
    "active": "activos",
    "search failed in %@": "búsqueda falló en %@",
    "ARTISTS": "ARTISTAS",
    "Queue": "Cola",
    "%d tracks": "%d pistas",
    "1 track": "1 pista",
    "%d sources": "%d fuentes",
    "1 source": "1 fuente",
    "%d plugins active": "%d plugins activos",
    "%d active plugins": "%d plugins activos",
    "querying %d plugins…": "consultando %d plugins…",
    "searching %@…": "buscando en %@…",
    "No results in %d active plugins.": "Sin resultados en %d plugins activos.",
    "%d results": "%d resultados",
    "%d results in %d plugins": "%d resultados en %d plugins",
    "%d genres · %d artists": "%d géneros · %d artistas",
    "Version %@": "Versión %@",
    "Add “%@” to…": "Añadir «%@» a…",
    "unreachable plugin: %@": "plugin inalcanzable: %@",
    "plugin responded %@": "plugin respondió %@",
    "%d of %d enabled": "%d de %d activos",
    "direct": "directo",
    "queued": "en cola",
    "torrent": "torrent",
    "%@ · %d-bit %@ · %d channels": "%@ · %d-bit %@ · %d canales",
    "Pick a few genres and artists. They shape your recommendations and search.": "Elige algunos géneros y artistas. Con eso ordenamos tus recomendaciones y la búsqueda.",
    "About": "Acerca de",
    "Add": "Añadir",
    "Add the current track to a playlist": "Añadir la pista actual a una playlist",
    "Add to playlist": "Añadir a playlist",
    "Add to queue": "Añadir a la cola",
    "Albums": "Álbumes",
    "Appearance": "Apariencia",
    "Artist": "Artista",
    "Artists": "Artistas",
    "Cancel": "Cancelar",
    "Classical": "Clásica",
    "Clear": "Vaciar",
    "Close": "Cerrar",
    "Configuration": "Configuración",
    "Configure in plugin": "Configurar en el plugin",
    "Continue listening": "Continuar escuchando",
    "Cover": "Portada",
    "Create": "Crear",
    "Create and add": "Crear y añadir",
    "Create one and add tracks by right-clicking → Add to playlist.": "Crea una y añade pistas con clic derecho → Añadir a playlist.",
    "Dark": "Oscuro",
    "Delete": "Borrar",
    "Each plugin has its own configuration page and stores its credentials. The app only installs and removes plugins: it never stores their keys or settings.": "Cada plugin tiene su propia página de configuración y guarda sus credenciales. La app solo importa y borra plugins: no guarda claves ni ajustes de ninguno.",
    "Electronic": "Electrónica",
    "Empty. Add tracks by right-clicking → Add to playlist.": "Vacía. Añade pistas con clic derecho → Añadir a playlist.",
    "Enabled": "Habilitado",
    "Exit focus mode (Esc)": "Salir del modo enfoque (Esc)",
    "Focus mode": "Modo enfoque",
    "Focus mode: just the music (⇧⌘F)": "Modo enfoque: solo la música (⇧⌘F)",
    "For you": "Para ti",
    "From album": "Del álbum",
    "Genres": "Géneros",
    "Go": "Ir",
    "Home": "Inicio",
    "Install": "Instalar",
    "Installed plugins": "Plugins instalados",
    "Light": "Claro",
    "Lyrics": "Letra",
    "Move down": "Mover abajo",
    "Move up": "Mover arriba",
    "Name": "Nombre",
    "New": "Nueva",
    "New playlist": "Nueva playlist",
    "New playlist…": "Nueva playlist…",
    "No catalog answered. If the plugin needs a key, set it in Settings → Plugins.": "Ningún catálogo respondió. Si el plugin pide una clave, configúrala en Ajustes → Plugins.",
    "No lyrics for this track": "Sin letra para esta pista",
    "No playlists yet.": "No hay playlists todavía.",
    "No plugin returned sources for this track.": "Ningún plugin devolvió fuentes para esta pista.",
    "No plugins installed. Paste a manifest URL below.": "Ningún plugin instalado. Pega la URL de un manifiesto abajo.",
    "No plugins. Install one in Settings → Plugins.": "Sin plugins. Instala uno en Ajustes → Plugins.",
    "Nothing playing": "Sin reproducción",
    "Open album": "Abrir álbum",
    "Open artist": "Abrir artista",
    "Play": "Reproducir",
    "Play now": "Reproducir ahora",
    "Playback engine": "Motor de reproducción",
    "Player": "Reproductor",
    "Plugin that provided the source": "Plugin que entregó la fuente",
    "Plugin-based music client: each plugin publishes catalogs and sources, and the app plays whatever the plugin returns as a direct URL.": "Cliente de música por plugins: cada plugin publica catálogos y fuentes, y la app reproduce lo que el plugin entrega como URL directa.",
    "Popular": "Populares",
    "Preferences, plugins and each plugin’s debrid": "Preferencias, plugins y debrid de cada plugin",
    "Quality": "Calidad",
    "Quality of the playing source": "Calidad de la fuente en reproducción",
    "Recommendations by genre": "Recomendaciones por género",
    "Reggaeton": "Reggaetón",
    "Reload": "Recargar",
    "Remove": "Quitar",
    "Remove from queue": "Quitar de la cola",
    "Results": "Resultados",
    "SONGS": "CANCIONES",
    "Search": "Buscar",
    "Search for a song, an artist…": "Busca una canción, un artista…",
    "Search…": "Buscar…",
    "Section": "Sección",
    "See all": "Ver todo",
    "Settings": "Ajustes",
    "Settings (⌘,)": "Ajustes (⌘,)",
    "Settings…": "Ajustes…",
    "Start": "Empezar",
    "Switch source without losing the playback position": "Cambiar la fuente sin perder el punto de reproducción",
    "System": "Sistema",
    "System output": "Salida del sistema",
    "The app plays the URL the plugin returns. Debrid and resampling live outside the app: the plugin picks the source and the system picks the output.": "La app reproduce la URL que entrega el plugin. El debrid y el resampling viven fuera de la app: el plugin decide la fuente y el sistema elige la salida.",
    "The lyrics plugin found no match.": "El plugin de letras no encontró coincidencia.",
    "The player always uses its own backdrop; the theme applies to list screens and settings.": "El reproductor usa siempre su propio fondo; el tema afecta a las pantallas de lista y a los ajustes.",
    "The plugin returned no tracks for this album.": "El plugin no devolvió pistas para este álbum.",
    "The queue is empty. Add tracks by right-clicking → Add to queue.": "La cola está vacía. Añade pistas con clic derecho → Añadir a la cola.",
    "Theme": "Tema",
    "Then add tracks from the context menu or with Add.": "Después añade pistas desde el menú contextual o con Añadir.",
    "Welcome": "Bienvenido",
    "What you play shows up here.": "Lo que reproduzcas aparecerá aquí.",
    "Your library": "Tu biblioteca",
    "catalogs": "catálogos",
    "loading artists…": "cargando artistas…",
    "loading tracks…": "cargando pistas…",
    "loading…": "cargando…",
    "no URL: the plugin must resolve it with its debrid (plugin page)": "sin URL: el plugin debe resolverla con su debrid (página del plugin)",
    "no output device": "sin dispositivo de salida",
    "no source": "sin fuente",
    "no source answered: try another quality": "ninguna fuente respondió: prueba otra calidad",
    "pick a track on Home": "elige una pista en Inicio",
    "plugin did not answer in time": "el plugin no respondió a tiempo",
    "plugin offers no compatible resources": "el plugin no ofrece recursos compatibles",
    "plugin returned invalid JSON": "el plugin devolvió JSON inválido",
    "querying plugins…": "consultando plugins…",
    "that source is not delivering audio yet: wait or choose another quality": "esa fuente todavía no entrega audio: espera o elige otra calidad",
    "unknown sample rate": "frecuencia desconocida",
  ]
}

/// Shorthand used across the views.
public func t(_ english: String) -> String { L10n.t(english) }

/// "1 track" / "N tracks", localized.
public func trackCountText(_ n: Int) -> String {
  n == 1 ? t("1 track") : L10n.f("%d tracks", n)
}

/// "1 source" / "N sources", localized.
public func sourceCountText(_ n: Int) -> String {
  n == 1 ? t("1 source") : L10n.f("%d sources", n)
}
