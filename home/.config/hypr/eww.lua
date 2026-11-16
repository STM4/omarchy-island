-- Barre Omarchy Cotton Candy : clone satoum.bar (~/.config/omarchy/plugins/satoum.bar) + modules
-- ~/.config/omarchy/bar/modules/cc-*.qml. eww n'est plus lancé : ses derniers panneaux (bureaux, debug)
-- sont dans l'onglet Outils de l'îlot ; il ne reste que ses scripts de données (~/.config/eww/bar/scripts).
-- Flou derrière la pilule seulement (ignore_alpha : la marge transparente autour reste nette).
hl.layer_rule({ match = { namespace = "omarchy-bar" }, blur = true, ignore_alpha = 0.1 })
-- Notifications en verre (satoum.notifications, NotificationCard.qml) : flou derrière les cartes, pas sous leur ombre
hl.layer_rule({ match = { namespace = "omarchy-notifications" }, blur = true, ignore_alpha = 0.25 })
