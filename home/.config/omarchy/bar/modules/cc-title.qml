import QtQuick
import "cc.js" as CC

// Fenêtre active : icône de l'appli (scripts/hypr window) + titre
Item {
  id: root
  property var bar
  property string moduleName
  property var settings

  readonly property var win: active.value || ({ title: "", icon: "" })

  visible: win.title !== ""
  implicitWidth: line.implicitWidth + 12
  implicitHeight: bar ? bar.barSize : 36

  Feed { id: active; command: CC.scripts + "hypr window" }

  Row {
    id: line
    anchors.verticalCenter: parent.verticalCenter
    x: 6
    spacing: 10

    CcText { text: root.win.icon; color: CC.pink; font.pixelSize: 15 }
    CcText { text: CC.limit(root.win.title, 60); color: CC.fgDim }
  }
}
