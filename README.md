# Îlot Omarchy

Îlot façon caelestia pour la barre Omarchy (Quickshell / Hyprland) : pilule accrochée au bord haut de l'écran (heure, bureaux, météo, notifications, son…) qui s'ouvre en panneau à 6 onglets : Accueil, Média, Performance, Apps, Outils, Chat (Ollama local).

## Contenu (`home/` = arborescence de `~`)

| Chemin | Rôle |
|---|---|
| `.config/omarchy/bar/modules/` | `cc-island.qml` (pilule + fenêtre), `IslandPanel.qml` (onglets), `IslandTheme.qml` (couleurs du thème actif), `Feed.qml`, `cc.js`, petits modules |
| `.config/eww/bar/` | `scripts/` de données (notifs, réseau, perf, musique, bureaux…) et `99-fans.rules` (règle udev des ventilateurs, à installer à la main) |
| `.config/omarchy/plugins/satoum.bar` | barre réduite à l'îlot (`islandOnly`, mode fusionné) |
| `.config/omarchy/plugins/satoum.notifications` | notifications en verre façon Liquid Glass |
| `.config/omarchy/island-apps.txt` | applis favorites et dossiers |
| `.config/hypr/eww.lua` | règle de flou des notifications |
| `.local/bin/` | `desk-save`, `desk-restore`, `gamerun`, `hypr-minimize`, `sudo-askpass` |

## Utilisation

```bash
./ilot deps               # paquets nécessaires (pacman) ; optionnels : ollama, docker, nvme-cli, lsfg-vk
./ilot install            # copie les fichiers (ce qui est remplacé est sauvegardé dans ~/.local/share/ilot-backup/), puis ilot on
./ilot on                 # active l'îlot : barre satoum.bar + notifications en verre
./ilot off                # remet la barre et les notifications d'avant
./ilot save ["message"]   # copie l'état actuel ici, commit, push
```

`shell.json` n'est jamais écrasé : `on` ne change que le bloc `bar` et les notifications, et mémorise
la barre d'avant dans `~/.config/omarchy/ilot-avant.json` pour que `off` la remette. Le reste
(veille, autres plugins, dock) n'est pas touché. Nécessite Omarchy.

Les fichiers vivent à leur emplacement normal ; ce dépôt n'en garde qu'une copie.
