import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import Quickshell.Widgets
import "cc.js" as CC

// Îlot façon caelestia-windows : pilule accrochée au bord haut de l'écran (coins concaves) qui s'ouvre
// en panneau à onglets (IslandPanel : Accueil, Média, Performance, Apps, Outils, Chat, Thèmes ; Ctrl + molette pour changer d'onglet).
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
  // Sortie et micro par défaut, suivis en direct par PipeWire (le tracker rend volume et muet lisibles)
  PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource].concat(root.micStreams) }
  readonly property var vol: {
    var s = Pipewire.defaultAudioSink, m = Pipewire.defaultAudioSource
    return { vol: s && s.audio ? Math.round(s.audio.volume * 100) : 0, muted: !!(s && s.audio && s.audio.muted),
             mic: m && m.audio ? Math.round(m.audio.volume * 100) : 0, mic_muted: !!(m && m.audio && m.audio.muted) }
  }
  // Applis qui écoutent le micro, sans nos propres sondes (cava, mesure de niveau de l'îlot)
  PwNodeLinkTracker { id: micLinks; node: Pipewire.defaultAudioSource }
  readonly property var micStreams: micLinks.linkGroups.map(g => g.source === micLinks.node ? g.target : g.source).filter(n => n && n.isStream)
  readonly property var micUsers: micStreams.filter(n => !/^(cava|quickshell)/i.test(n.properties["application.name"] || n.name))
                                           .map(n => n.properties["application.name"] || n.name)
                                           .filter((name, i, a) => a.indexOf(name) === i)
  // Profil des ventilateurs pour la pilule de l'onglet Performance (« Manuel » si les canaux ne suivent aucun profil)
  readonly property string fanLabel: {
    var p = panel.profiles.find(x => x.id === panel.fanProfile)
    return p ? p.label : panel.fanList.length ? "Manuel" : "--"
  }
  readonly property var claude: claudeUsage.value || ({ ok: false, plan: "", session: 0, session_reset: "", week: 0, week_reset: "",
                                                      tk_today: { in: "-", out: "-", cache: "-" }, tk_week: { in: "-", out: "-", cache: "-" } })
  // Lecteur actif : celui choisi au bouton source, sinon celui qui joue, sinon le premier.
  // Pas le proxy playerctld : son MprisPlayer reste figé si le shell démarre sans lecteur (NoActivePlayer).
  property string pickedPlayer: ""
  readonly property var realPlayers: Mpris.players.values.filter(p => p.dbusName !== "org.mpris.MediaPlayer2.playerctld")
  readonly property MprisPlayer player: realPlayers.find(p => p.dbusName === pickedPlayer) || realPlayers.find(p => p.isPlaying) || realPlayers[0] || null
  function shiftPlayer() {
    var l = realPlayers
    if (l.length > 1) pickedPlayer = l[(l.indexOf(player) + 1) % l.length].dbusName
  }
  // cover : URL (file:// ou https, Image sait charger les deux) ; source : fichier .desktop du lecteur (spotify, firefox…)
  readonly property var music: player ? { title: player.trackTitle, artist: player.trackArtist, album: player.trackAlbum,
                                          cover: player.trackArtUrl, source: player.desktopEntry || player.identity }
                                      : { title: "", artist: "", album: "", cover: "", source: "" }
  readonly property bool playing: player ? player.isPlaying : false
  readonly property var wifi: wifiStatus.value || ({ ssid: "", signal: 0, ip: "", icon: "\u{F092E}" })

  // Applis de la pilule repliée sur l'onglet Apps (ids de fichiers .desktop, dans l'ordre)
  readonly property var pillApps: ["firefox", "spotify", "discord", "steam", "com.obsproject.Studio"]

  readonly property int flare: 14
  // Du bord de l'écran au bas de la barre (qui flotte 8 px sous le bord)
  readonly property int pillHeight: (bar ? bar.barSize : 36) + 8
  // Taille de la surface (la plus grande) et du panneau : les widgets Chat et Agent de l'onglet AI agrandissent l'îlot
  // Le panneau est dessiné à sa taille d'origine (mises en page en pixels fixes) puis agrandi de `uiScale` (+ 40 % le 2026-11-21, puis − 20 % : 1,12)
  readonly property real uiScale: 1.12
  readonly property size panelMax: Qt.size(1563, 964)
  readonly property bool wide: panel.page === 5 && panel.aiView !== "hub"
  readonly property size panelSize: wide ? panelMax : Qt.size(1050, 654)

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
    panel.selDay = ""
    panel.picking = false
    panel.folderOpen = ""
    panel.wifiPending = ""
    if (open && bar) bar.run(CC.scripts + "notifs seen" + (panel.page === 1 ? "; " + CC.scripts + "network scan" : ""))
    openState.setText(open ? "1" : "0")
  }
  // Lu par satoum.notifications : toasts sous l'îlot déplié, masqués sur l'onglet Accueil
  FileView { id: openState; path: Quickshell.env("HOME") + "/.local/state/omarchy/island-open"; printErrors: false }
  Component.onCompleted: openState.setText(open ? "1" : "0")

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
  // Égaliseur de la pilule : seulement pendant la lecture, îlot fermé sur l'onglet Média
  Feed { id: miniCava; command: CC.scripts + "cava"; active: root.playing && panel.page === 1 && !root.open; value: "" }
  // Limites du forfait Claude (cache de 4 min dans le script) : la pilule les signale dès 80 %
  Feed { id: claudeUsage; command: CC.scripts + "claude"; interval: 120000 }
  // Bureaux (natif, événements Hyprland) : 1 à 5, plus loin si le bureau actif ou un bureau occupé le demande
  readonly property int deskCount: Math.max(5, Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1,
                                            ...Hyprland.workspaces.values.filter(w => w.toplevels.values.length > 0).map(w => w.id))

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
    // Point orange pulsant : une appli écoute le micro
    property bool live: false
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
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: muteButton.icon
        font.family: m3.icons
        font.pixelSize: 16
        color: muteButton.tint

        Rectangle {
          x: parent.width - 4
          y: 0
          width: 7
          height: 7
          radius: 3.5
          color: m3.warning
          scale: muteButton.live ? 1 : 0
          Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }
          SequentialAnimation on opacity {
            running: muteButton.live
            loops: Animation.Infinite
            NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
          }
        }
      }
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
    // sinon, îlot ouvert : OnDemand (Hyprland le donne quand la souris est dessus, rendu dès qu'il se replie),
    // sans quoi l'îlot ne voit pas Ctrl (Ctrl + molette = changer d'onglet), ni la saisie du Chat et de l'agenda
    WlrLayershell.keyboardFocus: panel.typing ? WlrKeyboardFocus.Exclusive
                               : root.open ? WlrKeyboardFocus.OnDemand
                               : WlrKeyboardFocus.None
    color: "transparent"
    // Surface de taille fixe (marge pour le dépassement du ressort) : seule la pilule capte les clics
    implicitWidth: root.panelMax.width * root.uiScale + 2 * (root.flare + 48)
    implicitHeight: root.panelMax.height * root.uiScale + 48
    // Géométrie explicite : Region { item: body } ignore le scale de l'enveloppe et n'est pas recalculée quand il change
    mask: Region {
      x: zoom.width / 2 + (body.x - zoom.width / 2) * zoom.scale
      width: body.width * zoom.scale
      height: body.height * zoom.scale
    }

    // Pilule repliée survolée : tout (corps + ailettes) grossit de 10 % depuis le bord haut
    Item {
      id: zoom
      anchors.fill: parent
      scale: !root.open && hover.hovered ? 1.1 : 1
      transformOrigin: Item.Top
      Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }

    Flare { x: body.x - width; fill: body.color }
    Flare { x: body.x + body.width; fill: body.color; mirrored: true }

    Rectangle {
      id: body
      anchors.horizontalCenter: parent.horizontalCenter
      width: root.open ? root.panelSize.width * root.uiScale : pill.implicitWidth
      height: root.open ? root.panelSize.height * root.uiScale : root.pillHeight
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
      Timer { interval: 400; running: root.open && !hover.hovered && !panel.typing && !panel.chatFocus && !panel.agendaFocus && !panel.steamFocus; onTriggered: root.open = false }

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

          // Outils reprend le contenu de l'Accueil ; AI a le sien (performances, Claude, chat, agents)
          readonly property bool home: panel.page === 0 || panel.page === 4 || panel.page === 6

          PText { text: Qt.formatTime(root.now, "HH:mm"); font.pixelSize: 15; font.weight: Font.DemiBold }

          // ── Partout : bureaux Hyprland (vide = point sombre, occupé = point clair, actif en couleur) ; clic = y aller, molette = bureau voisin
          Row {
            id: desks
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            function goTo(ws) { root.bar.run("hyprctl dispatch 'hl.dsp.focus({ workspace = " + ws + " })'") }

            // Modèle = un nombre : les points survivent aux changements (leurs animations aussi)
            Repeater {
              model: root.deskCount
              Rectangle {
                id: desk
                required property int index
                readonly property int wsId: index + 1
                readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId) || null
                readonly property var wins: ws ? ws.toplevels.values : []
                readonly property bool focused: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id === wsId : false
                readonly property bool urgent: !!ws && (ws.urgent || wins.some(t => t.urgent))
                // Pas d'icônes d'apps dans la pilule réduite (demande du 2026-11-17) : occupé = point plus clair
                readonly property bool occupied: wins.length > 0

                anchors.verticalCenter: parent.verticalCenter
                width: focused ? 22 : 8
                height: 8
                radius: height / 2
                color: urgent ? m3.warning
                     : focused ? m3.primary
                     : deskMouse.containsMouse ? m3.tertiary
                     : occupied ? m3.inkVariant : m3.outlineVariant

                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.spring } }
                Behavior on color { ColorAnimation { duration: 150 } }

                // Fenêtre qui réclame l'attention : le point pulse
                SequentialAnimation on opacity {
                  running: desk.urgent && !desk.focused
                  loops: Animation.Infinite
                  onRunningChanged: if (!running) desk.opacity = 1
                  NumberAnimation { to: 0.4; duration: 600; easing.type: Easing.InOutSine }
                  NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine }
                }

                MouseArea {
                  id: deskMouse
                  anchors.fill: parent
                  anchors.margins: -4
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: desks.goTo(desk.wsId)
                  onWheel: function(w) { desks.goTo(w.angleDelta.y > 0 ? "\"e-1\"" : "\"e+1\"") }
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
            visible: (row.home || panel.page === 5) && root.claude.ok
            spacing: 5
            PText { text: "\u273B"; font.pixelSize: 15; color: root.claude.session >= 80 ? m3.error : m3.primary }
            PText { text: root.claude.session + "%"; color: root.claude.session >= 80 ? m3.error : m3.ink }
          }

          // ── AI : réponses du chat non lues (pastille) et agents au travail
          Item {
            anchors.verticalCenter: parent.verticalCenter
            visible: panel.page === 5
            width: chatIcon.implicitWidth + (unread.visible ? unread.width - 4 : 0)
            height: 24

            PText { id: chatIcon; text: "\u{F0B79}"; font.family: m3.icons; font.pixelSize: 16; color: panel.chatBusy || panel.aiUnread > 0 ? m3.primary : m3.inkVariant }
            Rectangle {
              id: unread
              visible: panel.aiUnread > 0
              x: chatIcon.implicitWidth - 4
              y: 1
              width: Math.max(16, unreadText.implicitWidth + 8)
              height: 16
              radius: 8
              color: m3.primary
              Text { id: unreadText; anchors.centerIn: parent; text: panel.aiUnread; font.family: m3.font; font.pixelSize: 10; font.weight: Font.Bold; color: m3.inkPrimary }
            }
          }
          Row {
            anchors.verticalCenter: parent.verticalCenter
            visible: panel.page === 5
            spacing: 5
            PText { text: "\u{F06A9}"; font.family: m3.icons; font.pixelSize: 16; color: panel.aiWorking > 0 ? m3.primary : m3.inkVariant }
            PText { text: panel.aiWorking; color: panel.aiWorking > 0 ? m3.ink : m3.inkVariant }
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
                source: root.music.cover
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(40, 40)
                asynchronous: true
              }
              Text { anchors.centerIn: parent; visible: root.music.cover === ""; text: "\u{F075A}"; font.family: m3.icons; font.pixelSize: 12; color: m3.primary }
              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(m) { if (root.player) m.button === Qt.RightButton ? root.player.next() : root.player.togglePlaying() }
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
            model: panel.page === 2 || panel.page === 5 ? [["RAM", panel.p.mem.pct], ["CPU", panel.p.cpu], ["GPU", panel.p.gpu.busy]] : []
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
            live: root.micUsers.length > 0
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
        scale: root.uiScale
        transformOrigin: Item.Top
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
}
