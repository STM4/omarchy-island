import QtQuick
import "cc.js" as CC

// Bouton de la barre aux styles de l'ex-topbar eww :
//   framed (.module)              : fond bg-light, contour rose au survol
//   !framed (.clock, .desk-btn)   : fond seulement au survol ; fill: false (.logo) : jamais
Item {
  id: pill

  property var bar
  property string tooltip: ""
  property string onLeft: ""
  property string onMiddle: ""
  property string onRight: ""
  property string onScrollUp: ""
  property string onScrollDown: ""
  property bool framed: true
  property bool fill: true
  property int padding: 12
  property int gap: 4
  property int radius: 10
  property var registeredBar: null
  readonly property bool hovered: mouse.containsMouse
  readonly property bool tooltipHovered: hovered
  default property alias content: row.data
  property alias spacing: row.spacing

  implicitWidth: row.implicitWidth + 2 * (padding + gap)
  implicitHeight: bar ? bar.barSize : 36

  // Clic gauche : la barre l'intercepte (glisser-déposer des modules) puis le renvoie ici
  function triggerPress(button) { act(button) }

  function act(button) {
    if (bar) bar.hideTooltip(pill)
    var cmd = button === Qt.MiddleButton ? onMiddle
            : button === Qt.RightButton ? onRight
            : onLeft
    if (cmd && bar) bar.run(cmd)
  }

  function syncClickRegistration() {
    if (registeredBar) registeredBar.unregisterClickTarget(pill)
    registeredBar = bar
    if (registeredBar) registeredBar.registerClickTarget(pill)
  }

  onBarChanged: syncClickRegistration()
  Component.onDestruction: if (registeredBar) registeredBar.unregisterClickTarget(pill)

  Rectangle {
    anchors.fill: parent
    anchors.leftMargin: pill.gap
    anchors.rightMargin: pill.gap
    anchors.topMargin: 5
    anchors.bottomMargin: 5
    radius: pill.radius
    color: pill.fill && pill.hovered ? CC.alpha(CC.selection, 0.8)
         : pill.framed ? CC.alpha(CC.bgLight, 0.75) : "transparent"
    border.width: pill.framed ? 1 : 0
    border.color: pill.hovered ? CC.alpha(CC.pink, 0.25) : CC.alpha(CC.fg, 0.04)

    Behavior on color { ColorAnimation { duration: 200 } }
    Behavior on border.color { ColorAnimation { duration: 200 } }
  }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: 8
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    onClicked: function(m) { pill.act(m.button) }
    onWheel: function(w) {
      var cmd = w.angleDelta.y > 0 ? pill.onScrollUp : pill.onScrollDown
      if (cmd && pill.bar) pill.bar.run(cmd)
    }
    onEntered: if (pill.bar && pill.tooltip) pill.bar.showTooltip(pill, pill.tooltip)
    onExited: if (pill.bar) pill.bar.hideTooltip(pill)
  }
}
