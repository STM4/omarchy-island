import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "cc.js" as CC

// Îlot façon caelestia-windows : pilule accrochée au bord haut de l'écran (coins concaves) qui s'ouvre
// en panneau à onglets (IslandPanel : Accueil, Média, Performance, Apps, Outils, Chat ; molette pour changer d'onglet).
// Pilule repliée : contenu selon l'onglet où l'îlot a été laissé (Accueil / Média / Performance, Apps, Outils et Chat = Accueil),
// boutons son et micro ; clic = ouvrir, molette = volume, clic droit = son coupé, clic milieu = micro coupé ;
// sur la pochette (onglet Média) : clic = lecture/pause, clic droit = morceau suivant.
// L'îlot est sa propre fenêtre layer-shell ; dans la barre, ce module ne laisse qu'un trou
// (`island` : Bar.qml coupe sa pilule de fond autour).
Item {
  id: root
  // Couleurs du thème Omarchy actif (suivies en direct), police et courbes d'animation
  IslandTheme { id: m3 }
  property var bar
  property string moduleName
  property var settings
  readonly property bool island: true
  // Le trou dans la barre ne réagit pas aux clics (cf. moduleTargetClickable de Bar.qml)
  readonly property bool pressable: false

  property bool open: false
  property date now: new Date()
  readonly property var w: weather.value || ({ icon: "\u{F05AA}", temp: "--", feels: "--", max: "--", min: "--", desc: "Météo indisponible",
                                              place: "", humidity: "--", wind: "--", sunrise: "--:--", sunset: "--:--" })
  readonly property var n: notifs.value || ({ n: 0, dnd: false, list: [] })
  readonly property var vol: volume.value || ({ vol: 0, muted: false, mic: 0, mic_muted: false })
  // Profil des ventilateurs pour la pilule de l'onglet Performance (« Manuel » si les canaux ne suivent aucun profil)
  readonly property string fanLabel: {
    var p = panel.profiles.find(x => x.id === panel.fanProfile)
    return p ? p.label : panel.fanList.length ? "Manuel" : "--"
  }
  readonly property var claude: claudeUsage.value || ({ ok: false, plan: "", session: 0, session_reset: "", week: 0, week_reset: "",
                                                      tk_today: { in: "-", out: "-", cache: "-" }, tk_week: { in: "-", out: "-", cache: "-" } })
  readonly property var music: musicMeta.value || ({ title: "", artist: "", album: "", cover: "", source: "" })
  readonly property bool playing: playerStatus.value === "Playing"
  readonly property var wifi: wifiStatus.value || ({ ssid: "", signal: 0, ip: "", icon: "\u{F092E}" })

  // Applis de la pilule repliée sur l'onglet Apps (ids de fichiers .desktop, dans l'ordre)
  readonly property var pillApps: ["firefox", "spotify", "discord", "steam", "com.obsproject.Studio"]

  readonly property int flare: 14
  // Du bord de l'écran au bas de la barre (qui flotte 8 px sous le bord)
  readonly property int pillHeight: (bar ? bar.barSize : 36) + 8
  readonly property size panelSize: Qt.size(1050, 640)

  // Pas de locale fr_FR installée (cf. scripts/calendar)
  readonly property var days: ["Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi"]
  readonly property var months: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
  readonly property var monthsShort: ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]

  // Le trou dans la barre suit la largeur de l'îlot, ouvert compris : les pilules de la barre s'écartent
  implicitWidth: (open ? panelSize.width : pill.implicitWidth) + 2 * flare
  implicitHeight: bar ? bar.barSize : 36

  Behavior on implicitWidth { NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }

  onOpenChanged: {
    // L'onglet et le calendrier déplié restent comme on les a laissés (l'onglet survit aussi à un redémarrage)
    panel.monthOffset = 0
    panel.picking = false
    panel.folderOpen = ""
    panel.wifiPending = ""
    if (open && bar) bar.run(CC.scripts + "notifs seen" + (panel.page === 1 ? "; " + CC.scripts + "network scan" : ""))
  }

  Timer { interval: 5000; running: true; repeat: true; onTriggered: root.now = new Date() }

  // Mode fusionné (bouton de la pilule) : la barre ne réserve plus sa bande, les fenêtres montent sous l'îlot.
  // Fichier absent = fusionné ; le bouton écrit 0/1, FileView relit et Bar.qml lit `merged`.
  readonly property string mergedFile: Quickshell.env("HOME") + "/.local/state/omarchy/island-merged"
  property bool merged: true
  FileView {
    path: root.mergedFile
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.merged = text().trim() !== "0"
  }
  // calendar weather sert son cache de 10 min (wttr.in)
  Feed { id: weather; command: CC.scripts + "calendar weather"; interval: 600000 }
  Feed { id: notifs; command: CC.scripts + "notifs"; interval: 2000 }
  Feed { id: wifiStatus; command: CC.scripts + "network status"; interval: 5000 }
  // Lecteur actif (playerctld) : métadonnées à chaque changement de morceau, état de lecture, mini-égaliseur
  Feed { id: musicMeta; command: CC.scripts + "music meta" }
  Feed { id: playerStatus; command: "playerctl -p playerctld -F status 2>/dev/null"; value: "Stopped" }
  // Égaliseur de la pilule : seulement pendant la lecture, îlot fermé sur l'onglet Média
  Feed { id: miniCava; command: CC.scripts + "cava"; active: root.playing && panel.page === 1 && !root.open; value: "" }
  // Limites du forfait Claude (cache de 4 min dans le script) : la pilule les signale dès 80 %
  Feed { id: claudeUsage; command: CC.scripts + "claude"; interval: 120000 }
  // Réémis à chaque changement côté PipeWire : la molette se voit tout de suite
  Feed { id: volume; command: CC.scripts + "volume" }
  // État des bureaux, réémis à chaque événement Hyprland utile
  Feed { id: workspaces; command: CC.scripts + "hypr workspaces"; value: [] }

  component PText: Text {
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    color: m3.ink
    font.family: m3.font
    font.pixelSize: 13
    textFormat: Text.PlainText
  }

  // Bouton de la pilule : coupe / rétablit le son ou le micro (rouge quand coupé), volume à côté si label
  component MuteButton: Rectangle {
    id: muteButton
    property string icon
    property bool muted
    property string label
    property string command
    property color tint: muted ? m3.error : m3.ink

    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    width: muteRow.implicitWidth + 14
    height: 26
    radius: 13
    color: muteMouse.containsMouse ? m3.surfaceHigh : "transparent"

    Behavior on color { ColorAnimation { duration: 150 } }

    Row {
      id: muteRow
      anchors.centerIn: parent
      spacing: 5
      Text { anchors.verticalCenter: parent.verticalCenter; text: muteButton.icon; font.family: m3.icons; font.pixelSize: 16; color: muteButton.tint }
      Text { anchors.verticalCenter: parent.verticalCenter; visible: muteButton.label !== ""; text: muteButton.label; font.family: m3.font; font.pixelSize: 13; color: muteButton.muted ? m3.outline : m3.ink }
    }
    MouseArea { id: muteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.bar) root.bar.run(muteButton.command) }
  }

  // Coin concave qui raccorde la pilule au bord de l'écran ; mirrored : celui de droite
  component Flare: Shape {
    id: flareShape
    property bool mirrored: false
    property color fill
    width: root.flare
    height: root.flare
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: -1
      fillColor: flareShape.fill
      startX: flareShape.mirrored ? root.flare : 0
      startY: 0
      PathLine { x: flareShape.mirrored ? 0 : root.flare; y: 0 }
      PathLine { x: flareShape.mirrored ? 0 : root.flare; y: root.flare }
      PathArc {
        x: flareShape.mirrored ? root.flare : 0
        y: 0
        radiusX: root.flare
        radiusY: root.flare
        direction: flareShape.mirrored ? PathArc.Clockwise : PathArc.Counterclockwise
      }
    }
  }

  PanelWindow {
    id: win
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    anchors.top: true
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "cc-island"
    WlrLayershell.layer: WlrLayer.Top
    // Clavier pris seulement pendant une saisie : mot de passe Wi-Fi, recherche d'applis, nom d'un dossier ;
    // onglet Chat : seulement au clic dans l'îlot (OnDemand), rendu dès qu'il se replie
    WlrLayershell.keyboardFocus: panel.typing ? WlrKeyboardFocus.Exclusive
                               : root.open && panel.page === 5 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    color: "transparent"
    // Surface de taille fixe (marge pour le dépassement du ressort) : seule la pilule capte les clics
    implicitWidth: root.panelSize.width + 2 * (root.flare + 48)
    implicitHeight: root.panelSize.height + 48
    mask: Region { item: body }

    Flare { x: body.x - width; fill: body.color }
    Flare { x: body.x + body.width; fill: body.color; mirrored: true }

    Rectangle {
      id: body
      anchors.horizontalCenter: parent.horizontalCenter
      width: root.open ? root.panelSize.width : pill.implicitWidth
      height: root.open ? root.panelSize.height : root.pillHeight
      topLeftRadius: 0
      topRightRadius: 0
      bottomLeftRadius: root.open ? 28 : root.pillHeight / 2
      bottomRightRadius: bottomLeftRadius
      color: !root.open && hover.hovered ? m3.surfaceLow : m3.surface
      clip: true

      Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }
      Behavior on height { NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }
      Behavior on bottomLeftRadius { NumberAnimation { duration: 300 } }
      Behavior on color { ColorAnimation { duration: 150 } }

      HoverHandler { id: hover }
      // Se replie quand la souris quitte l'îlot ouvert, sauf pendant une saisie
      Timer { interval: 400; running: root.open && !hover.hovered && !panel.typing && !panel.chatFocus; onTriggered: root.open = false }

      // Pilule repliée : l'heure, puis le contenu de l'onglet où l'îlot a été laissé, et les boutons son / micro
      Item {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: row.implicitWidth + 40
        width: implicitWidth
        height: root.pillHeight
        opacity: root.open ? 0 : 1

        Behavior on opacity { NumberAnimation { duration: 150 } }

        Row {
          id: row
          // Au-dessus de la zone cliquable de la pilule : pochette et boutons ont leurs propres clics
          z: 1
          anchors.horizontalCenter: parent.horizontalCenter
          // Aligné sur le texte de la barre, qui commence 8 px sous le bord
          y: (parent.height - height) / 2 + 4
          height: 24
          spacing: 14

          // Outils et Chat n'ont pas de contenu à eux : ils reprennent celui de l'Accueil
          readonly property bool home: panel.page === 0 || panel.page >= 4

          PText { text: Qt.formatTime(root.now, "HH:mm"); font.pixelSize: 15; font.weight: Font.DemiBold }

          // ── Partout : bureaux Hyprland (vide, occupé, actif allongé) ; clic = y aller, molette = bureau voisin
          Row {
            id: desks
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            function focus(ws) { root.bar.run("hyprctl dispatch 'hl.dsp.focus({ workspace = " + ws + " })'") }

            Repeater {
              model: workspaces.value || []
              Rectangle {
                required property var modelData
                readonly property bool focused: modelData.state === "focused"
                anchors.verticalCenter: parent.verticalCenter
                width: focused ? 22 : 8
                height: 8
                radius: 4
                color: deskMouse.containsMouse ? m3.tertiary
                     : focused ? m3.primary
                     : modelData.state === "occupied" ? m3.inkVariant : m3.outlineVariant

                Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }
                Behavior on color { ColorAnimation { duration: 150 } }

                MouseArea {
                  id: deskMouse
                  anchors.fill: parent
                  anchors.margins: -4
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: desks.focus(parent.modelData.id)
                  onWheel: function(w) { desks.focus(w.angleDelta.y > 0 ? "\"e-1\"" : "\"e+1\"") }
                }
              }
            }
          }

          // ── Accueil : date, météo, notifications
          PText {
            visible: row.home
            text: root.days[root.now.getDay()].slice(0, 3).toLowerCase() + ". " + root.now.getDate() + " " + root.monthsShort[root.now.getMonth()]
            color: m3.inkVariant
          }
          Row {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.home
            spacing: 6
            PText { text: root.w.icon; font.family: m3.icons; font.pixelSize: 16; color: m3.primary }
            PText { text: root.w.temp + "°" }
          }
          Item {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.home
            width: bell.implicitWidth + (badge.visible ? badge.width - 4 : 0)
            height: 24

            PText { id: bell; text: root.n.dnd ? "\u{F009B}" : "\u{F009A}"; font.family: m3.icons; font.pixelSize: 16; color: root.n.n > 0 ? m3.primary : m3.inkVariant }
            Rectangle {
              id: badge
              visible: root.n.n > 0
              x: bell.implicitWidth - 4
              y: 1
              width: Math.max(16, badgeText.implicitWidth + 8)
              height: 16
              radius: 8
              color: m3.primary
              Text { id: badgeText; anchors.centerIn: parent; text: root.n.n; font.family: m3.font; font.pixelSize: 10; font.weight: Font.Bold; color: m3.inkPrimary }
            }
          }

          // Utilisation de la session Claude (5 h), rouge dès 80 %
          Row {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.home && root.claude.ok
            spacing: 5
            PText { text: "\u273B"; font.pixelSize: 15; color: root.claude.session >= 80 ? m3.error : m3.primary }
            PText { text: root.claude.session + "%"; color: root.claude.session >= 80 ? m3.error : m3.ink }
          }

          // ── Média : pochette (clic : lecture/pause, clic droit : suivant) et égaliseur, à plat hors lecture
          Row {
            anchors.verticalCenter: parent.verticalCenter
            visible: panel.page === 1
            spacing: 8

            ClippingRectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: 20
              height: 20
              radius: 10
              color: m3.surfaceHigh

              RotationAnimator on rotation { from: 0; to: 360; duration: 12000; loops: Animation.Infinite; running: root.playing }

              Image {
                anchors.fill: parent
                source: root.music.cover ? "file://" + root.music.cover : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(40, 40)
                asynchronous: true
              }
              Text { anchors.centerIn: parent; visible: root.music.cover === ""; text: "\u{F075A}"; font.family: m3.icons; font.pixelSize: 12; color: m3.primary }
              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(m) { root.bar.run("playerctl -p playerctld " + (m.button === Qt.RightButton ? "next" : "play-pause")) }
              }
            }
            PText {
              // dégradé cyan → rose du thème, un span coloré par barre
              text: root.playing && miniCava.value ? String(miniCava.value).split("").map(function(ch, i, a) {
                return "<font color='" + m3.mix(m3.tertiary, m3.primary, i / Math.max(1, a.length - 1)) + "'>" + ch + "</font>" }).join("") : "\u2581".repeat(10)
              textFormat: root.playing && miniCava.value ? Text.RichText : Text.PlainText
              font.family: m3.icons
              color: root.playing ? m3.primary : m3.outline
            }
          }

          // ── Performance : charges RAM, CPU, GPU (rouges au-delà de 85 %) et profil des ventilateurs
          Repeater {
            model: panel.page === 2 ? [["RAM", panel.p.mem.pct], ["CPU", panel.p.cpu], ["GPU", panel.p.gpu.busy]] : []
            Row {
              required property var modelData
              anchors.verticalCenter: parent.verticalCenter
              spacing: 5
              PText { text: parent.modelData[0]; font.pixelSize: 11; font.weight: Font.Medium; color: m3.inkVariant }
              PText { text: Math.round(parent.modelData[1] || 0) + "%"; color: parent.modelData[1] >= 85 ? m3.error : m3.ink }
            }
          }
          Row {
            anchors.verticalCenter: parent.verticalCenter
            visible: panel.page === 2
            spacing: 6
            PText { text: "\u{F0210}"; font.family: m3.icons; font.pixelSize: 16; color: m3.primary }
            PText { text: root.fanLabel }
          }

          // ── Apps : lanceurs rapides (ids .desktop, cf. root.pillApps), un clic pour lancer
          Repeater {
            model: panel.page === 3 ? root.pillApps : []
            Rectangle {
              id: appButton
              required property string modelData
              readonly property var entry: DesktopEntries.byId(modelData)
              anchors.verticalCenter: parent.verticalCenter
              visible: entry !== null
              width: 28
              height: 26
              radius: 13
              color: appMouse.containsMouse ? m3.surfaceHigh : "transparent"

              Behavior on color { ColorAnimation { duration: 150 } }

              Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: appButton.entry ? panel.iconSource(appButton.entry.icon) : ""
                sourceSize: Qt.size(36, 36)
                asynchronous: true
              }
              MouseArea { id: appMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.launch(appButton.modelData) }
            }
          }

          // ── Partout : couper / rétablir le son et le micro (volumes affichés dans l'onglet Média)
          MuteButton {
            icon: root.vol.muted ? "\u{F0581}" : "\u{F057E}"
            muted: root.vol.muted
            label: panel.page === 1 ? root.vol.vol + "%" : ""
            command: "omarchy audio output volume mute-toggle"
          }
          MuteButton {
            icon: root.vol.mic_muted ? "\u{F036D}" : "\u{F036C}"
            muted: root.vol.mic_muted
            label: panel.page === 1 ? (root.vol.mic ?? 0) + "%" : ""
            command: "omarchy audio input mute"
          }
          MuteButton {
            icon: root.merged ? "\u{F0795}" : "\u{F1513}"
            tint: root.merged ? m3.primary : m3.inkVariant
            command: "f='" + root.mergedFile + "'; [ \"$(cat \"$f\" 2>/dev/null)\" = 0 ] && echo 1 > \"$f\" || echo 0 > \"$f\""
          }
        }

        MouseArea {
          anchors.fill: parent
          enabled: !root.open
          cursorShape: Qt.PointingHandCursor
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          onClicked: function(m) {
            if (m.button === Qt.RightButton) root.bar.run("omarchy audio output volume mute-toggle")
            else if (m.button === Qt.MiddleButton) root.bar.run("omarchy audio input mute")
            else root.open = true
          }
          onWheel: function(w) { root.bar.run("omarchy audio output volume " + (w.angleDelta.y > 0 ? "raise" : "lower")) }
        }
      }

      IslandPanel {
        id: panel
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.panelSize.width
        height: root.panelSize.height
        island: root
        enabled: root.open
        opacity: root.open ? 1 : 0
        visible: opacity > 0
        onRun: function(command, close) {
          if (close) root.open = false
          if (root.bar) root.bar.run(command)
        }

        Behavior on opacity { NumberAnimation { duration: root.open ? 300 : 100 } }
      }
    }
  }
}
