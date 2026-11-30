import QtQuick
import "cc.js" as CC

// Fond d'écran neo-matrix (scripts/matrix bascule vers la variante X-matrix du fond) : rose quand il est actif
Pill {
  id: root
  property string moduleName
  property var settings

  framed: false
  padding: 6
  gap: 2
  radius: 8
  tooltip: "Fond d'écran neo-matrix"
  onLeft: CC.scripts + "matrix"

  Feed { id: status; command: CC.scripts + "matrix status"; interval: 1000; value: "off" }

  CcText {
    text: "\u{F0628}"
    color: root.hovered ? CC.cyan : status.value === "on" ? CC.pink : CC.fgDim
  }
}
