import QtQuick
import Quickshell.Io

// defpoll (interval en ms) ou deflisten (interval 0) d'eww : chaque ligne écrite par `command` (bash),
// en JSON quand c'en est, arrive dans `value`. Un écouteur arrêté est relancé au bout de 3 s.
Item {
  id: feed

  property string command
  property int interval: 0
  property bool active: true
  property var value

  visible: false
  onActiveChanged: proc.running = active

  // Relève tout de suite (après une modification), sans attendre l'intervalle
  function refresh() { proc.running = true }
  Component.onCompleted: proc.running = active

  Process {
    id: proc
    // Sans ça, les tubes des scripts (pactl subscribe, playerctl -F…) restaient orphelins à chaque arrêt du flux
    // ou du shell (Qt tue le processus par SIGKILL, ses enfants survivent) et finissaient par saturer PipeWire
    // (« too many client connections »). Deux étages : l'enveloppe meurt avec le shell (pdeathsig KILL) ; la
    // commande tourne dans sa propre session (setsid), dont le chef tue tout le groupe dès que l'enveloppe meurt.
    command: ["setpriv", "--pdeathsig", "KILL", "--", "bash", "-c",
              "setsid setpriv --pdeathsig TERM -- bash -c 'trap \"trap - TERM; kill 0\" TERM HUP; eval \"$FEED_CMD\" & wait' & wait"]
    environment: ({ FEED_CMD: feed.command })
    stdout: SplitParser {
      property string last
      onRead: function(line) {
        // Ligne identique : on garde l'objet, sinon les listes qui en dépendent sont recréées à chaque relevé
        if (line === last) return
        last = line
        try { feed.value = JSON.parse(line) } catch (e) { feed.value = line }
      }
    }
  }

  Timer {
    interval: feed.interval > 0 ? feed.interval : 3000
    running: feed.active && (feed.interval > 0 || !proc.running)
    repeat: true
    onTriggered: proc.running = true
  }
}
