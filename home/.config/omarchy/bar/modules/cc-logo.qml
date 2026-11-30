import QtQuick
import "cc.js" as CC

Pill {
  id: root
  property string moduleName
  property var settings

  framed: false
  fill: false
  padding: 5
  gap: 2
  tooltip: "Menu Omarchy"
  onLeft: "omarchy-menu toggle"

  CcText { text: ""; font.pixelSize: 18; color: root.hovered ? CC.cyan : CC.pink }
}
