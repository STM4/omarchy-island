import QtQuick
import "cc.js" as CC

Text {
  anchors.verticalCenter: parent ? parent.verticalCenter : undefined
  textFormat: Text.PlainText
  color: CC.fg
  font.family: CC.font
  font.pixelSize: 13

  Behavior on color { ColorAnimation { duration: 200 } }
}
