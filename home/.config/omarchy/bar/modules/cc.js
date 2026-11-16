.pragma library
// Palette Cotton Candy de l'ex-topbar eww (~/.config/eww/bar/eww.scss).
// Les scripts de données de l'îlot sont restés dans ~/.config/eww/bar/scripts (eww lui-même n'est plus lancé).

var bg = "#1a1626", bgLight = "#2a2340", selection = "#3a2f52", muted = "#5c5378"
var fg = "#f4e8f2", fgDim = "#8a7fa3", pink = "#f5a9d0", pinkBright = "#ffc8e3"
var cyan = "#7ee8f5", blue = "#8ecbff", red = "#ff5c7a"
var font = "JetBrainsMono Nerd Font"
var scripts = "~/.config/eww/bar/scripts/"

// alpha("#f5a9d0", 0.25) -> "#40f5a9d0" (rgba() du scss)
function alpha(hex, a) {
  var h = Math.round(a * 255).toString(16)
  return "#" + (h.length < 2 ? "0" + h : h) + hex.slice(1)
}

// :limit-width d'eww
function limit(text, n) {
  return text.length > n ? text.slice(0, n) + "…" : text
}
