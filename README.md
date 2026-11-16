# Îlot Omarchy

Îlot façon caelestia pour la barre Omarchy (Quickshell / Hyprland) : pilule accrochée au bord haut de l'écran (heure, bureaux, météo, notifications, son…) qui s'ouvre en panneau à 6 onglets : Accueil, Média, Performance, Apps, Outils, Chat (Ollama local).

## Contenu (`home/` = arborescence de `~`)

| Chemin | Rôle |
|---|---|
| `.config/omarchy/bar/modules/` | `cc-island.qml` (pilule + fenêtre), `IslandPanel.qml` (onglets), `IslandTheme.qml` (couleurs du thème actif), `Feed.qml`, `cc.js` |
| `.config/eww/bar/scripts/` | scripts de données (notifs, réseau, perf, musique, bureaux…) |
| `.config/omarchy/plugins/satoum.bar` | barre réduite à l'îlot (`islandOnly`, mode fusionné) |
| `.config/omarchy/plugins/satoum.notifications` | notifications en verre façon Liquid Glass |
| `.config/omarchy/shell.json`, `island-apps.txt` | disposition de la barre, applis favorites et dossiers |
| `.config/hypr/eww.lua` | règle de flou des notifications |
| `.local/bin/` | `desk-save`, `desk-restore`, `gamerun`, `hypr-minimize` |

## Utilisation

```bash
./ilot save ["message"]   # copie l'état actuel ici, commit, push
./ilot install            # remet les fichiers en place, puis : omarchy restart shell
```

Les fichiers vivent à leur emplacement normal ; ce dépôt n'en garde qu'une copie.
