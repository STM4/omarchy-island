import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "cc.js" as CC

// Îlot ouvert, dans le style de caelestia-windows, en onglets (barre en haut, ou molette) :
//   Accueil : horloge (un clic déplie le calendrier) | météo | utilisateur, notifications | Claude
//   Média : musique | audio, Wi-Fi | Bluetooth          Performance : performances | ventilateurs
//   Apps : applications favorites et jeux, pour les lancer
//   Outils : diagnostic et relances (scripts/debug), bureaux sauvegardés (desk-save / desk-restore), plantages
//   Chat : discussions (liste à gauche) avec un modèle local d'Ollama (localhost:11434), réglages des modèles
Item {
  id: panel
  // Couleurs du thème Omarchy actif (suivies en direct), police et courbes d'animation
  IslandTheme { id: m3 }

  property var island
  property int page: 0
  readonly property var tabs: [{ icon: "\u{F02DC}", label: "Accueil" }, { icon: "\u{F075A}", label: "Média" },
                               { icon: "\u{F04C5}", label: "Performance" }, { icon: "\u{F003B}", label: "Apps" },
                               { icon: "\u{F1064}", label: "Outils" }, { icon: "\u{F0B79}", label: "Chat" }]
  readonly property int pages: tabs.length
  // Calendrier déplié depuis l'horloge : reste comme on l'a laissé quand on ferme l'îlot ou change d'onglet
  property bool calOpen: false
  // Sélecteur d'applications de l'onglet Apps (l'îlot prend alors le clavier pour la recherche, cf. cc-island.qml)
  property bool picking: false
  property string pickQuery: ""
  // Applis installées (visibles) pas encore en favoris, filtrées par la recherche, par nom
  // Dossier ouvert (vue par-dessus l'onglet Apps) et cible du sélecteur ("" = favoris hors dossier)
  property string folderOpen: ""
  property string pickTarget: ""
  readonly property var openFolderData: (apps.value.apps || []).find(a => a.folder === folderOpen) || null
  // Une saisie est en cours : l'îlot prend le clavier et ne se replie pas (cf. cc-island.qml)
  readonly property bool typing: wifiPending !== "" || picking || folderOpen !== ""
  // Applis installées pas encore dans la cible (favoris : nulle part, dossiers compris ; dossier : pas dans celui-ci),
  // filtrées par la recherche, par nom
  readonly property var candidates: {
    var list = apps.value.apps || []
    var have = pickTarget ? ((list.find(a => a.folder === pickTarget) || {}).apps || []).map(a => a.id)
                          : list.reduce((acc, a) => acc.concat(a.folder !== undefined ? a.apps.map(x => x.id) : [a.id]), [])
    var q = pickQuery.trim().toLowerCase()
    return DesktopEntries.applications.values
      .filter(e => !e.noDisplay && have.indexOf(e.id) < 0
                   && (!q || e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
      .sort((a, b) => a.name.localeCompare(b.name))
      .map(e => ({ id: e.id, name: e.name, icon: e.icon }))
  }
  property int monthOffset: 0
  // Réseau sécurisé inconnu en attente de mot de passe (id = SSID en base64, cf. scripts/network)
  property string wifiPending: ""
  property string wifiPendingName: ""
  readonly property date now: island.now
  readonly property date view: new Date(now.getFullYear(), now.getMonth() + monthOffset, 1)
  readonly property var w: island.w
  readonly property var list: island.n.list || []
  readonly property var p: perf.value
  readonly property var fanList: (p.fans || []).filter(f => f.ctl)
  readonly property var profiles: [{ id: "silence", label: "Silence", pct: 35 }, { id: "normal", label: "Normal", pct: 55 },
                                   { id: "turbo", label: "Turbo", pct: 100 }, { id: "auto", label: "Auto", pct: 0 }]
  // Profil reconnu d'après l'état des canaux : auto = courbes de la carte mère rendues, sinon tous à la même consigne
  readonly property string fanProfile: {
    var c = fanList
    if (!c.length) return ""
    if (c.some(f => f.auto) && c.every(f => f.auto || !f.canauto)) return "auto"
    var p = profiles.find(p => p.pct && c.every(f => !f.auto && Math.abs(f.pct - p.pct) <= 1))
    return p ? p.id : ""
  }

  // close : refermer l'îlot avant de lancer la commande
  signal run(string command, bool close)

  onPageChanged: {
    wifiPending = ""
    picking = false
    folderOpen = ""
    pageState.setText(String(page))
    if (page === 1 && island.open) run(CC.scripts + "network scan", false)
    if (page === 4) checks.refresh()
  }

  // Onglet affiché, relu au démarrage du shell : l'îlot se rouvre là où on l'a laissé
  FileView {
    id: pageState
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island-tab"
    printErrors: false
    onLoaded: {
      var n = parseInt(text())
      if (n >= 0 && n < panel.pages) panel.page = n
    }
  }

  // Chaque onglet ne relève que ses propres données ; le micro n'est écouté que l'onglet Média affiché
  Feed {
    id: audio
    command: CC.scripts + "audio"
    interval: 1000
    active: panel.island.open && panel.page === 1
    value: ({ sinks: [], sources: [], sink_vol: 0, source_vol: 0, sink_muted: false, source_muted: false })
  }
  Feed { id: micViz; command: CC.scripts + "cava mic"; active: panel.island.open && panel.page === 1; value: [] }
  // Utilisateur : nom, machine, début de la session graphique (la durée se calcule ici, à partir de `now`)
  Feed { id: user; command: CC.scripts + "user"; interval: 3600000; value: ({ name: "", host: "", start: 0 }) }
  Feed { id: net; command: CC.scripts + "network"; interval: 3000; active: panel.island.open && panel.page === 1; value: ({ wifi: [], bt_on: false, bt: [] }) }
  // Sous-agents Claude Code au travail (les limites du forfait viennent de cc-island, qui les relève en continu)
  Feed { id: agents; command: CC.scripts + "agents"; interval: 3000; active: panel.island.open && panel.page === 0; value: ({ working: 0, agents: [] }) }
  // scripts/perf inclut les ventilateurs (scripts/fans) ; tourne aussi îlot fermé sur l'onglet Performance (pilule)
  Feed {
    id: perf
    command: CC.scripts + "perf"
    interval: 2000
    active: panel.page === 2
    value: ({ gpu: {}, fans: [], mem: {}, disk: {}, temps: {}, cpu: 0, freq: "0", uptime: "" })
  }

  // Frame gen lsfg-vk de l'onglet Performance (scripts/gaming)
  Feed {
    id: gaming
    command: CC.scripts + "gaming"
    interval: 1000
    active: panel.island.open && panel.page === 2
    value: ({ fg: false, fg_ready: false, mult: 2, flow: 100, perf: false, hud: false, active: [] })
  }
  // Disques de l'onglet Performance (scripts/disks, une ligne par seconde)
  Feed { id: disks; command: CC.scripts + "disks"; active: panel.island.open && panel.page === 2; value: [] }
  // Applications favorites et jeux de l'onglet Apps (scripts/apps)
  Feed { id: apps; command: CC.scripts + "apps"; interval: 60000; active: panel.island.open && panel.page === 3; value: ({ apps: [], games: [] }) }

  // Onglet Outils. Diagnostic (scripts/debug status), relevé seulement onglet affiché
  Feed {
    id: checks
    command: CC.scripts + "debug status"
    interval: 3000
    active: panel.island.open && panel.page === 4
    value: ({ at: "", total: 0, warn: 0, bad: [], good_rows: [] })
    // « at » change à chaque relevé : la liste n'est remplacée que si un contrôle a changé (sinon ses lignes sont recréées)
    onValueChanged: {
      var l = (value.bad || []).concat((value.good_rows || []).reduce((a, r) => a.concat(r), []).filter(c => c.title !== ""))
      if (JSON.stringify(l) !== JSON.stringify(panel.checkList)) panel.checkList = l
    }
  }
  property var checkList: []
  readonly property int warn: checks.value.warn || 0
  Feed { id: crashes; command: CC.scripts + "debug crashes"; interval: 10000; active: panel.island.open && panel.page === 4; value: ({ count: 0, recent: 0, items: [] }) }
  Feed { id: desks; command: CC.scripts + "desks"; interval: 2000; active: panel.island.open && panel.page === 4; value: [] }
  // Relances de scripts/debug : [action, icône, nom, aide (affichée au survol), replier l'îlot]
  readonly property var tools: [
    ["audio", "\u{F04C3}", "Audio", "PipeWire + WirePlumber, puis répare Discord, Firefox et Spotify", false],
    ["wifi", "\u{F05A9}", "Wi-Fi", "Débloque la radio et relance un scan", false],
    ["bluetooth", "\u{F00AF}", "Bluetooth", "Débloque l'adaptateur (rfkill)", false],
    ["spotify", "\u{F04C7}", "Spotify", "Relance Spotify quand il n'a plus de son (reprend la lecture où elle en était)", false],
    ["discord", "\u{F066F}", "Discord", "Relance Discord quand il n'a plus de son ou de micro", false],
    ["stream", "\u{F0379}", "Stream Discord", "Écran partagé figé : relance les portails xdg-desktop puis Discord", false],
    ["shell", "\u{F009A}", "Shell Omarchy", "Barre, îlot, notifications, OSD, menus", false],
    ["hypr", "\u{F05AF}", "Hyprland", "Recharge la config", false],
    ["logs", "\u{F1085}", "Journal", "Avertissements et erreurs en direct (journalctl)", true],
    ["report", "\u{F018F}", "Copier un rapport", "Diagnostic + audio + services + erreurs, à coller dans une conversation", false],
    ["ace", "\u{F09D1}", "Diag IA", "Analyse par l'IA en arrière-plan, puis relances sans risque ; notifie au début et à la fin", false],
    ["acelast", "\u{F0219}", "Dernier diag", "Ouvre le dernier rapport de diag IA dans un terminal flottant", true],
    ["kill", "\u{F01B4}", "Tuer une fenêtre", "Clique ensuite sur la fenêtre figée (Échap pour annuler)", true]]
  property string toolHint: ""

  // Onglet Chat : modèles installés dans Ollama et discussions, gardées dans ~/.local/state/omarchy/island-chat.json
  Feed {
    id: models
    command: "curl -s --max-time 3 http://127.0.0.1:11434/api/tags | jq -c '[.models[] | {name, size}]'"
    interval: 60000
    active: panel.island.open && panel.page === 5
    value: []
  }
  readonly property var modelList: Array.isArray(models.value) ? models.value : []
  property string chatModel: ""
  readonly property string model: chatModel || (modelList.length ? modelList[0].name : "qwen3:14b")
  // Discussions [{id, title, updated (s), messages: [{role, content}]}] ; chat = celle affichée (currentChat, "" = nouvelle)
  property var chats: []
  property string currentChat: ""
  ListModel { id: chat }
  readonly property bool chatBusy: chatProc.running
  property bool chatSettings: false
  // Saisie en cours dans le chat : l'îlot ne se replie pas (le clavier, lui, n'est pris qu'au clic, cf. cc-island.qml)
  readonly property bool chatFocus: page === 5 && (chatInput.activeFocus || pullInput.activeFocus)

  // Fichier illisible : on n'écrit plus rien, pour ne pas écraser les discussions
  property bool chatStoreOk: false
  FileView {
    id: chatStore
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island-chat.json"
    printErrors: false
    onLoaded: {
      try {
        var d = JSON.parse(text())
        panel.chats = d.chats || []
        panel.chatModel = d.model || ""
        panel.chatStoreOk = true
      } catch (e) { console.warn("island-chat.json illisible, discussions non enregistrées :", e) }
    }
    onLoadFailed: function(err) { if (err === FileViewError.FileNotFound) panel.chatStoreOk = true }
  }
  function saveChats() {
    if (chatStoreOk) chatStore.setText(JSON.stringify({ model: chatModel, chats: chats }))
  }

  // Recopie la discussion affichée dans `chats` (la crée au premier message), puis enregistre
  function storeChat() {
    if (chat.count === 0) return
    var msgs = []
    for (var i = 0; i < chat.count; i++) msgs.push({ role: chat.get(i).role, content: chat.get(i).content })
    var list = chats.filter(c => c.id !== currentChat)
    var old = chats.find(c => c.id === currentChat)
    if (!old) currentChat = String(Date.now())
    list.push({ id: currentChat, title: old ? old.title : msgs[0].content.replace(/\s+/g, " ").slice(0, 60),
                updated: Math.floor(Date.now() / 1000), messages: msgs })
    chats = list.sort((a, b) => b.updated - a.updated)
    saveChats()
  }
  function openChat(id) {
    if (chatBusy) return
    chatSettings = false
    currentChat = id
    chat.clear()
    var c = chats.find(c => c.id === id)
    if (c) c.messages.forEach(m => chat.append({ role: m.role, content: m.content }))
  }
  function deleteChat(id) {
    if (chatBusy && id === currentChat) return
    chats = chats.filter(c => c.id !== id)
    saveChats()
    if (id === currentChat) openChat("")
  }
  function setModel(name) {
    chatModel = name
    saveChats()
  }

  function sendChat(text) {
    text = text.trim()
    if (!text || chatBusy) return
    chat.append({ role: "user", content: text })
    storeChat()
    var msgs = [{ role: "system", content: "Tu es un assistant local sur le bureau Linux (Arch, Hyprland, Omarchy) de l'utilisateur. Réponds en français, de façon concise ; Markdown autorisé." }]
    for (var i = 0; i < chat.count; i++) msgs.push({ role: chat.get(i).role, content: chat.get(i).content })
    chat.append({ role: "assistant", content: "" })
    // shortcut: corps passé en argument (128 Ko max par argument sous Linux), assez pour une discussion ; passer par stdin si ça casse
    chatProc.command = ["curl", "-sN", "http://127.0.0.1:11434/api/chat", "-d", JSON.stringify({
      model: panel.model, messages: msgs, stream: true, think: false, keep_alive: "10m", options: { num_ctx: 8192 } })]
    chatProc.running = true
  }

  // Réponse en flux : une ligne JSON par morceau ({message: {content}}, puis done), ou {error}
  Process {
    id: chatProc
    stdout: SplitParser {
      onRead: function(line) {
        var last = chat.count - 1
        try {
          var o = JSON.parse(line)
          if (o.error) chat.setProperty(last, "content", "⚠ " + o.error)
          else if (o.message && o.message.content) chat.setProperty(last, "content", chat.get(last).content + o.message.content)
        } catch (e) {}
      }
    }
    onExited: function(code) {
      var last = chat.count - 1
      if (last >= 0 && chat.get(last).role === "assistant" && chat.get(last).content === "")
        chat.setProperty(last, "content", code === 0 ? "(réponse vide)" : "⚠ Ollama ne répond pas (systemctl status ollama)")
      panel.storeChat()
    }
  }

  // Installation d'un modèle (ollama pull par l'API) : progression en flux {status, total, completed} ou {error}
  property string pullName: ""
  property string pullStatus: ""
  property real pullProgress: -1
  readonly property bool pulling: pullProc.running
  function pullModel(name) {
    name = name.trim()
    if (!name || pulling) return
    pullName = name
    pullStatus = "Connexion…"
    pullProgress = -1
    pullProc.command = ["curl", "-sN", "http://127.0.0.1:11434/api/pull", "-d", JSON.stringify({ model: name })]
    pullProc.running = true
  }
  Process {
    id: pullProc
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var o = JSON.parse(line)
          if (o.error) { panel.pullStatus = "⚠ " + o.error; panel.pullProgress = -1 }
          else {
            panel.pullStatus = o.status === "success" ? "✓ " + panel.pullName + " installé" : o.status
            panel.pullProgress = o.total ? o.completed / o.total : -1
          }
        } catch (e) {}
      }
    }
    onExited: function(code) {
      if (code !== 0 && panel.pullStatus.charAt(0) !== "⚠") panel.pullStatus = "⚠ Interrompu (Ollama ne répond pas ?)"
      panel.pullProgress = -1
      models.refresh()
    }
  }
  // Suppression d'un modèle (ollama rm) : deux clics, le premier arme le bouton
  property string rmArmed: ""
  Process { id: rmProc; onExited: models.refresh() }
  function removeModel(name) {
    if (rmArmed !== name) { rmArmed = name; return }
    rmArmed = ""
    if (chatModel === name) setModel("")
    rmProc.command = ["curl", "-s", "-X", "DELETE", "http://127.0.0.1:11434/api/delete", "-d", JSON.stringify({ model: name })]
    rmProc.running = true
  }
  readonly property var modelSuggestions: ["gemma3:12b", "llama3.1:8b", "mistral:7b", "deepseek-r1:14b", "gpt-oss:20b", "qwen3:8b"]

  // Ajout / retrait d'un favori (scripts/apps add|remove), id passé en argument (sans shell), puis relecture
  Process { id: favProc; onExited: apps.refresh() }
  function favorite(action, a, b) {
    favProc.command = [Quickshell.env("HOME") + "/.config/eww/bar/scripts/apps", action, a].concat(b !== undefined ? [b] : [])
    favProc.running = true
  }

  // Nouveau dossier « Dossier », « Dossier 2 »… ouvert aussitôt pour le nommer et le remplir
  function newFolder() {
    var names = (apps.value.apps || []).filter(a => a.folder !== undefined).map(a => a.folder)
    var name = "Dossier", n = 1
    while (names.indexOf(name) >= 0) name = "Dossier " + (++n)
    favorite("folder-new", name)
    folderOpen = name
  }

  function renameFolder(name) {
    name = name.replace(/\|/g, "").trim()
    var taken = (apps.value.apps || []).some(a => a.folder === name)
    if (name && name !== folderOpen && !taken) {
      favorite("folder-rename", folderOpen, name)
      folderOpen = name
    }
    folderName.text = folderOpen
  }

  onFolderOpenChanged: folderName.text = folderOpen

  function pick(id) {
    if (pickTarget) favorite("folder-add", pickTarget, id)
    else favorite("add", id)
  }

  // Le mot de passe passe par stdin, jamais par une ligne de commande
  Process {
    id: connectProc
    property string password
    stdinEnabled: true
    onStarted: { write(password + "\n"); password = "" }
  }

  function connectWifi(id, password) {
    connectProc.password = password
    connectProc.command = [Quickshell.env("HOME") + "/.config/eww/bar/scripts/network", "connect", id, "-"]
    connectProc.running = true
    wifiPending = ""
  }

  // 42 cases (6 semaines) à partir du lundi de la semaine du 1er du mois affiché
  function cells(view, now) {
    var start = new Date(view.getFullYear(), view.getMonth(), 1 - (view.getDay() + 6) % 7)
    var out = []
    for (var i = 0; i < 42; i++) {
      var d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)
      out.push({ day: d.getDate(), inMonth: d.getMonth() === view.getMonth(), weekend: i % 7 >= 5,
                 today: d.toDateString() === now.toDateString() })
    }
    return out
  }

  function ago(t) {
    var s = Math.max(0, Math.floor(now.getTime() / 1000) - t)
    return s < 60 ? "à l'instant" : s < 3600 ? Math.floor(s / 60) + " min" : s < 86400 ? Math.floor(s / 3600) + " h" : Math.floor(s / 86400) + " j"
  }

  // Durée depuis `start` (epoch) : « 42 min », « 1 h 05 »
  function since(start) {
    var s = Math.max(0, Math.floor(now.getTime() / 1000) - start), m = Math.floor(s % 3600 / 60)
    return s < 3600 ? m + " min" : Math.floor(s / 3600) + " h " + (m < 10 ? "0" : "") + m
  }

  // Comme le lanceur d'Omarchy (AppLibrary.launch) : gtk-launch dans un scope uwsm, hors du service du shell
  function launch(id) {
    run("uwsm-app -- gtk-launch '" + (id + ".desktop").replace(/'/g, "'\\''") + "'", true)
  }

  // Icône d'un fichier .desktop : chemin absolu, ou nom cherché dans le thème d'icônes
  function iconSource(icon) {
    return !icon ? "" : icon.charAt(0) === "/" ? "file://" + icon : Quickshell.iconPath(icon, true)
  }

  // Octets lisibles : « 1,2 To », « 640 Go », « 12 Mo »
  function bytes(b) {
    var u = ["o", "Ko", "Mo", "Go", "To"], i = 0
    b = b || 0
    while (b >= 1000 && i < u.length - 1) { b /= 1000; i++ }
    return String(b >= 100 || i === 0 ? Math.round(b) : b.toFixed(1)).replace(".", ",") + " " + u[i]
  }

  function capitalize(s) { return s.charAt(0).toUpperCase() + s.slice(1) }

  function wifiIcon(signal) {
    return signal > 75 ? "\u{F0928}" : signal > 50 ? "\u{F0925}" : signal > 25 ? "\u{F0922}" : "\u{F091F}"
  }

  component Card: Rectangle { color: m3.surfaceC; radius: 24 }

  component PText: Text {
    color: m3.ink
    font.family: m3.font
    font.pixelSize: 13
    textFormat: Text.PlainText
  }

  component PIcon: Text {
    color: m3.ink
    font.family: m3.icons
    font.pixelSize: 18
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
  }

  component IconButton: Rectangle {
    id: iconButton
    property string icon
    property bool active: false
    property color idle: m3.surfaceHigh
    signal clicked

    width: 34
    height: 34
    radius: 17
    color: active ? m3.primary : iconMouse.containsMouse ? m3.surfaceHighest : idle

    Behavior on color { ColorAnimation { duration: 150 } }

    PIcon {
      anchors.centerIn: parent
      text: iconButton.icon
      font.pixelSize: 17
      color: iconButton.active ? m3.inkPrimary : m3.inkVariant
    }
    MouseArea {
      id: iconMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: iconButton.clicked()
    }
  }

  // Tuile d'application : icône (sinon initiale) et nom ; add = tuile « Ajouter » ; removable = croix au survol
  component AppTile: Item {
    id: tile
    property var app
    property bool add: false
    property bool removable: false
    // Tuiles spéciales : « Nouveau dossier » (app.newFolder) et dossier (app.folder, ses applis dans app.apps)
    readonly property bool newFolder: !!(app && app.newFolder)
    readonly property bool isFolder: !!(app && app.folder !== undefined)
    readonly property bool special: add || newFolder
    signal clicked
    signal removed

    Rectangle {
      anchors.fill: parent
      anchors.margins: 4
      radius: 18
      color: tileMouse.containsMouse || removeMouse.containsMouse ? m3.surfaceHigh : "transparent"

      Behavior on color { ColorAnimation { duration: 150 } }
    }
    Image {
      id: tileIcon
      anchors.horizontalCenter: parent.horizontalCenter
      y: 12
      width: 36
      height: 36
      source: tile.special || tile.isFolder ? "" : panel.iconSource(tile.app.icon)
      sourceSize: Qt.size(72, 72)
      asynchronous: true
      visible: status === Image.Ready
    }
    // Sans icône : initiale sur une tuile, comme l'onglet Apps de caelestia-windows ; « + » pour Ajouter
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 12
      width: 36
      height: 36
      radius: tile.special ? 18 : 10
      color: tile.special ? m3.secondaryContainer : m3.tertiaryContainer
      visible: tileIcon.status !== Image.Ready && !tile.isFolder
      PText {
        anchors.centerIn: parent
        text: tile.add ? "\u{F0415}" : tile.newFolder ? "\u{F0257}" : (tile.app.name || "?").charAt(0).toUpperCase()
        font.family: tile.special ? m3.icons : m3.font
        font.pixelSize: tile.special ? 20 : 16
        font.weight: Font.Bold
        color: tile.special ? m3.inkSecondaryContainer : m3.inkTertiaryContainer
      }
    }
    // Dossier : aperçu de ses 4 premières applis (icône de dossier s'il est vide)
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 12
      width: 36
      height: 36
      radius: 10
      color: m3.surfaceHighest
      visible: tile.isFolder

      Grid {
        anchors.centerIn: parent
        columns: 2
        spacing: 2
        Repeater {
          model: tile.isFolder ? tile.app.apps.slice(0, 4) : []
          Image {
            required property var modelData
            width: 15
            height: 15
            source: panel.iconSource(modelData.icon)
            sourceSize: Qt.size(30, 30)
            asynchronous: true
          }
        }
      }
      PText {
        anchors.centerIn: parent
        visible: tile.isFolder && tile.app.apps.length === 0
        text: "\u{F024B}"
        font.family: m3.icons
        font.pixelSize: 18
        color: m3.inkVariant
      }
    }
    PText {
      x: 6
      y: 54
      width: parent.width - 12
      horizontalAlignment: Text.AlignHCenter
      text: tile.add ? "Ajouter" : tile.newFolder ? "Dossier" : tile.isFolder ? tile.app.folder : tile.app.name
      font.pixelSize: 11
      color: tile.special ? m3.inkVariant : m3.ink
      elide: Text.ElideRight
    }
    MouseArea { id: tileMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.clicked() }
    // Retirer des favoris
    Rectangle {
      x: parent.width - width - 8
      y: 6
      width: 20
      height: 20
      radius: 10
      color: removeMouse.containsMouse ? m3.error : m3.surfaceHighest
      visible: tile.removable && (tileMouse.containsMouse || removeMouse.containsMouse)
      PText { anchors.centerIn: parent; text: "\u{F0156}"; font.family: m3.icons; font.pixelSize: 12; color: removeMouse.containsMouse ? m3.surface : m3.inkVariant }
      MouseArea { id: removeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.removed() }
    }
  }

  // Grand bouton plein (dossiers de la carte utilisateur)
  component WideButton: Rectangle {
    id: wideButton
    property string icon
    property string label
    property color fg
    property color bg
    signal clicked

    height: 48
    radius: 24
    color: wideMouse.containsMouse ? Qt.lighter(bg, 1.15) : bg

    Behavior on color { ColorAnimation { duration: 150 } }

    Row {
      anchors.centerIn: parent
      spacing: 10
      PIcon { text: wideButton.icon; color: wideButton.fg; font.pixelSize: 19 }
      PText { anchors.verticalCenter: parent.verticalCenter; text: wideButton.label; color: wideButton.fg; font.pixelSize: 14; font.weight: Font.Medium }
    }
    MouseArea {
      id: wideMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: wideButton.clicked()
    }
  }

  // Interrupteur Material ; ready = false : grisé et inactif
  component Toggle: Rectangle {
    id: toggle
    property bool on: false
    property bool ready: true
    signal toggled

    width: 46
    height: 26
    radius: 13
    color: on ? m3.primary : m3.surfaceHighest
    opacity: ready ? 1 : 0.4

    Behavior on color { ColorAnimation { duration: 150 } }

    Rectangle {
      x: toggle.on ? toggle.width - width - 3 : 3
      y: 3
      width: 20
      height: 20
      radius: 10
      color: toggle.on ? m3.inkPrimary : m3.outline

      Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent; enabled: toggle.ready; cursorShape: Qt.PointingHandCursor; onClicked: toggle.toggled() }
  }

  // Titre de carte : icône + nom, sous-titre facultatif
  component CardTitle: Column {
    property string icon
    property string title
    property string sub
    x: 18
    y: 16
    spacing: 2
    Row {
      spacing: 8
      PIcon { visible: parent.parent.icon !== ""; text: parent.parent.icon; font.pixelSize: 17; color: m3.primary }
      PText { text: parent.parent.title; font.pixelSize: 15; font.weight: Font.DemiBold }
    }
    PText { visible: text !== ""; text: parent.sub; font.pixelSize: 12; color: m3.inkVariant }
  }

  // Liste qui ne prend la molette que si elle déborde : sinon la molette change de page
  component PList: ListView {
    clip: true
    spacing: 2
    boundsBehavior: Flickable.StopAtBounds
    interactive: orientation === ListView.Horizontal ? contentWidth > width : contentHeight > height
  }

  // Ligne de liste cliquable (réseaux, appareils) ; on = connectée
  component ListRow: Rectangle {
    id: listRow
    property bool on: false
    readonly property bool containsMouse: rowMouse.containsMouse
    signal clicked(int button)
    width: ListView.view ? ListView.view.width : 0
    height: 36
    radius: 14
    color: on ? m3.secondaryContainer : rowMouse.containsMouse ? m3.surfaceHigh : "transparent"

    Behavior on color { ColorAnimation { duration: 150 } }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: function(m) { listRow.clicked(m.button) }
    }
  }

  // Curseur Material : piste épaisse, part remplie et poignée verticale ; moved() au relâchement
  component Slider: Item {
    id: slider
    property real value
    property real from: 20
    property real to: 100
    property real dragValue: 0
    // Valeur relâchée, gardée le temps que le script la relise
    property real held: -1
    // live : moved() à chaque changement pendant le glissement (volume), sinon au relâchement seulement
    property bool live: false
    readonly property real shown: sliderMouse.pressed ? dragValue : held >= 0 ? held : value
    readonly property real k: Math.max(0, Math.min(1, (shown - from) / (to - from)))
    signal moved(real value)

    height: 16

    function at(x) { return Math.round(Math.max(from, Math.min(to, from + x / width * (to - from)))) }

    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: m3.surfaceHighest }
    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(6, slider.k * parent.width); height: 6; radius: 3; color: m3.primary }
    Rectangle { x: slider.k * (parent.width - width); width: 4; height: 16; radius: 2; color: m3.primary }

    Timer { id: holdTimer; interval: 3000; onTriggered: slider.held = -1 }
    MouseArea {
      id: sliderMouse
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onPressed: function(m) { slider.dragValue = slider.at(m.x); if (slider.live) slider.moved(slider.dragValue) }
      onPositionChanged: function(m) {
        var v = slider.at(m.x)
        if (slider.live && v !== slider.dragValue) slider.moved(v)
        slider.dragValue = v
      }
      onReleased: { slider.held = slider.dragValue; holdTimer.restart(); slider.moved(slider.dragValue) }
    }
  }

  // Anneau de charge (comme CPU / RAM de l'onglet Accueil de caelestia-windows), rouge au-delà de 85 %
  component Ring: Column {
    id: ring
    property real value
    property string title
    property string sub
    readonly property color tint: value >= 85 ? m3.error : m3.primary

    width: 150
    spacing: 4

    Behavior on value { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

    Item {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 84
      height: 84

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: m3.surfaceHighest
          strokeWidth: 8
          fillColor: "transparent"
          PathAngleArc { centerX: 42; centerY: 42; radiusX: 38; radiusY: 38; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
          strokeColor: ring.tint
          strokeWidth: 8
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          PathAngleArc { centerX: 42; centerY: 42; radiusX: 38; radiusY: 38; startAngle: -90; sweepAngle: 3.6 * Math.max(0, Math.min(100, ring.value)) }
        }
      }
      PText { anchors.centerIn: parent; text: Math.round(ring.value) + "%"; font.pixelSize: 18; font.weight: Font.DemiBold }
    }
    PText { anchors.horizontalCenter: parent.horizontalCenter; text: ring.title; font.weight: Font.DemiBold }
    PText { anchors.horizontalCenter: parent.horizontalCenter; text: ring.sub; font.pixelSize: 11; color: m3.inkVariant }
  }

  // Sortie ou entrée : muet, volume, périphérique par défaut (omarchy-audio-*-set-default déplace aussi les flux en cours)
  component AudioSection: Column {
    id: section
    property string title
    property string icon
    property string mutedIcon
    property string kind
    property var items: []
    property int volume
    property bool muted

    width: parent.width
    spacing: 8

    Item {
      width: parent.width
      height: 34

      Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        PIcon { text: section.muted ? section.mutedIcon : section.icon; font.pixelSize: 17; color: section.muted ? m3.error : m3.primary }
        PText { text: section.title; font.pixelSize: 15; font.weight: Font.DemiBold }
      }
      PText {
        anchors.right: muteButton.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: section.muted ? "muet" : section.volume + " %"
        font.pixelSize: 12
        color: m3.inkVariant
      }
      IconButton {
        id: muteButton
        anchors.right: parent.right
        icon: section.mutedIcon
        active: section.muted
        onClicked: panel.run(section.kind === "output" ? "omarchy audio output volume mute-toggle" : "omarchy audio input mute", false)
      }
    }

    Slider {
      width: parent.width
      from: 0
      to: 100
      live: true
      value: section.volume
      onMoved: function(v) { panel.run("wpctl set-volume @DEFAULT_AUDIO_" + (section.kind === "output" ? "SINK" : "SOURCE") + "@ " + v + "%", false) }
    }

    Column {
      width: parent.width
      spacing: 2

      Repeater {
        model: section.items
        ListRow {
          required property var modelData
          width: parent.width
          on: modelData.active
          onClicked: if (!modelData.active) panel.run("omarchy-audio-" + section.kind + "-set-default " + modelData.id + " '" + modelData.name + "'", false)

          PIcon { x: 10; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData.icon; font.pixelSize: 16; color: parent.on ? m3.inkSecondaryContainer : m3.inkVariant }
          PText {
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 46
            text: parent.modelData.desc
            elide: Text.ElideRight
            color: parent.on ? m3.inkSecondaryContainer : m3.ink
          }
        }
      }
    }
  }

  // Limite du forfait Claude : nom · réinitialisation, pourcentage, barre (rouge dès 80 %)
  component LimitBar: Column {
    id: limit
    property string title
    property real pct
    property string reset
    readonly property color tint: pct >= 80 ? m3.error : m3.primary
    width: parent.width
    spacing: 4

    Item {
      width: parent.width
      height: 18
      PText {
        anchors.verticalCenter: parent.verticalCenter
        text: limit.title + " · " + (limit.reset ? "réinit. " + limit.reset : "indisponible")
        font.pixelSize: 12
        color: m3.inkVariant
      }
      PText { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: Math.round(limit.pct) + " %"; font.weight: Font.DemiBold; color: limit.tint }
    }
    Rectangle {
      width: parent.width
      height: 6
      radius: 3
      color: m3.surfaceHighest
      Rectangle { width: Math.max(6, parent.width * Math.min(100, limit.pct) / 100); height: 6; radius: 3; color: limit.tint }
    }
  }

  // Lecteur (playerctld, scripts/music) : pochette, morceau, progression (clic = aller à), contrôles, paroles Spotify.
  // Sert dans l'îlot (page 1) et dans la fenêtre détachée ; live = relever progression et paroles.
  component MusicCard: ClippingRectangle {
    id: musicCard
    property bool live
    // Bouton « détacher » (caché dans la fenêtre détachée)
    property bool detachable: true
    readonly property var m: panel.island.music
    readonly property bool has: m.title !== ""
    readonly property bool spotify: m.source === "spotify"
    readonly property bool sung: lyrics.value.state === "ok" && lyrics.value.lines[1] !== ""
    signal run(string command)
    signal detach

    radius: 24
    color: m3.surfaceC

    Feed { id: progress; command: CC.scripts + "music progress"; interval: 1000; active: musicCard.live; value: ({ pos: "0:00", len: "0:00", pct: 0 }) }
    // Paroles synchronisées du morceau Spotify (LRCLIB), activées par le bouton de la carte
    Feed { id: lyrics; command: CC.scripts + "music lyrics"; active: musicCard.live; value: ({ state: "off", lines: ["", "", ""] }) }

    // Fond : la pochette floutée, comme l'onglet Média de caelestia-windows
    Image {
      id: musicBg
      anchors.fill: parent
      source: musicCard.m.cover ? "file://" + musicCard.m.cover : ""
      fillMode: Image.PreserveAspectCrop
      sourceSize: Qt.size(160, 160)
      asynchronous: true
      visible: false
    }
    MultiEffect {
      anchors.fill: parent
      source: musicBg
      visible: musicBg.status === Image.Ready
      blurEnabled: true
      blur: 1
      blurMax: 48
      opacity: 0.4
    }

    // Visualiseur cava en fond, sur la moitié basse (scripts/cava panel : 6 lignes de barres puis 2 de reflet,
    // 48 barres séparées d'une espace = 95 caractères) ; à plat quand rien ne joue. Étiré pour couvrir la carte.
    Feed { id: musicViz; command: CC.scripts + "cava panel"; active: musicCard.live && panel.island.playing; value: [] }
    Item {
      id: musicVizArea
      readonly property int cols: 95
      readonly property var flat: ["", "", "", "", "", "\u2581 ".repeat(48).trim(), "\u2594 ".repeat(48).trim(), ""]
      readonly property var rows: panel.island.playing && Array.isArray(musicViz.value) && musicViz.value.length === 8 ? musicViz.value : flat

      anchors.bottom: parent.bottom
      width: parent.width
      height: parent.height * 0.5
      opacity: 0.8

      FontMetrics { id: musicVizFont; font.family: m3.icons; font.pixelSize: 10 }

      Column {
        id: musicVizRows
        spacing: -1
        transform: Scale {
          xScale: musicVizArea.width / Math.max(1, musicVizFont.advanceWidth("\u2588") * musicVizArea.cols)
          yScale: musicVizArea.height / Math.max(1, musicVizRows.implicitHeight)
        }

        Repeater {
          model: 8
          Text {
            required property int index
            width: musicVizFont.advanceWidth("\u2588") * musicVizArea.cols
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: musicVizArea.rows[index] || ""
            font.family: m3.icons
            font.pixelSize: 10
            color: index < 6 ? m3.mix(m3.tertiary, m3.primary, index / 5) : m3.alpha(m3.primary, index === 6 ? 0.6 : 0.3)
          }
        }
      }
    }

    // Pochette : 140 px dans l'îlot, plus grande dans une fenêtre détachée agrandie
    ClippingRectangle {
      id: cover
      x: 18
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(80, Math.min(parent.height - 82, parent.width * 0.4))
      height: width
      radius: 20
      color: m3.surfaceHigh

      Image {
        anchors.fill: parent
        source: musicCard.m.cover ? "file://" + musicCard.m.cover : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(480, 480)
        asynchronous: true
      }
      PIcon { anchors.centerIn: parent; visible: !musicCard.m.cover; text: "\u{F075A}"; font.pixelSize: 44; color: m3.primary }
    }

    IconButton {
      x: parent.width - width - 10
      y: 10
      width: 30
      height: 30
      visible: musicCard.detachable
      idle: "transparent"
      icon: "\u{F03CC}"
      onClicked: musicCard.detach()
    }

    // Infos et contrôles, centrés verticalement à droite de la pochette
    Item {
      x: cover.x + cover.width + 18
      y: (parent.height - height) / 2
      width: parent.width - x - 18
      height: 180

      // Lecteur (clic : passer au lecteur suivant, playerctld shift)
      Rectangle {
        visible: musicCard.has
        width: sourceRow.implicitWidth + 18
        height: 22
        radius: 11
        color: sourceMouse.containsMouse ? m3.surfaceHighest : m3.secondaryContainer

        Row {
          id: sourceRow
          anchors.centerIn: parent
          spacing: 6
          PIcon {
            text: musicCard.spotify ? "\u{F04C7}" : musicCard.m.source === "firefox" ? "\u{F0239}" : /chrom/.test(musicCard.m.source) ? "\u{F02AF}" : "\u{F075A}"
            font.pixelSize: 12
            color: m3.inkSecondaryContainer
          }
          PText {
            text: musicCard.spotify ? "Spotify" : musicCard.m.source === "firefox" ? "Firefox" : musicCard.m.source
            font.pixelSize: 11
            color: m3.inkSecondaryContainer
          }
        }
        MouseArea { id: sourceMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicCard.run("playerctld shift") }
      }

      PText { y: 30; width: parent.width - (musicCard.detachable ? 30 : 0); text: musicCard.has ? musicCard.m.title : "Rien en lecture"; font.pixelSize: 17; font.weight: Font.DemiBold; elide: Text.ElideRight }
      PText { y: 54; width: parent.width; text: musicCard.m.artist; color: m3.primary; elide: Text.ElideRight }
      // Ligne de paroles en cours, sinon l'album
      PText {
        y: 74
        width: parent.width
        text: musicCard.sung ? lyrics.value.lines[1] : musicCard.m.album
        font.pixelSize: 12
        font.italic: musicCard.sung
        color: musicCard.sung ? m3.ink : m3.inkVariant
        elide: Text.ElideRight
      }

      // Progression : clic = aller à cet endroit du morceau
      Item {
        y: 102
        width: parent.width
        height: 12
        visible: musicCard.has

        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: m3.surfaceHighest }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * Math.min(100, progress.value.pct) / 100; height: 4; radius: 2; color: m3.primary }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: function(m) { musicCard.run(CC.scripts + "music seek " + Math.round(100 * m.x / width)) }
        }
      }
      PText { y: 116; visible: musicCard.has; text: progress.value.pos; font.pixelSize: 11; color: m3.outline }
      PText { y: 116; anchors.right: parent.right; visible: musicCard.has; text: progress.value.len; font.pixelSize: 11; color: m3.outline }

      Row {
        y: 138
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 12
        enabled: musicCard.has
        opacity: musicCard.has ? 1 : 0.4

        IconButton { anchors.verticalCenter: parent.verticalCenter; idle: "transparent"; icon: "\u{F04AE}"; onClicked: musicCard.run("playerctl -p playerctld previous") }
        Rectangle {
          width: 56
          height: 40
          radius: 20
          color: playMouse.containsMouse ? Qt.lighter(m3.primary, 1.1) : m3.primary
          PIcon { anchors.centerIn: parent; text: panel.island.playing ? "\u{F03E4}" : "\u{F040A}"; font.pixelSize: 20; color: m3.inkPrimary }
          MouseArea { id: playMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicCard.run("playerctl -p playerctld play-pause") }
        }
        IconButton { anchors.verticalCenter: parent.verticalCenter; idle: "transparent"; icon: "\u{F04AD}"; onClicked: musicCard.run("playerctl -p playerctld next") }
      }
      // Paroles (Spotify seulement)
      IconButton {
        anchors.right: parent.right
        y: 141
        width: 30
        height: 30
        visible: musicCard.spotify
        icon: "\u{F0BC2}"
        active: lyrics.value.state !== "off"
        onClicked: musicCard.run(CC.scripts + "music lyrics toggle")
      }
    }
  }

  // Un onglet : fondu enchaîné avec l'onglet quitté, léger glissement (48 px) dans le sens du changement
  // et zoom de 0,97 à 1 ; un onglet invisible n'est pas dessiné
  component Page: Item {
    property int index
    readonly property bool current: index === panel.page
    width: panel.width
    height: panel.height
    x: current ? 0 : index < panel.page ? -48 : 48
    opacity: current ? 1 : 0
    scale: current ? 1 : 0.97
    visible: opacity > 0
    enabled: current

    Behavior on x { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
  }

  // Molette hors d'une liste qui défile : onglet suivant / précédent (cumul pour les pavés tactiles, une page par geste)
  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    property real acc: 0
    onWheel: function(w) {
      if (wheelPause.running) return
      acc += w.angleDelta.y
      if (Math.abs(acc) < 120) return
      panel.page = Math.max(0, Math.min(panel.pages - 1, panel.page + (acc < 0 ? 1 : -1)))
      acc = 0
      wheelPause.restart()
    }
    Timer { id: wheelPause; interval: 450 }
  }

  // ───────────────────────────── Accueil : horloge et calendrier, météo, utilisateur, notifications, Claude
  Page {
    index: 0

    // Heure : un clic déplie le calendrier, qui sort de l'horloge en poussant la météo
    Rectangle {
      x: 16
      y: 60
      width: 132
      height: 256
      radius: 24
      color: clockMouse.containsMouse ? Qt.lighter(m3.primaryContainer, 1.12) : m3.primaryContainer

      Behavior on color { ColorAnimation { duration: 150 } }

      Column {
        anchors.centerIn: parent

        PText { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(panel.now, "HH"); font.pixelSize: 56; font.weight: Font.Bold; color: m3.inkPrimaryContainer }
        PText { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(panel.now, "mm"); font.pixelSize: 56; font.weight: Font.Bold; color: m3.alpha(m3.inkPrimaryContainer, 0.6) }
        PText {
          width: 112
          topPadding: 8
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
          text: panel.island.days[panel.now.getDay()] + " " + panel.now.getDate() + " " + panel.island.months[panel.now.getMonth()]
          font.pixelSize: 12
          color: m3.inkPrimaryContainer
        }
      }
      PIcon {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        text: "\u{F0142}"
        rotation: panel.calOpen ? 180 : 0
        font.pixelSize: 16
        color: m3.alpha(m3.inkPrimaryContainer, 0.7)

        Behavior on rotation { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
      }
      MouseArea { id: clockMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.calOpen = !panel.calOpen }
    }

    // Calendrier : sa largeur passe de 0 à 320, le contenu (de largeur fixe) se découvre depuis l'horloge
    ClippingRectangle {
      id: calSlot
      x: 16 + 132 + 10
      y: 60
      width: panel.calOpen ? 320 : 0
      height: 256
      radius: 24
      color: "transparent"
      visible: width > 0
      opacity: Math.min(1, width / 160)

      Behavior on width { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: m3.emph } }

      Card {
        width: 320
        height: parent.height

        IconButton { x: 12; y: 10; width: 30; height: 30; idle: "transparent"; icon: "\u{F0141}"; onClicked: panel.monthOffset-- }
        PText {
          anchors.horizontalCenter: parent.horizontalCenter
          y: 16
          text: panel.capitalize(panel.island.months[panel.view.getMonth()]) + " " + panel.view.getFullYear()
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
        IconButton { x: parent.width - 42; y: 10; width: 30; height: 30; idle: "transparent"; icon: "\u{F0142}"; onClicked: panel.monthOffset++ }

        Grid {
          anchors.horizontalCenter: parent.horizontalCenter
          y: 50
          columns: 7

          Repeater {
            model: ["L", "M", "M", "J", "V", "S", "D"]
            PText {
              required property string modelData
              required property int index
              width: 41
              height: 22
              horizontalAlignment: Text.AlignHCenter
              text: modelData
              font.pixelSize: 12
              font.weight: Font.DemiBold
              color: index >= 5 ? m3.tertiary : m3.inkVariant
            }
          }

          Repeater {
            model: panel.cells(panel.view, panel.now)
            Item {
              required property var modelData
              width: 41
              height: 28

              Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: m3.primary; visible: parent.modelData.today }
              PText {
                anchors.centerIn: parent
                text: parent.modelData.day
                font.pixelSize: 12
                font.weight: parent.modelData.today ? Font.Bold : Font.Normal
                color: parent.modelData.today ? m3.inkPrimary : !parent.modelData.inMonth ? m3.alpha(m3.outline, 0.5)
                     : parent.modelData.weekend ? m3.tertiary : m3.ink
              }
            }
          }
        }
      }
    }

    // Météo : prend la place que lui laisse le calendrier (écart de 10 px compris dans le décalage)
    Card {
      x: calSlot.x + calSlot.width * 330 / 320
      y: 60
      width: 16 + 748 - x
      height: 256

      Column {
        x: 18
        y: 16
        width: parent.width - 36
        spacing: 2

        Row {
          spacing: 4
          PIcon { text: "\u{F034E}"; font.pixelSize: 14; color: m3.inkVariant }
          PText { anchors.verticalCenter: parent.verticalCenter; text: panel.w.place || ""; font.pixelSize: 12; color: m3.inkVariant }
        }
        Row {
          spacing: 12
          PIcon { text: panel.w.icon; font.pixelSize: 46; color: m3.primary }
          PText { anchors.verticalCenter: parent.verticalCenter; text: panel.w.temp + "°"; font.pixelSize: 46; font.weight: Font.DemiBold }
        }
        PText { width: parent.width; text: panel.w.desc; font.pixelSize: 14; elide: Text.ElideRight }
        PText { text: "Ressenti " + panel.w.feels + "° · max " + panel.w.max + "° · min " + panel.w.min + "°"; font.pixelSize: 12; color: m3.inkVariant }
      }

      Grid {
        x: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        columns: parent.width > 480 ? 4 : 2
        spacing: 8

        Repeater {
          model: [["\u{F058E}", panel.w.humidity + " %"], ["\u{F059D}", panel.w.wind + " km/h"],
                  ["\u{F059C}", panel.w.sunrise], ["\u{F059B}", panel.w.sunset]]
          Rectangle {
            required property var modelData
            width: 116
            height: 30
            radius: 15
            color: m3.surfaceHigh

            Row {
              anchors.centerIn: parent
              spacing: 6
              PIcon { text: parent.parent.modelData[0]; font.pixelSize: 15; color: m3.primary }
              PText { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.modelData[1]; font.pixelSize: 12 }
            }
          }
        }
      }
    }

    // Utilisateur : avatar (initiale), nom, durée de la session, dossiers perso et téléchargements
    Card {
      x: 16 + 748 + 10
      y: 60
      width: 260
      height: 256

      Rectangle {
        x: 18
        y: 18
        width: 60
        height: 60
        radius: 30
        color: m3.primaryContainer
        PText { anchors.centerIn: parent; text: user.value.name.charAt(0).toUpperCase(); font.pixelSize: 26; font.weight: Font.Bold; color: m3.inkPrimaryContainer }
      }
      Column {
        x: 92
        y: 22
        width: parent.width - x - 16
        spacing: 2
        PText { width: parent.width; text: user.value.name; font.pixelSize: 17; font.weight: Font.DemiBold; elide: Text.ElideRight }
        PText { text: user.value.start ? "Session · " + panel.since(user.value.start) : ""; font.pixelSize: 12; color: m3.inkVariant }
        PText { width: parent.width; text: user.value.host; font.pixelSize: 11; color: m3.outline; elide: Text.ElideRight }
      }
      Column {
        x: 14
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        width: parent.width - 28
        spacing: 8
        WideButton { width: parent.width; icon: "\u{F10B5}"; label: "Dossier perso"; bg: m3.primary; fg: m3.inkPrimary; onClicked: panel.run("xdg-open \"$HOME\"", true) }
        WideButton {
          width: parent.width
          icon: "\u{F024D}"
          label: "Téléchargements"
          bg: m3.secondaryContainer
          fg: m3.inkSecondaryContainer
          onClicked: panel.run("xdg-open \"$(xdg-user-dir DOWNLOAD)\"", true)
        }
      }
    }

    // Notifications (historique de satoum.notifications)
    Card {
      x: 16
      y: 326
      width: 604
      height: parent.height - y - 16

      Row {
        x: 18
        y: 18
        spacing: 8
        PText { text: "Notifications"; font.pixelSize: 15; font.weight: Font.DemiBold }
        Rectangle {
          visible: panel.list.length > 0
          anchors.verticalCenter: parent.verticalCenter
          width: countText.implicitWidth + 14
          height: 20
          radius: 10
          color: m3.secondaryContainer
          PText { id: countText; anchors.centerIn: parent; text: panel.list.length; font.pixelSize: 11; font.weight: Font.DemiBold; color: m3.inkSecondaryContainer }
        }
      }

      Row {
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 12
        spacing: 8
        IconButton {
          icon: panel.island.n.dnd ? "\u{F009B}" : "\u{F009A}"
          active: panel.island.n.dnd
          onClicked: panel.run("omarchy toggle notification silencing", false)
        }
        IconButton { visible: panel.list.length > 0; icon: "\u{F05E9}"; onClicked: panel.run("omarchy-shell notifications clear", false) }
      }

      PList {
        id: notifList
        x: 12
        y: 56
        width: parent.width - 24
        height: parent.height - y - 12
        spacing: 4
        model: panel.list

        delegate: Rectangle {
          required property var modelData
          width: ListView.view.width
          height: 46
          radius: 16
          color: m3.surfaceLow

          Rectangle {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: 10
            color: m3.tertiaryContainer
            PText {
              anchors.centerIn: parent
              text: parent.parent.modelData.glyph || (parent.parent.modelData.app || "?").charAt(0).toUpperCase()
              font.family: parent.parent.modelData.glyph ? m3.icons : m3.font
              font.pixelSize: 15
              font.weight: Font.Bold
              color: m3.inkTertiaryContainer
            }
          }
          Column {
            x: 50
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 50 - 64
            PText { width: parent.width; text: parent.parent.modelData.summary || ""; font.weight: Font.Medium; elide: Text.ElideRight }
            PText {
              width: parent.width
              visible: text !== ""
              text: (parent.parent.modelData.body || "").replace(/\s+/g, " ")
              font.pixelSize: 12
              color: m3.inkVariant
              elide: Text.ElideRight
            }
          }
          PText {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: panel.ago(parent.modelData.time)
            font.pixelSize: 11
            color: m3.outline
          }
        }
      }

      Column {
        anchors.centerIn: notifList
        visible: panel.list.length === 0
        spacing: 6
        PIcon { anchors.horizontalCenter: parent.horizontalCenter; text: "\u{F009A}"; font.pixelSize: 28; color: m3.outlineVariant }
        PText { text: "Rien de nouveau"; color: m3.inkVariant }
      }
    }

    // Claude : limites du forfait (scripts/claude) et tokens Claude Code de ce PC sur aujourd'hui / 7 jours
    Card {
      x: 16 + 604 + 10
      y: 326
      width: 404
      height: parent.height - y - 16

      CardTitle {
        icon: "\u273B"
        title: "Claude"
        sub: (panel.island.claude.plan || "Forfait inconnu")
             + (agents.value.working > 0 ? " · " + agents.value.working + " sous-agent(s) au travail" : "")
      }

      Column {
        x: 18
        y: 62
        width: Math.min(parent.width - 36, 480)
        spacing: 10
        LimitBar { title: "Session 5 h"; pct: panel.island.claude.session; reset: panel.island.claude.session_reset }
        LimitBar { title: "Semaine"; pct: panel.island.claude.week; reset: panel.island.claude.week_reset }
      }

      // Tableau des tokens : à droite des limites quand la carte est large, dessous sinon
      Grid {
        x: parent.width > 700 ? parent.width - width - 24 : 18
        y: parent.width > 700 ? 62 : parent.height - height - 14
        columns: 3
        rowSpacing: 2

        Repeater {
          // Tableau 3 colonnes, ligne par ligne
          model: ["Tokens", "Aujourd'hui", "7 jours",
                  "Entrées", panel.island.claude.tk_today.in, panel.island.claude.tk_week.in,
                  "Sorties", panel.island.claude.tk_today.out, panel.island.claude.tk_week.out,
                  "Cache lu", panel.island.claude.tk_today.cache, panel.island.claude.tk_week.cache]
          PText {
            required property var modelData
            required property int index
            width: index % 3 === 0 ? 96 : 100
            horizontalAlignment: index % 3 === 0 ? Text.AlignLeft : Text.AlignRight
            text: modelData
            font.pixelSize: 12
            font.weight: index < 3 || index % 3 === 0 ? Font.Normal : Font.Medium
            color: index < 3 || index % 3 === 0 ? m3.inkVariant : m3.ink
          }
        }
      }
    }
  }

  // ───────────────────────────── Média : musique, audio, Wi-Fi, Bluetooth
  Page {
    index: 1

    MusicCard {
      x: 16
      y: 60
      width: 748
      height: 256
      live: panel.island.open && panel.page === 1
      onRun: function(command) { panel.run(command, false) }
      // Ferme l'îlot et ouvre la fenêtre (recréée même si l'état était resté « détaché »)
      onDetach: {
        panel.musicDetached = false
        panel.musicDetached = true
        panel.run("", true)
      }
    }

    // Audio (scripts/audio) : colonne de droite sur toute la hauteur
    Card {
      x: 16 + 748 + 10
      y: 60
      width: 260
      height: parent.height - y - 16

      Column {
        x: 14
        y: 12
        width: parent.width - 28
        spacing: 16

        AudioSection {
          title: "Sortie"
          icon: "\u{F057E}"
          mutedIcon: "\u{F0581}"
          kind: "output"
          items: audio.value.sinks
          volume: audio.value.sink_vol
          muted: audio.value.sink_muted
        }
        AudioSection {
          title: "Entrée"
          icon: "\u{F036C}"
          mutedIcon: "\u{F036D}"
          kind: "input"
          items: audio.value.sources
          volume: audio.value.source_vol
          muted: audio.value.source_muted
        }
      }

      // Visualiseur du micro : 3 lignes au-dessus du centre, 3 en reflet (pivotées, cf. scripts/cava),
      // tassées en largeur pour tenir dans la carte
      Item {
        id: viz
        x: 14
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 18
        width: parent.width - 28
        height: vizRows.implicitHeight
        opacity: audio.value.source_muted ? 0.3 : 1
        // Colonnes les plus larges vues jusqu'ici : l'échelle ne saute pas d'une image à l'autre
        property int cols: 1
        readonly property var rows: Array.isArray(micViz.value) ? micViz.value : []
        onRowsChanged: cols = Math.max(cols, ...rows.map(r => r.length))

        FontMetrics { id: vizFont; font.family: m3.icons; font.pixelSize: 10 }

        Column {
          id: vizRows
          spacing: -1
          transform: Scale { xScale: viz.width / Math.max(1, vizFont.advanceWidth("█") * viz.cols) }

          Repeater {
            model: 6
            PText {
              required property int index
              width: vizFont.advanceWidth("█") * viz.cols
              horizontalAlignment: Text.AlignHCenter
              text: viz.rows[index] || ""
              font.family: m3.icons
              font.pixelSize: 10
              rotation: index >= 3 ? 180 : 0
              color: index < 3 ? m3.mix(m3.tertiary, m3.primary, index / 2) : m3.alpha(m3.tertiary, [0.9, 0.55, 0.3][index - 3])
            }
          }
        }
      }
    }

    // Wi-Fi (scripts/network, NetworkManager) : clic = connecter, clic droit = oublier un réseau connu
    Card {
      x: 16
      y: 326
      width: 369
      height: parent.height - y - 16

      CardTitle {
        icon: "\u{F0928}"
        title: "Wi-Fi"
        sub: panel.island.wifi.ssid === "" ? "Déconnecté"
           : panel.island.wifi.type === "eth" ? "Ethernet · " + panel.island.wifi.ip
           : panel.island.wifi.signal + " % · " + panel.island.wifi.ip
      }
      IconButton { anchors.right: parent.right; anchors.rightMargin: 14; y: 12; icon: "\u{F0450}"; onClicked: panel.run(CC.scripts + "network scan", false) }

      PList {
        id: wifiList
        x: 10
        y: 66
        width: parent.width - 20
        height: parent.height - y - 10
        model: net.value.wifi
        visible: panel.wifiPending === ""

        delegate: ListRow {
          id: wifiRow
          required property var modelData
          on: modelData.active
          onClicked: function(button) {
            if (button === Qt.RightButton) {
              if (modelData.known) panel.run(CC.scripts + "network forget " + modelData.id, false)
            } else if (modelData.secure && !modelData.known) {
              panel.wifiPendingName = modelData.ssid
              panel.wifiPending = modelData.id
            } else if (!modelData.active) {
              panel.run(CC.scripts + "network connect " + modelData.id, false)
            }
          }

          PIcon { x: 10; anchors.verticalCenter: parent.verticalCenter; text: panel.wifiIcon(wifiRow.modelData.signal); font.pixelSize: 16; color: wifiRow.on ? m3.inkSecondaryContainer : m3.inkVariant }
          PText {
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 36 - 28
            text: wifiRow.modelData.ssid
            elide: Text.ElideRight
            color: wifiRow.on ? m3.inkSecondaryContainer : m3.ink
          }
          PIcon { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; visible: wifiRow.modelData.secure; text: "\u{F033E}"; font.pixelSize: 12; color: m3.outline }
        }
      }

      PText {
        anchors.centerIn: wifiList
        visible: panel.wifiPending === "" && net.value.wifi.length === 0
        text: "Recherche des réseaux…"
        color: m3.inkVariant
      }

      // Saisie du mot de passe d'un réseau inconnu (l'îlot prend alors le clavier, cf. cc-island.qml)
      Column {
        x: 14
        y: 70
        width: parent.width - 28
        spacing: 8
        visible: panel.wifiPending !== ""
        onVisibleChanged: if (visible) passInput.forceActiveFocus()

        PText { width: parent.width; text: "Mot de passe · " + panel.wifiPendingName; font.pixelSize: 12; color: m3.inkVariant; elide: Text.ElideRight }
        Rectangle {
          width: parent.width
          height: 40
          radius: 20
          color: m3.surfaceHigh
          border.width: 2
          border.color: m3.primary

          TextInput {
            id: passInput
            x: 16
            width: parent.width - 32
            anchors.verticalCenter: parent.verticalCenter
            echoMode: TextInput.Password
            color: m3.ink
            selectionColor: m3.primaryContainer
            font.family: m3.font
            font.pixelSize: 13
            clip: true
            onAccepted: { panel.connectWifi(panel.wifiPending, text); text = "" }
            Keys.onEscapePressed: { panel.wifiPending = ""; text = "" }
          }
        }
        Row {
          anchors.right: parent.right
          spacing: 8
          IconButton { icon: "\u{F0156}"; onClicked: { panel.wifiPending = ""; passInput.text = "" } }
          IconButton { icon: "\u{F0142}"; active: true; onClicked: passInput.accepted() }
        }
      }
    }

    // Bluetooth (scripts/network, bluetoothctl) : clic = connecter / déconnecter
    Card {
      x: 16 + 369 + 10
      y: 326
      width: 369
      height: parent.height - y - 16

      CardTitle {
        icon: net.value.bt_on ? "\u{F00AF}" : "\u{F00B2}"
        title: "Bluetooth"
        sub: !net.value.bt_on ? "Désactivé" : net.value.bt.filter(d => d.connected).length + " connecté(s)"
      }
      IconButton {
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 12
        icon: net.value.bt_on ? "\u{F00AF}" : "\u{F00B2}"
        active: net.value.bt_on
        onClicked: panel.run("bluetoothctl power " + (net.value.bt_on ? "off" : "on"), false)
      }

      PList {
        id: btList
        x: 10
        y: 66
        width: parent.width - 20
        height: parent.height - y - 10
        model: net.value.bt_on ? net.value.bt : []

        delegate: ListRow {
          id: btRow
          required property var modelData
          on: modelData.connected
          onClicked: panel.run(CC.scripts + "network bt " + modelData.mac, false)

          PIcon { x: 10; anchors.verticalCenter: parent.verticalCenter; text: btRow.on ? "\u{F00B1}" : "\u{F00AF}"; font.pixelSize: 16; color: btRow.on ? m3.inkSecondaryContainer : m3.inkVariant }
          PText {
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 36 - (battery.visible ? battery.width + 16 : 10)
            text: btRow.modelData.name
            elide: Text.ElideRight
            color: btRow.on ? m3.inkSecondaryContainer : m3.ink
          }
          Rectangle {
            id: battery
            visible: btRow.modelData.battery >= 0
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: batteryText.implicitWidth + 12
            height: 20
            radius: 10
            color: btRow.modelData.battery <= 20 ? m3.tertiaryContainer : m3.surfaceHighest
            PText { id: batteryText; anchors.centerIn: parent; text: btRow.modelData.battery + " %"; font.pixelSize: 11 }
          }
        }
      }

      PText {
        anchors.centerIn: btList
        visible: net.value.bt_on && net.value.bt.length === 0
        text: "Aucun appareil"
        color: m3.inkVariant
      }
    }
  }

  // ───────────────────────────── Performance : performances, stockage, ventilateurs, frame gen
  Page {
    index: 2

    // Performances (scripts/perf) : charges en anneaux, températures en tuiles
    Card {
      x: 16
      y: 60
      width: 708
      height: 296

      CardTitle { icon: "\u{F04C5}"; title: "Performances"; sub: panel.p.uptime ? "Allumé depuis " + panel.p.uptime : "" }

      Row {
        x: 18
        // Au milieu de la place entre le titre et les tuiles de températures
        y: 66 + (parent.height - 296) / 2
        spacing: 24

        Ring { value: panel.p.cpu || 0; title: "CPU"; sub: panel.p.freq + " GHz" }
        Ring { value: panel.p.mem.pct || 0; title: "RAM"; sub: (panel.p.mem.used || 0) + " / " + (panel.p.mem.total || 0) + " Go" }
        Ring { value: panel.p.gpu.busy || 0; title: "GPU"; sub: ((panel.p.gpu.clock || 0) / 1000).toFixed(1) + " GHz · " + (panel.p.gpu.power || 0) + " W" }
        Ring { value: panel.p.gpu.vram_pct || 0; title: "VRAM"; sub: (panel.p.gpu.vram_used || 0) + " / " + (panel.p.gpu.vram_total || 0) + " Go" }
      }

      Row {
        x: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        spacing: 8

        Repeater {
          // [nom, valeur affichée, valeur pour l'alerte (rouge au-delà de 85)]
          model: [["CPU", (panel.p.temps.cpu ?? "--") + "°", panel.p.temps.cpu], ["GPU", (panel.p.gpu.temp_junction ?? "--") + "°", panel.p.gpu.temp_junction],
                  ["Liquide", (panel.p.temps.coolant ?? "--") + "°", 0], ["SSD", (panel.p.temps.ssd ?? "--") + "°", panel.p.temps.ssd],
                  ["Carte mère", (panel.p.temps.board ?? "--") + "°", panel.p.temps.board],
                  ["Disque", (panel.p.disk.pct ?? "--") + " %", panel.p.disk.pct]]
          Rectangle {
            required property var modelData
            width: 105
            height: 46
            radius: 16
            color: m3.surfaceHigh

            Column {
              anchors.centerIn: parent
              PText { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.modelData[0]; font.pixelSize: 11; color: m3.inkVariant }
              PText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: parent.parent.modelData[1]
                font.pixelSize: 15
                font.weight: Font.DemiBold
                color: parent.parent.modelData[2] >= 85 ? m3.error : m3.ink
              }
            }
          }
        }
      }
    }

    // Stockage (scripts/disks) : occupation de chaque disque, débits de lecture et d'écriture en direct
    Card {
      x: 16
      y: 366
      width: 708
      height: parent.height - y - 16

      CardTitle { icon: "\u{F02CA}"; title: "Stockage" }

      Column {
        x: 18
        y: 58
        width: parent.width - 36
        spacing: 12

        Repeater {
          model: disks.value
          Item {
            required property var modelData
            readonly property var d: modelData
            readonly property int pct: d.total ? Math.round(100 * d.used / d.total) : 0
            width: parent.width
            height: 38

            Column {
              width: 250
              anchors.verticalCenter: parent.verticalCenter
              PText { width: parent.width; text: parent.parent.d.model; font.weight: Font.Medium; elide: Text.ElideRight }
              PText {
                width: parent.width
                text: parent.parent.d.name + " · " + (parent.parent.d.mounts.length ? parent.parent.d.mounts.join(", ") : "non monté")
                font.pixelSize: 11
                color: m3.outline
                elide: Text.ElideRight
              }
            }
            Item {
              x: 266
              width: 220
              height: parent.height

              Rectangle {
                y: 8
                width: parent.width
                height: 6
                radius: 3
                color: m3.surfaceHighest
                visible: parent.parent.d.total > 0
                Rectangle { width: Math.max(6, parent.width * parent.parent.parent.pct / 100); height: 6; radius: 3; color: parent.parent.parent.pct >= 90 ? m3.error : m3.primary }
              }
              PText {
                y: 20
                text: parent.parent.d.total ? panel.bytes(parent.parent.d.used) + " / " + panel.bytes(parent.parent.d.total) + " · " + parent.parent.pct + " %"
                                            : panel.bytes(parent.parent.d.size)
                font.pixelSize: 11
                color: m3.inkVariant
              }
            }
            // Lecture ↓, écriture ↑ ; largeur fixe pour que les valeurs ne fassent pas bouger la ligne
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: 14
              Row {
                spacing: 4
                PIcon { text: "\u{F0045}"; font.pixelSize: 14; color: m3.primary }
                PText { width: 66; horizontalAlignment: Text.AlignRight; text: panel.bytes(parent.parent.parent.d.read) + "/s" }
              }
              Row {
                spacing: 4
                PIcon { text: "\u{F005D}"; font.pixelSize: 14; color: m3.tertiary }
                PText { width: 66; horizontalAlignment: Text.AlignRight; text: panel.bytes(parent.parent.parent.d.write) + "/s" }
              }
            }
          }
        }
      }
    }

    // Ventilateurs (scripts/fans) : profils + un curseur par canal réglable
    Card {
      x: 16 + 708 + 10
      y: 60
      width: 300
      height: 296

      CardTitle { icon: "\u{F0210}"; title: "Ventilateurs" }

      Row {
        x: 14
        y: 50
        spacing: 6

        Repeater {
          model: panel.profiles
          Rectangle {
            required property var modelData
            readonly property bool on: panel.fanProfile === modelData.id
            width: 63
            height: 32
            radius: 16
            color: on ? m3.primary : chipMouse.containsMouse ? m3.surfaceHighest : m3.surfaceHigh

            Behavior on color { ColorAnimation { duration: 150 } }

            PText { anchors.centerIn: parent; text: parent.modelData.label; font.pixelSize: 12; font.weight: Font.Medium; color: parent.on ? m3.inkPrimary : m3.inkVariant }
            MouseArea {
              id: chipMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: panel.run(CC.scripts + (parent.modelData.pct ? "fans all " + parent.modelData.pct : "fans auto"), false)
            }
          }
        }
      }

      Column {
        x: 18
        y: 96
        width: parent.width - 36
        spacing: 4

        Repeater {
          model: panel.fanList
          Item {
            required property var modelData
            width: parent.width
            height: 34

            PText { text: parent.modelData.label + (parent.modelData.auto ? " · auto" : ""); font.pixelSize: 12 }
            PText {
              anchors.right: parent.right
              text: Math.round(fanSlider.shown) + " % · " + parent.modelData.rpm + " tr/min"
              font.pixelSize: 11
              color: m3.outline
            }
            Slider {
              id: fanSlider
              y: 17
              width: parent.width
              value: parent.modelData.pct
              onMoved: function(v) { panel.run(CC.scripts + "fans set " + parent.modelData.pwm + " " + v, false) }
            }
          }
        }
      }
    }

    // Frame gen lsfg-vk (Lossless Scaling) pour les jeux lancés avec « gamerun %command% » : scripts/gaming réécrit
    // le profil « ilot » de ~/.config/lsfg-vk/conf.toml, que lsfg-vk relit à chaud (réglages appliqués en pleine partie)
    Card {
      x: 16 + 708 + 10
      y: 366
      width: 300
      height: parent.height - y - 16

      CardTitle { icon: "\u{F0EB5}"; title: "Frame gen"; sub: "lsfg-vk · Lossless Scaling" }
      Toggle {
        anchors.right: parent.right
        anchors.rightMargin: 16
        y: 20
        on: gaming.value.fg && gaming.value.fg_ready
        ready: gaming.value.fg_ready
        onToggled: panel.run(CC.scripts + "gaming fg", false)
      }

      Column {
        x: 18
        y: 66
        width: parent.width - 36
        spacing: 12
        opacity: gaming.value.fg && gaming.value.fg_ready ? 1 : 0.45

        Behavior on opacity { NumberAnimation { duration: 200 } }

        // Multiplicateur : nombre d'images affichées par image rendue
        Row {
          spacing: 6
          PText { width: 84; anchors.verticalCenter: parent.verticalCenter; text: "Images"; font.pixelSize: 12; color: m3.inkVariant }
          Repeater {
            model: [2, 3, 4]
            Rectangle {
              required property int modelData
              readonly property bool on: gaming.value.mult === modelData
              width: 52
              height: 30
              radius: 15
              color: on ? m3.primary : multMouse.containsMouse ? m3.surfaceHighest : m3.surfaceHigh

              Behavior on color { ColorAnimation { duration: 150 } }

              PText { anchors.centerIn: parent; text: "×" + parent.modelData; font.weight: Font.Medium; color: parent.on ? m3.inkPrimary : m3.inkVariant }
              MouseArea { id: multMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.run(CC.scripts + "gaming mult " + parent.modelData, false) }
            }
          }
        }

        // Flow scale : résolution du calcul du mouvement (plus bas = plus léger, un peu moins précis)
        Item {
          width: parent.width
          height: 34
          PText { text: "Flow scale"; font.pixelSize: 12; color: m3.inkVariant }
          PText { anchors.right: parent.right; text: Math.round(flowSlider.shown) + " %"; font.pixelSize: 12 }
          Slider {
            id: flowSlider
            y: 18
            width: parent.width
            from: 25
            to: 100
            value: gaming.value.flow
            onMoved: function(v) { panel.run(CC.scripts + "gaming flow " + v, false) }
          }
        }

        Item {
          width: parent.width
          height: 26
          PText { anchors.verticalCenter: parent.verticalCenter; text: "Mode performance"; font.pixelSize: 12; color: m3.inkVariant }
          Toggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            on: gaming.value.perf
            onToggled: panel.run(CC.scripts + "gaming perf", false)
          }
        }

        // Overlay MangoHud (fps rendus + état de la frame gen) dans le jeu, montré / caché en direct
        Item {
          width: parent.width
          height: 26
          PText { anchors.verticalCenter: parent.verticalCenter; text: "Overlay FPS en jeu"; font.pixelSize: 12; color: m3.inkVariant }
          Toggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            on: gaming.value.hud
            onToggled: panel.run(CC.scripts + "gaming hud", false)
          }
        }
      }

      PText {
        x: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        width: parent.width - 36
        wrapMode: Text.WordWrap
        // État réel : lsfg-vk chargé dans un jeu en cours (scripts/gaming, champ active)
        readonly property bool live: Array.isArray(gaming.value.active) && gaming.value.active.length > 0
        text: !gaming.value.fg_ready ? "Installer Lossless Scaling (Steam) pour activer la frame gen"
            : live ? (gaming.value.fg ? "\u25CF Active dans " + gaming.value.active.join(", ") + " · \u00D7" + gaming.value.mult
                                      : "\u25CB Chargée dans " + gaming.value.active.join(", ") + " · coupée")
            : "Aucun jeu lancé avec gamerun %command%"
        font.pixelSize: 11
        color: !gaming.value.fg_ready ? m3.error : live && gaming.value.fg ? m3.tertiary : m3.outline
      }
    }
  }

  // ───────────────────────────── Apps : favoris (~/.config/omarchy/island-apps.txt) et jeux, un clic pour lancer
  Page {
    index: 3

    Card {
      x: 16
      y: 60
      width: 1018
      height: 236

      CardTitle { icon: "\u{F003B}"; title: "Applications" }

      GridView {
        x: 14
        y: 54
        width: parent.width - 28
        height: parent.height - y - 10
        cellWidth: width / 10
        cellHeight: 84
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        model: (apps.value.apps || []).concat([{ add: true }, { newFolder: true }])

        delegate: AppTile {
          required property var modelData
          width: GridView.view.cellWidth
          height: GridView.view.cellHeight
          app: modelData
          add: modelData.add === true
          removable: !special
          onClicked: {
            if (add) { panel.pickTarget = ""; panel.picking = true }
            else if (newFolder) panel.newFolder()
            else if (isFolder) panel.folderOpen = app.folder
            else panel.launch(app.id)
          }
          // La croix d'un dossier le supprime (ses applis reviennent dans les favoris)
          onRemoved: if (isFolder) panel.favorite("folder-delete", app.folder); else panel.favorite("remove", app.id)
        }
      }
    }

    // Jeux : jaquettes Steam, du plus récemment joué ; la molette fait défiler la rangée quand elle déborde
    Card {
      x: 16
      y: 306
      width: 1018
      height: parent.height - y - 16

      CardTitle { icon: "\u{F0297}"; title: "Jeux"; sub: apps.value.games.length + " jeux · du plus récemment joué" }

      PList {
        x: 14
        y: 62
        width: parent.width - 28
        height: parent.height - y - 14
        orientation: ListView.Horizontal
        spacing: 10
        model: apps.value.games

        delegate: ClippingRectangle {
          id: gameTile
          required property var modelData
          width: height * 2 / 3
          height: ListView.view.height
          radius: 16
          color: m3.surfaceHigh
          border.width: gameMouse.containsMouse ? 2 : 0
          border.color: m3.primary

          Image {
            id: cover
            anchors.fill: parent
            source: gameTile.modelData.cover ? "file://" + gameTile.modelData.cover : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(300, 450)
            asynchronous: true
          }
          // Sans jaquette (jeu hors Steam) : icône et nom
          Column {
            anchors.centerIn: parent
            width: parent.width - 20
            spacing: 10
            visible: cover.status !== Image.Ready
            Image {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 56
              height: 56
              source: panel.iconSource(gameTile.modelData.icon)
              sourceSize: Qt.size(112, 112)
              asynchronous: true
            }
            PText { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: gameTile.modelData.name; font.weight: Font.Medium }
          }
          // Nom au survol, sur un dégradé en bas de la jaquette
          Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 56
            visible: gameMouse.containsMouse && cover.status === Image.Ready
            gradient: Gradient {
              GradientStop { position: 0; color: "transparent" }
              GradientStop { position: 1; color: m3.alpha(m3.surface, 0.9) }
            }
            PText { x: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 8; width: parent.width - 20; text: gameTile.modelData.name; font.weight: Font.DemiBold; elide: Text.ElideRight }
          }
          MouseArea { id: gameMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.launch(gameTile.modelData.id) }
        }
      }
    }

    // Dossier ouvert : nom modifiable (Entrée), ses applis (clic = lancer, × = retirer du dossier), suppression
    Card {
      x: 16
      y: 60
      width: 1018
      height: parent.height - y - 16
      opacity: panel.folderOpen !== "" ? 1 : 0
      scale: panel.folderOpen !== "" ? 1 : 0.97
      visible: opacity > 0
      enabled: panel.folderOpen !== "" && !panel.picking

      Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

      PIcon { x: 20; y: 21; text: "\u{F024B}"; font.pixelSize: 20; color: m3.primary }
      Rectangle {
        x: 48
        y: 12
        width: 380
        height: 38
        radius: 19
        color: folderName.activeFocus ? m3.surfaceHigh : nameMouse.containsMouse ? m3.surfaceLow : "transparent"
        border.width: folderName.activeFocus ? 2 : 0
        border.color: m3.primary

        TextInput {
          id: folderName
          x: 14
          width: parent.width - 28
          anchors.verticalCenter: parent.verticalCenter
          color: m3.ink
          selectionColor: m3.primaryContainer
          font.family: m3.font
          font.pixelSize: 16
          font.weight: Font.DemiBold
          maximumLength: 40
          clip: true
          onAccepted: { panel.renameFolder(text); focus = false }
          Keys.onEscapePressed: { text = panel.folderOpen; focus = false }
        }
        // Clic sur le nom pour le modifier
        MouseArea { id: nameMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.IBeamCursor; visible: !folderName.activeFocus; onClicked: folderName.forceActiveFocus() }
      }
      PText {
        x: 446
        y: 24
        text: (panel.openFolderData ? panel.openFolderData.apps.length : 0) + " applications"
        font.pixelSize: 12
        color: m3.inkVariant
      }
      Row {
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 12
        spacing: 8
        IconButton { icon: "\u{F0A7A}"; onClicked: { panel.favorite("folder-delete", panel.folderOpen); panel.folderOpen = "" } }
        IconButton { icon: "\u{F0156}"; onClicked: panel.folderOpen = "" }
      }

      GridView {
        x: 14
        y: 66
        width: parent.width - 28
        height: parent.height - y - 10
        cellWidth: width / 10
        cellHeight: 84
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        model: (panel.openFolderData ? panel.openFolderData.apps : []).concat([{ add: true }])

        delegate: AppTile {
          required property var modelData
          width: GridView.view.cellWidth
          height: GridView.view.cellHeight
          app: modelData
          add: modelData.add === true
          removable: !add
          onClicked: if (add) { panel.pickTarget = panel.folderOpen; panel.picking = true } else panel.launch(app.id)
          onRemoved: panel.favorite("folder-remove", panel.folderOpen, app.id)
        }
      }
    }

    // Sélecteur (tuile « Ajouter ») : toutes les applis installées pas encore en favoris ; un clic les ajoute
    Card {
      x: 16
      y: 60
      width: 1018
      height: parent.height - y - 16
      opacity: panel.picking ? 1 : 0
      scale: panel.picking ? 1 : 0.97
      visible: opacity > 0
      enabled: panel.picking
      onEnabledChanged: if (enabled) { searchInput.text = ""; searchInput.forceActiveFocus() }

      Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

      CardTitle {
        icon: "\u{F0415}"
        title: panel.pickTarget ? "Ajouter au dossier « " + panel.pickTarget + " »" : "Ajouter une application"
        sub: panel.candidates.length + " disponibles · un clic pour l'ajouter"
      }
      IconButton { anchors.right: parent.right; anchors.rightMargin: 14; y: 12; icon: "\u{F0156}"; onClicked: panel.picking = false }

      Rectangle {
        x: 18
        y: 64
        width: parent.width - 36
        height: 40
        radius: 20
        color: m3.surfaceHigh
        border.width: 2
        border.color: searchInput.activeFocus ? m3.primary : "transparent"

        PIcon { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; font.pixelSize: 17; color: m3.inkVariant }
        TextInput {
          id: searchInput
          x: 42
          width: parent.width - 58
          anchors.verticalCenter: parent.verticalCenter
          color: m3.ink
          selectionColor: m3.primaryContainer
          font.family: m3.font
          font.pixelSize: 13
          clip: true
          onTextChanged: panel.pickQuery = text
          Keys.onEscapePressed: panel.picking = false
          // Entrée : ajoute la première appli trouvée
          onAccepted: if (panel.candidates.length) panel.pick(panel.candidates[0].id)
        }
        PText { x: 42; anchors.verticalCenter: parent.verticalCenter; visible: searchInput.text === ""; text: "Rechercher une application…"; color: m3.outline }
      }

      GridView {
        id: pickGrid
        x: 14
        y: 116
        width: parent.width - 28
        height: parent.height - y - 10
        cellWidth: width / 10
        cellHeight: 84
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        // Tuiles créées seulement sélecteur ouvert (86 applis à l'écran sinon pour rien)
        model: panel.picking ? panel.candidates : []

        delegate: AppTile {
          required property var modelData
          width: GridView.view.cellWidth
          height: GridView.view.cellHeight
          app: modelData
          onClicked: panel.pick(app.id)
        }
      }
      PText { anchors.centerIn: pickGrid; visible: panel.candidates.length === 0; text: "Aucune application trouvée"; color: m3.inkVariant }
    }
  }

  // ───────────────────────────── Outils : diagnostic et relances (scripts/debug), bureaux, plantages
  Page {
    index: 4

    // Diagnostic : contrôles en échec d'abord, avec leur correction (« Voir » ouvre un terminal de consultation)
    Card {
      x: 16
      y: 60
      width: 380
      height: parent.height - y - 16

      Rectangle {
        x: 18
        y: 16
        width: 40
        height: 40
        radius: 20
        color: panel.warn > 0 ? m3.error : m3.primaryContainer
        PIcon { anchors.centerIn: parent; text: panel.warn > 0 ? "\u{F0026}" : "\u{F012C}"; color: panel.warn > 0 ? m3.surface : m3.inkPrimaryContainer }
      }
      Column {
        x: 70
        y: 17
        spacing: 2
        PText {
          text: panel.warn > 0 ? panel.warn + " point" + (panel.warn > 1 ? "s" : "") + " à vérifier" : "Tout roule"
          font.pixelSize: 15
          font.weight: Font.DemiBold
        }
        PText {
          text: checks.value.at ? checks.value.total + " contrôles · vérifié à " + checks.value.at : "Contrôle en cours…"
          font.pixelSize: 12
          color: m3.inkVariant
        }
      }

      PList {
        x: 10
        y: 70
        width: parent.width - 20
        height: parent.height - y - 12
        model: panel.checkList

        delegate: Rectangle {
          id: checkRow
          required property var modelData
          readonly property var c: modelData
          readonly property bool view: ["failed", "crash", "hyprerr"].indexOf(c.fix) >= 0
          width: ListView.view.width
          // En échec : le détail tient sur deux lignes
          height: c.ok ? 38 : 52
          radius: 14
          color: c.ok ? "transparent" : m3.alpha(m3.error, 0.12)

          PIcon { x: 10; width: 20; anchors.verticalCenter: parent.verticalCenter; text: checkRow.c.icon; font.pixelSize: 17; color: checkRow.c.ok ? m3.primary : m3.error }
          Column {
            x: 40
            width: (fixButton.visible ? fixButton.x - 8 : parent.width - 10) - x
            anchors.verticalCenter: parent.verticalCenter
            PText { width: parent.width; text: checkRow.c.title; font.weight: Font.Medium; elide: Text.ElideRight }
            PText {
              width: parent.width
              text: checkRow.c.detail
              font.pixelSize: 11
              color: m3.inkVariant
              elide: Text.ElideRight
              wrapMode: checkRow.c.ok ? Text.NoWrap : Text.WordWrap
              maximumLineCount: 2
            }
          }
          Rectangle {
            id: fixButton
            visible: checkRow.c.fix !== ""
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: fixText.implicitWidth + 24
            height: 28
            radius: 14
            color: fixMouse.containsMouse ? Qt.lighter(m3.primary, 1.12) : m3.primary

            Behavior on color { ColorAnimation { duration: 150 } }

            PText { id: fixText; anchors.centerIn: parent; text: checkRow.view ? "Voir" : "Corriger"; font.pixelSize: 12; font.weight: Font.Medium; color: m3.inkPrimary }
            MouseArea { id: fixMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.run(CC.scripts + "debug " + checkRow.c.fix, checkRow.view) }
          }
        }
      }
    }

    // Relances : l'aide de la tuile survolée s'affiche en face du titre
    Card {
      x: 406
      y: 60
      width: 628
      height: 236

      CardTitle { icon: "\u{F0453}"; title: "Relancer" }
      PText {
        anchors.right: parent.right
        anchors.rightMargin: 18
        y: 19
        width: parent.width - 170
        horizontalAlignment: Text.AlignRight
        text: panel.toolHint
        font.pixelSize: 11
        color: m3.inkVariant
        elide: Text.ElideRight
      }

      Grid {
        x: 18
        y: 50
        columns: 5
        spacing: 8

        Repeater {
          model: panel.tools
          Rectangle {
            required property var modelData
            width: 112
            height: 52
            radius: 16
            color: toolMouse.containsMouse ? m3.surfaceHighest : m3.surfaceHigh

            Behavior on color { ColorAnimation { duration: 150 } }

            Column {
              anchors.centerIn: parent
              spacing: 2
              PIcon { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.modelData[1]; color: parent.parent.modelData[0] === "kill" ? m3.error : m3.primary }
              PText { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.modelData[2]; font.pixelSize: 11 }
            }
            MouseArea {
              id: toolMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: panel.toolHint = parent.modelData[3]
              onExited: if (panel.toolHint === parent.modelData[3]) panel.toolHint = ""
              onClicked: panel.run(CC.scripts + "debug " + parent.modelData[0], parent.modelData[4])
            }
          }
        }
      }
    }

    // Bureaux (scripts/desks) : sauvegarder, restaurer (rouvre les fenêtres manquantes), supprimer la sauvegarde
    Card {
      x: 406
      y: 306
      width: 340
      height: parent.height - y - 16

      CardTitle { icon: "\u{F0570}"; title: "Bureaux" }

      PList {
        x: 10
        y: 50
        width: parent.width - 20
        height: parent.height - y - 12
        model: desks.value

        delegate: Rectangle {
          id: deskRow
          required property var modelData
          readonly property var d: modelData
          width: ListView.view.width
          height: 44
          radius: 14
          color: d.focused ? m3.secondaryContainer : "transparent"

          PText { x: 12; width: 18; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter; text: deskRow.d.id; font.pixelSize: 15; font.weight: Font.DemiBold; color: m3.primary }
          Column {
            x: 40
            width: deskButtons.x - 8 - x
            anchors.verticalCenter: parent.verticalCenter
            PText { width: parent.width; text: "Bureau " + deskRow.d.id + " · " + deskRow.d.open + " fenêtre" + (deskRow.d.open > 1 ? "s" : ""); elide: Text.ElideRight }
            PText {
              width: parent.width
              text: deskRow.d.saved > 0 ? deskRow.d.saved + " sauvegardées · " + deskRow.d.date : "Pas de sauvegarde"
              font.pixelSize: 11
              color: m3.inkVariant
              elide: Text.ElideRight
            }
          }
          Row {
            id: deskButtons
            anchors.right: parent.right
            anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Repeater {
              // [icône, actif, commande] ; le reload fait relire les .layout à desks.lua (règles de placement)
              model: [["\u{F0193}", deskRow.d.open > 0, "~/.local/bin/desk-save " + deskRow.d.id],
                      ["\u{F0453}", deskRow.d.saved > 0, "~/.local/bin/desk-restore " + deskRow.d.id],
                      ["\u{F01B4}", deskRow.d.saved > 0, "rm -f ~/.config/hypr/desk" + deskRow.d.id + ".layout && hyprctl reload >/dev/null && notify-send 'Bureau "
                                                         + deskRow.d.id + "' 'Sauvegarde supprimée'"]]
              IconButton {
                required property var modelData
                width: 30
                height: 30
                radius: 15
                icon: modelData[0]
                idle: m3.surfaceHighest
                enabled: modelData[1]
                opacity: enabled ? 1 : 0.35
                onClicked: panel.run(modelData[2], false)
              }
            }
          }
        }
      }
    }

    // Plantages des 7 derniers jours (coredumpctl) : voir le rapport complet, ou le copier pour demander de l'aide
    Card {
      x: 756
      y: 306
      width: 278
      height: parent.height - y - 16

      CardTitle { icon: "\u{F068C}"; title: "Plantages" }
      PText { anchors.right: parent.right; anchors.rightMargin: 18; y: 19; text: crashes.value.count + " · 7 j"; font.pixelSize: 11; color: m3.inkVariant }

      PList {
        id: crashList
        x: 10
        y: 50
        width: parent.width - 20
        height: parent.height - y - 12
        model: crashes.value.items

        delegate: Item {
          id: crashRow
          required property var modelData
          readonly property var c: modelData
          width: ListView.view.width
          height: 42

          Column {
            x: 8
            width: crashButtons.x - 8 - x
            anchors.verticalCenter: parent.verticalCenter
            PText { width: parent.width; text: crashRow.c.name + (crashRow.c.n > 1 ? "  ×" + crashRow.c.n : ""); font.weight: Font.Medium; elide: Text.ElideRight }
            PText { width: parent.width; text: crashRow.c.sub; font.pixelSize: 11; color: crashRow.c.recent ? m3.error : m3.inkVariant; elide: Text.ElideRight }
          }
          Row {
            id: crashButtons
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            IconButton { width: 30; height: 30; radius: 15; icon: "\u{F0208}"; onClicked: panel.run(CC.scripts + "debug crash " + crashRow.c.pid, true) }
            IconButton { width: 30; height: 30; radius: 15; icon: "\u{F018F}"; onClicked: panel.run(CC.scripts + "debug crashcopy " + crashRow.c.pid, false) }
          }
        }
      }
      PText { anchors.centerIn: crashList; visible: crashes.value.count === 0; text: "Aucun plantage"; color: m3.inkVariant }
    }
  }

  // ───────────────────────────── Chat : discussions à gauche, modèle local (Ollama) à droite, réglages des modèles
  Page {
    index: 5

    // Discussions, la plus récente en haut
    Card {
      x: 16
      y: 60
      width: 250
      height: parent.height - y - 16

      Rectangle {
        x: 12
        y: 12
        width: parent.width - 24
        height: 42
        radius: 21
        color: newMouse.containsMouse ? Qt.lighter(m3.primaryContainer, 1.12) : m3.primaryContainer
        opacity: panel.chatBusy ? 0.5 : 1

        Behavior on color { ColorAnimation { duration: 150 } }

        Row {
          anchors.centerIn: parent
          spacing: 8
          PIcon { text: "\u{F0415}"; font.pixelSize: 17; color: m3.inkPrimaryContainer }
          PText { anchors.verticalCenter: parent.verticalCenter; text: "Nouvelle discussion"; font.weight: Font.Medium; color: m3.inkPrimaryContainer }
        }
        MouseArea { id: newMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.openChat("") }
      }

      PList {
        id: chatsList
        x: 8
        y: 64
        width: parent.width - 16
        height: parent.height - y - 8
        model: panel.chats

        delegate: ListRow {
          id: chatRow
          required property var modelData
          readonly property var c: modelData
          on: c.id === panel.currentChat
          height: 48
          onClicked: panel.openChat(c.id)

          Column {
            x: 12
            width: parent.width - 24 - (delChat.visible ? 28 : 0)
            anchors.verticalCenter: parent.verticalCenter
            PText { width: parent.width; text: chatRow.c.title; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight }
            PText { width: parent.width; text: panel.ago(chatRow.c.updated) + " · " + chatRow.c.messages.length + " messages"; font.pixelSize: 11; color: m3.outline; elide: Text.ElideRight }
          }
          // Supprimer : croix au survol
          Rectangle {
            id: delChat
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            radius: 12
            visible: chatRow.containsMouse || delMouse.containsMouse
            color: delMouse.containsMouse ? m3.error : m3.surfaceHighest
            PIcon { anchors.centerIn: parent; text: "\u{F0156}"; font.pixelSize: 13; color: delMouse.containsMouse ? m3.surface : m3.inkVariant }
            MouseArea { id: delMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.deleteChat(chatRow.c.id) }
          }
        }
      }
      PText { anchors.centerIn: chatsList; visible: panel.chats.length === 0; text: "Aucune discussion"; color: m3.outline }
    }

    Card {
      id: chatCard
      x: 276
      y: 60
      width: parent.width - x - 16
      height: parent.height - y - 16

      CardTitle { icon: "\u{F0B79}"; title: "Chat"; sub: "Local, via Ollama · " + panel.model }
      Row {
        anchors.right: parent.right
        anchors.rightMargin: 16
        y: 18
        spacing: 6
        IconButton { visible: panel.chatBusy; icon: "\u{F04DB}"; onClicked: chatProc.running = false }
        // Réglages : choisir, installer, supprimer des modèles
        IconButton { icon: "\u{F0493}"; active: panel.chatSettings; onClicked: { panel.chatSettings = !panel.chatSettings; panel.rmArmed = "" } }
      }

      PList {
        id: chatList
        x: 18
        y: 70
        width: parent.width - 36
        height: chatField.y - y - 12
        spacing: 10
        model: chat
        // Suit la réponse en cours, sauf si on est remonté lire plus haut
        property bool follow: true
        onMovementEnded: follow = atYEnd
        onContentHeightChanged: if (follow) positionViewAtEnd()
        onCountChanged: { follow = true; positionViewAtEnd() }

        delegate: Item {
          id: msg
          required property string role
          required property string content
          readonly property bool mine: role === "user"
          width: ListView.view.width
          height: bubble.height

          Rectangle {
            id: bubble
            anchors.right: msg.mine ? parent.right : undefined
            width: Math.min(msg.width * 0.8, msgText.implicitWidth + 28)
            height: msgText.height + 20
            radius: 18
            color: msg.mine ? m3.primaryContainer : m3.surfaceHigh

            TextEdit {
              id: msgText
              x: 14
              y: 10
              width: Math.min(msg.width * 0.8 - 28, implicitWidth)
              readOnly: true
              selectByMouse: true
              wrapMode: TextEdit.Wrap
              // Le texte de l'utilisateur reste brut ; la réponse est en Markdown (code, listes, gras)
              textFormat: msg.mine ? TextEdit.PlainText : TextEdit.MarkdownText
              text: msg.content || (panel.chatBusy ? "…" : "")
              color: msg.mine ? m3.inkPrimaryContainer : m3.ink
              selectionColor: m3.primary
              selectedTextColor: m3.inkPrimary
              font.family: m3.font
              font.pixelSize: 13
            }
          }
        }
      }

      Column {
        anchors.centerIn: chatList
        visible: chat.count === 0
        spacing: 6
        PIcon { anchors.horizontalCenter: parent.horizontalCenter; text: "\u{F0B79}"; font.pixelSize: 40; color: m3.outlineVariant }
        PText { anchors.horizontalCenter: parent.horizontalCenter; text: "Discute avec " + panel.model + ", entièrement en local"; color: m3.inkVariant }
        PText { anchors.horizontalCenter: parent.horizontalCenter; text: "Clique dans le champ, écris, Entrée pour envoyer"; font.pixelSize: 11; color: m3.outline }
      }

      Rectangle {
        id: chatField
        x: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        width: parent.width - 36
        height: 44
        radius: 22
        color: m3.surfaceHigh
        border.width: 2
        border.color: chatInput.activeFocus ? m3.primary : "transparent"

        TextInput {
          id: chatInput
          x: 18
          width: parent.width - 70
          anchors.verticalCenter: parent.verticalCenter
          color: m3.ink
          selectionColor: m3.primaryContainer
          font.family: m3.font
          font.pixelSize: 13
          clip: true
          onAccepted: if (!panel.chatBusy) { panel.sendChat(text); text = "" }
          Keys.onEscapePressed: focus = false
        }
        PText { x: 18; anchors.verticalCenter: parent.verticalCenter; visible: chatInput.text === "" && !chatInput.activeFocus; text: "Écris un message…"; color: m3.outline }
        IconButton {
          anchors.right: parent.right
          anchors.rightMargin: 5
          anchors.verticalCenter: parent.verticalCenter
          icon: "\u{F048A}"
          active: chatInput.text.trim() !== "" && !panel.chatBusy
          onClicked: { panel.sendChat(chatInput.text); chatInput.text = "" }
        }
      }

      // Réglages des modèles, par-dessus la discussion
      Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: m3.surfaceC
        visible: panel.chatSettings
        // Absorbe les clics et la molette destinés à la discussion en dessous
        MouseArea { anchors.fill: parent; onWheel: function(w) { w.accepted = true } }

        CardTitle { icon: "\u{F0493}"; title: "Modèles"; sub: "Choisis le modèle des réponses, installe-en d'autres depuis ollama.com/library" }
        IconButton {
          anchors.right: parent.right
          anchors.rightMargin: 16
          y: 18
          icon: "\u{F0156}"
          onClicked: { panel.chatSettings = false; panel.rmArmed = "" }
        }

        PList {
          id: modelsList
          x: 10
          y: 74
          width: parent.width - 20
          height: Math.min(contentHeight, 200)
          model: panel.modelList

          delegate: ListRow {
            id: modelRow
            required property var modelData
            on: modelData.name === panel.model
            height: 44
            onClicked: panel.setModel(modelData.name)

            PIcon { x: 12; anchors.verticalCenter: parent.verticalCenter; text: modelRow.on ? "\u{F0134}" : "\u{F0130}"; color: modelRow.on ? m3.primary : m3.outline }
            PText { x: 42; anchors.verticalCenter: parent.verticalCenter; text: modelRow.modelData.name; font.weight: Font.Medium }
            PText {
              anchors.right: rmButton.left
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              text: panel.bytes(modelRow.modelData.size)
              font.pixelSize: 12
              color: m3.inkVariant
            }
            Rectangle {
              id: rmButton
              anchors.right: parent.right
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              readonly property bool armed: panel.rmArmed === modelRow.modelData.name
              width: armed ? rmText.implicitWidth + 24 : 30
              height: 30
              radius: 15
              color: armed || rmMouse.containsMouse ? m3.error : m3.surfaceHighest

              Behavior on width { NumberAnimation { duration: 150 } }

              PIcon { anchors.centerIn: parent; visible: !parent.armed; text: "\u{F01B4}"; font.pixelSize: 15; color: rmMouse.containsMouse ? m3.surface : m3.inkVariant }
              PText { id: rmText; anchors.centerIn: parent; visible: parent.armed; text: "Supprimer ?"; font.pixelSize: 12; font.weight: Font.Medium; color: m3.surface }
              MouseArea { id: rmMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.removeModel(modelRow.modelData.name) }
            }
          }
        }
        PText { x: 18; y: 84; visible: panel.modelList.length === 0; text: "Aucun modèle trouvé (Ollama arrêté ?)"; color: m3.inkVariant }

        Column {
          x: 18
          y: modelsList.y + Math.max(modelsList.height, 40) + 18
          width: parent.width - 36
          spacing: 10

          PText { text: "Installer un modèle"; font.pixelSize: 14; font.weight: Font.DemiBold }
          Rectangle {
            width: parent.width
            height: 44
            radius: 22
            color: m3.surfaceHigh
            border.width: 2
            border.color: pullInput.activeFocus ? m3.primary : "transparent"

            TextInput {
              id: pullInput
              x: 18
              width: parent.width - 150
              anchors.verticalCenter: parent.verticalCenter
              color: m3.ink
              selectionColor: m3.primaryContainer
              font.family: m3.font
              font.pixelSize: 13
              clip: true
              onAccepted: { panel.pullModel(text); text = "" }
              Keys.onEscapePressed: focus = false
            }
            PText { x: 18; anchors.verticalCenter: parent.verticalCenter; visible: pullInput.text === "" && !pullInput.activeFocus; text: "Nom du modèle, ex. gemma3:12b"; color: m3.outline }
            Rectangle {
              anchors.right: parent.right
              anchors.rightMargin: 5
              anchors.verticalCenter: parent.verticalCenter
              width: 118
              height: 34
              radius: 17
              color: panel.pulling ? m3.surfaceHighest : pullMouse.containsMouse ? Qt.lighter(m3.primary, 1.12) : m3.primary
              PText { anchors.centerIn: parent; text: panel.pulling ? "En cours…" : "Installer"; font.weight: Font.Medium; color: panel.pulling ? m3.inkVariant : m3.inkPrimary }
              MouseArea { id: pullMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { panel.pullModel(pullInput.text); pullInput.text = "" } }
            }
          }
          // Suggestions : un clic remplit le champ
          Flow {
            width: parent.width
            spacing: 6
            Repeater {
              model: panel.modelSuggestions.filter(s => !panel.modelList.some(m => m.name === s))
              Rectangle {
                required property string modelData
                width: sugText.implicitWidth + 24
                height: 30
                radius: 15
                color: sugMouse.containsMouse ? m3.surfaceHighest : m3.surfaceHigh
                PText { id: sugText; anchors.centerIn: parent; text: parent.modelData; font.pixelSize: 12; color: m3.inkVariant }
                MouseArea { id: sugMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pullInput.text = parent.modelData }
              }
            }
          }
          // Progression du téléchargement
          Column {
            width: parent.width
            spacing: 6
            visible: panel.pullStatus !== ""
            PText { width: parent.width; text: panel.pullName + " · " + panel.pullStatus + (panel.pullProgress >= 0 ? " · " + Math.round(panel.pullProgress * 100) + " %" : ""); font.pixelSize: 12; color: panel.pullStatus.charAt(0) === "⚠" ? m3.error : m3.inkVariant; elide: Text.ElideRight }
            Rectangle {
              width: parent.width
              height: 6
              radius: 3
              color: m3.surfaceHighest
              visible: panel.pullProgress >= 0
              Rectangle { width: Math.max(6, parent.width * panel.pullProgress); height: 6; radius: 3; color: m3.primary }
            }
          }
        }
      }
    }
  }

  // Lecteur détaché : fenêtre normale que Hyprland peut tuiler ; la fermer (SUPER+W) le rattache à l'îlot
  property bool musicDetached: false
  LazyLoader {
    active: panel.musicDetached

    FloatingWindow {
      title: "Musique"
      color: m3.surfaceC
      implicitWidth: 560
      implicitHeight: 240
      minimumSize: Qt.size(420, 222)
      onVisibleChanged: if (!visible) panel.musicDetached = false

      MusicCard {
        anchors.fill: parent
        radius: 0
        detachable: false
        live: true
        onRun: function(command) { if (panel.island.bar) panel.island.bar.run(command) }
      }
    }
  }

  // Barre d'onglets, comme celle de caelestia-windows ; la molette passe aussi d'un onglet à l'autre
  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    y: 12
    width: tabRow.implicitWidth + 8
    height: 40
    radius: 20
    color: m3.surfaceC

    Row {
      id: tabRow
      anchors.centerIn: parent
      spacing: 2

      Repeater {
        model: panel.tabs
        Rectangle {
          required property var modelData
          required property int index
          readonly property bool on: panel.page === index
          width: tabContent.implicitWidth + 32
          height: 32
          radius: 16
          color: on ? m3.primary : tabMouse.containsMouse ? m3.surfaceHigh : "transparent"

          Behavior on color { ColorAnimation { duration: 150 } }

          Row {
            id: tabContent
            anchors.centerIn: parent
            spacing: 8
            PIcon { text: parent.parent.modelData.icon; font.pixelSize: 16; color: parent.parent.on ? m3.inkPrimary : m3.inkVariant }
            PText { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.modelData.label; font.weight: Font.Medium; color: parent.parent.on ? m3.inkPrimary : m3.ink }
          }
          MouseArea { id: tabMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.page = parent.index }
        }
      }
    }
  }
}
