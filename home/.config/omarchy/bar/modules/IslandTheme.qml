import QtQuick
import Quickshell
import Quickshell.Io

// Palette de l'îlot (rôles Material You) tirée du thème Omarchy actif : colors.toml, relu à chaque changement de
// thème (omarchy-theme-set réécrit theme.name). Les valeurs par défaut sont celles de caelestia-windows.
QtObject {
  id: theme

  // Couleurs du thème (accent, background, foreground, cyan…) en objets color
  property var c: ({})

  function hex(s) {
    return Qt.rgba(parseInt(s.substr(1, 2), 16) / 255, parseInt(s.substr(3, 2), 16) / 255, parseInt(s.substr(5, 2), 16) / 255, 1)
  }
  function pick(key, fallback) { return c[key] || (typeof fallback === "string" ? hex(fallback) : fallback) }
  // p de b dans a (comme {{ mix a b p }} des modèles Omarchy)
  function mix(a, b, p) { return Qt.rgba(a.r * (1 - p) + b.r * p, a.g * (1 - p) + b.g * p, a.b * (1 - p) + b.b * p, 1) }
  function alpha(col, a) { return Qt.rgba(col.r, col.g, col.b, col.a * a) }

  readonly property color background: pick("background", "#211f26")
  readonly property color foreground: pick("foreground", "#e6e0e9")

  readonly property color primary: pick("accent", "#cfbdfe")
  readonly property color inkPrimary: pick("darker_background", "#36265d")
  readonly property color primaryContainer: mix(primary, background, 0.7)
  readonly property color inkPrimaryContainer: pick("bright_foreground", foreground)
  readonly property color secondaryContainer: pick("selection", "#4a4458")
  readonly property color inkSecondaryContainer: foreground
  readonly property color tertiary: pick("cyan", "#efb8c8")
  readonly property color tertiaryContainer: mix(tertiary, background, 0.72)
  readonly property color inkTertiaryContainer: pick("bright_foreground", foreground)
  readonly property color surface: pick("darker_background", "#141218")
  readonly property color surfaceLow: pick("dark_background", "#1d1b20")
  readonly property color surfaceC: background
  readonly property color surfaceHigh: pick("lighter_background", "#2b2930")
  readonly property color surfaceHighest: mix(surfaceHigh, foreground, 0.1)
  readonly property color ink: foreground
  readonly property color inkVariant: pick("light_foreground", "#cac4d0")
  readonly property color outline: pick("dark_foreground", "#938f99")
  readonly property color outlineVariant: pick("muted", "#49454f")
  readonly property color error: pick("red", "#ffb4ab")
  // Micro en cours d'utilisation (le point orange d'iOS / macOS)
  readonly property color warning: pick("orange", pick("yellow", "#ffb86c"))

  readonly property string font: "Rubik"
  readonly property string icons: "JetBrainsMono Nerd Font"
  // Courbes --spring (léger dépassement) et --emph de caelestia-windows
  readonly property var spring: [0.34, 1.36, 0.5, 1, 1, 1]
  readonly property var emph: [0.05, 0.7, 0.1, 1, 1, 1]

  property FileView colors: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    printErrors: false
    onLoaded: {
      var next = {}
      text().split("\n").forEach(function(line) {
        var m = /^\s*([a-z_]+)\s*=\s*["']#([0-9a-fA-F]{6})["']/.exec(line)
        if (m) next[m[1]] = theme.hex("#" + m[2])
      })
      theme.c = next
    }
  }
  property FileView themeName: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); theme.colors.reload() }
  }
}
