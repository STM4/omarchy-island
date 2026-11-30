// Notification card. Pure presentational — no service, Notification, or
// ListModel references. The popup container drives lifetime; the history
// panel drives static rendering. Both use the same component.

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import qs.Commons
import qs.Ui
import "../NotificationLogic.js" as NotificationLogic

BorderSurface {
  id: root

  property string app: ""
  property string appIcon: ""
  property string summary: ""
  property string body: ""
  property string image: ""
  // Nerd Font glyph rendered in the icon slot when no real icon is set.
  // Used by omarchy-notification-send so user-action toasts (`Silenced
  // notifications` etc.) show their bell/lock/etc. glyph without leaking
  // into the summary text.
  property string glyph: ""
  // NotificationUrgency: Low=0, Normal=1, Critical=2 (upstream).
  property int urgency: 1
  property double timestamp: 0
  property int cornerRadius: 0

  // System monospace font injected by the container.
  property string fontFamily: ""

  readonly property bool hovered: hoverTracker.hovered

  // Réponse directe (notifications qui la proposent) : champ de verre sous le texte. replyStarted() demande
  // le clavier au conteneur, qui le rend à replySent / replyCancelled (Entrée / Échap).
  property bool replyable: false
  property string replyPlaceholder: ""

  signal closeRequested()
  signal cardClicked()
  signal replyStarted()
  signal replySent(string text)
  signal replyCancelled()
  // Prefer per-notification media/avatar data, then fall back to the app icon.
  // The `check` flag avoids Qt's missing-texture placeholder for unknown names.
  readonly property string smallIconSource: image.length > 0 ? image : iconSource(appIcon)
  readonly property bool hasGlyph: glyph.length > 0
  readonly property bool compactGlyph: NotificationLogic.shouldRenderCompactGlyph(glyph, smallIconSource, singleLineToast)
  readonly property bool hasSmallIcon: smallIconSource.length > 0
  readonly property bool summaryStartsWithGlyph: NotificationLogic.summaryStartsWithGlyph(summary)
  readonly property bool singleLineToast: sanitizedBody.length === 0
  readonly property bool collapseRedundantIcon: singleLineToast && !hasGlyph && summaryStartsWithGlyph
  readonly property string sanitizedBody: sanitizeBody(body)
  readonly property string styledBody: NotificationLogic.styledBody(body, app, appIcon)

  // Liquid Glass d'Apple (bannières d'iOS) : verre neutre, texte blanc, aucune couleur d'accent ;
  // seule une notification critique teinte le verre en rouge
  readonly property bool critical: urgency === 2
  readonly property color ink: "#ffffff"
  readonly property color inkSecondary: critical ? "#ffb3c0" : "#a6ffffff"

  // Temps restant (1 → 0) fourni par le popup ; -1 = pas de barre.
  property real progress: -1

  // Source de lumière du reflet (vecteur unitaire, centre → lumière) : en haut à gauche au repos, suit le
  // curseur au survol et balaie la carte à son arrivée, comme le reflet de Liquid Glass quand on incline
  // l'iPhone (liquidglassdesign.com). Animée en vecteur pour tourner par le chemin le plus court.
  readonly property real restX: -Math.SQRT1_2
  readonly property real restY: -Math.SQRT1_2
  property real lightX: 0.9
  property real lightY: 0.44
  readonly property real targetX: hovered ? hoverTracker.point.position.x - width / 2 : restX
  readonly property real targetY: hovered ? hoverTracker.point.position.y - height / 2 : restY
  onTargetXChanged: aimLight()
  onTargetYChanged: aimLight()
  function aimLight() {
    var n = Math.hypot(targetX, targetY)
    if (n > 0.001) { lightX = targetX / n; lightY = targetY / n }
  }
  Behavior on lightX { NumberAnimation { duration: Style.duration(root.hovered ? 160 : 900); easing.type: Easing.OutCubic } }
  Behavior on lightY { NumberAnimation { duration: Style.duration(root.hovered ? 160 : 900); easing.type: Easing.OutCubic } }
  Component.onCompleted: aimLight()   // départ en bas à droite → glisse vers le repos : le reflet balaie la carte
  // Angle du dégradé de bord : sa première couleur (la plus vive) se place côté lumière
  readonly property real specAngle: Math.atan2(lightY, lightX) * 180 / Math.PI + 180

  // Reflet spéculaire du bord : vif côté lumière et à l'opposé, presque éteint entre les deux
  readonly property var cardBorderSpec: ({
    color: "#40ffffff",
    widths: { top: 1.5, right: 1.5, bottom: 1.5, left: 1.5 },
    gradient: { angle: specAngle, enabled: true,
                colors: critical ? ["#e6ff9db0", "#40ff5c7a", "#1aff5c7a", "#8cff9db0"] : ["#ffffffff", "#40ffffff", "#0dffffff", "#80ffffff"] }
  })

  function sanitizeBody(s) {
    return NotificationLogic.sanitizeBody(s, app, appIcon)
  }

  function iconSource(icon) {
    var value = String(icon || "")
    if (value.length === 0) return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    return Quickshell.iconPath(value, true)
  }

  implicitWidth: Style.space(380)
  // Add vertical border insets so mainColumn (inset by border on top/left/right)
  // doesn't push content under the bottom edge.
  implicitHeight: mainColumn.implicitHeight + borderTop + borderBottom
  radius: 26
  // Verre : très translucide, le flou de l'arrière-plan vient de Hyprland (layer_rule omarchy-notifications
  // dans ~/.config/hypr/eww.lua, qui ne floute que les pixels d'alpha > 0,25 : le verre oui, l'ombre non)
  gradient: Gradient {
    GradientStop { position: 0.0; color: root.critical ? "#59703040" : "#4d5a5a64" }
    GradientStop { position: 0.5; color: root.critical ? "#4d3a1a22" : "#4d26262c" }
    GradientStop { position: 1.0; color: root.critical ? "#593a1a22" : "#59202026" }
  }
  borderSpec: cardBorderSpec

  // Ombre portée douce sous le verre (z < 0 : dessinée sous la carte)
  RectangularShadow {
    z: -1
    anchors.fill: parent
    radius: Math.min(root.radius, root.height / 2)
    blur: 28
    offset: Qt.vector2d(0, 8)
    color: "#2e000000"
  }

  // Épaisseur du verre : lueur qui s'éteint du bord vers l'intérieur
  Repeater {
    model: [0.15, 0.1, 0.06, 0.035, 0.015]
    Rectangle {
      required property real modelData
      required property int index
      anchors.fill: parent
      anchors.margins: 1 + index
      radius: Math.max(0, root.radius - 1 - index)
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(1, 1, 1, modelData)
    }
  }

  // Lustre : lumière prise dans l'épaisseur du verre, plus forte du côté de la source
  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, root.radius - 1)
    gradient: Gradient {
      GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.07 + 0.05 * Math.max(0, -root.lightY)) }
      GradientStop { position: 0.38; color: "transparent" }
      GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.03 * Math.max(0, root.lightY)) }
    }
  }

  // Tache de lumière douce côté source : sous le curseur au survol, sur le bord au repos
  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeWidth: 0
      fillGradient: RadialGradient {
        readonly property real spotX: root.hovered ? hoverTracker.point.position.x : root.width * 0.12
        readonly property real spotY: root.hovered ? hoverTracker.point.position.y : 0
        centerX: spotX; centerY: spotY; focalX: spotX; focalY: spotY
        centerRadius: 170; focalRadius: 0
        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, root.hovered ? 0.16 : 0.08) }
        GradientStop { position: 1.0; color: "transparent" }
      }
      PathRectangle { x: 0; y: 0; width: root.width; height: root.height; radius: root.radius }
    }
  }

  HoverHandler { id: hoverTracker }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) {
        root.closeRequested()
      } else {
        root.cardClicked()
      }
    }
  }

  // Barre de temps restant en bas
  Rectangle {
    visible: root.progress >= 0
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.bottomMargin: 4
    anchors.leftMargin: root.radius  // hors des coins arrondis
    width: Math.max(0, (parent.width - 2 * root.radius) * root.progress)
    height: 2
    radius: 1
    color: "#66ffffff"
  }

  ColumnLayout {
    id: mainColumn
    // Inset by the card border so the content doesn't paint over the card's
    // outer border.
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: root.borderTop
    anchors.leftMargin: root.borderLeft
    anchors.rightMargin: root.borderRight
    spacing: 0

    // Text content.
    RowLayout {
      Layout.fillWidth: true
      Layout.leftMargin: Style.space(root.singleLineToast ? 18 : 14)
      Layout.rightMargin: Style.space(18)
      Layout.topMargin: root.singleLineToast ? Style.space(9) : Style.space(13)
      Layout.bottomMargin: root.singleLineToast ? Style.space(9) : Style.space(13)
      spacing: root.collapseRedundantIcon ? 0 : (root.compactGlyph ? Style.space(8) : Style.space(12))

      Item {
        id: smallIconSlot
        Layout.preferredWidth: visible ? Style.space(40) : 0
        Layout.preferredHeight: visible ? Style.space(40) : 0
        Layout.alignment: Qt.AlignVCenter
        // Hide the slot when the icon failed to resolve (themed-icon name
        // not in the user's icon theme) AND we don't have a glyph fallback
        // — prevents rendering Qt's pink broken-image placeholder.
        visible: !root.collapseRedundantIcon && !root.compactGlyph && (root.hasSmallIcon || root.hasGlyph) && (root.hasGlyph || smallIconImage.status !== Image.Error)

        // Pastille de verre derrière le glyphe ; une vraie icône d'appli s'affiche nue, comme sur iOS
        Rectangle {
          anchors.fill: parent
          visible: glyphFallback.visible
          radius: 11
          color: "#1fffffff"
          border.width: 1
          border.color: "#33ffffff"
        }

        Image {
          id: smallIconImage
          anchors.fill: parent
          anchors.margins: 1
          source: root.smallIconSource
          sourceSize.width: smallIconSlot.width * Screen.devicePixelRatio
          sourceSize.height: smallIconSlot.height * Screen.devicePixelRatio
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          smooth: true
          visible: !root.hasGlyph || smallIconImage.status === Image.Ready
        }

        // Glyph fallback (Nerd Font character) when no image icon is
        // available. Used by omarchy-notification-send's `-g` flag.
        Text {
          id: glyphFallback
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: root.hasGlyph && smallIconImage.status !== Image.Ready
          text: root.glyph
          color: root.ink
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: Style.font.displayLarge
        }
      }

      Text {
        textFormat: Text.PlainText
        Layout.alignment: Qt.AlignVCenter
        visible: root.compactGlyph
        text: root.glyph
        color: root.ink
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: Style.font.icon
      }

      ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: root.app.length > 0 && !root.singleLineToast
          text: root.app
          color: root.inkSecondary
          font.family: "Rubik"
          font.pixelSize: Style.font.title - 2
          elide: Text.ElideRight
        }

        Text {
          // The spec defines the summary as a single line of plain text, so
          // AutoText could only ever promote a hostile string to rich text.
          // The body below is StyledText on purpose — see Service.qml's
          // bodyMarkupSupported — and is stripped in NotificationLogic.
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: root.summary.length > 0
          text: root.summary
          font.family: "Rubik"
          color: root.ink
          font.pixelSize: Style.font.title
          font.weight: Font.DemiBold
          wrapMode: Text.WordWrap
          elide: Text.ElideRight
          maximumLineCount: 2
        }

        Text {
          Layout.fillWidth: true
          Layout.topMargin: Style.space(2)
          visible: root.sanitizedBody.length > 0
          text: root.styledBody
          textFormat: Text.StyledText
          font.family: "Rubik"
          color: "#d9ffffff"
          font.pixelSize: Style.font.title
          wrapMode: Text.WordWrap
          elide: Text.ElideRight
          maximumLineCount: 3
        }
      }
    }

    Rectangle {
      id: replyField
      visible: root.replyable
      Layout.fillWidth: true
      Layout.leftMargin: Style.space(14)
      Layout.rightMargin: Style.space(14)
      Layout.bottomMargin: Style.space(12)
      Layout.preferredHeight: Style.space(36)
      radius: height / 2
      color: replyInput.activeFocus ? "#2effffff" : "#1affffff"
      border.width: 1
      border.color: replyInput.activeFocus ? "#80ffffff" : "#33ffffff"

      Behavior on color { ColorAnimation { duration: 150 } }
      Behavior on border.color { ColorAnimation { duration: 150 } }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: { root.replyStarted(); replyInput.forceActiveFocus() }
      }

      TextInput {
        id: replyInput
        x: Style.space(14)
        width: parent.width - x - sendButton.width - Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        color: root.ink
        selectionColor: "#59ffffff"
        font.family: "Rubik"
        font.pixelSize: Style.font.title
        clip: true
        onAccepted: if (text.trim() !== "") { root.replySent(text); text = "" }
        Keys.onEscapePressed: { text = ""; focus = false; root.replyCancelled() }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          visible: replyInput.text === ""
          text: root.replyPlaceholder || "Répondre…"
          color: root.inkSecondary
          font: replyInput.font
          textFormat: Text.PlainText
        }
      }

      // Envoyer : apparaît dès qu'il y a du texte
      Rectangle {
        id: sendButton
        anchors.right: parent.right
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        width: parent.height - Style.space(8)
        height: width
        radius: width / 2
        color: "#e6ffffff"
        scale: replyInput.text.trim() !== "" ? 1 : 0
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }

        Text {
          anchors.centerIn: parent
          text: "\u{F048A}"
          color: "#202026"
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: Style.font.title
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: replyInput.accepted() }
      }
    }
  }

}
