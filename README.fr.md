<p align="center"><a href="README.md">English</a> · <b>Français</b> · <a href="README.es.md">Español</a></p>

# relais-library

**Le catalogue officiel de scripts et de configurations types pour [Relais](https://github.com/Ops-Lorva/relais).**

Un hub Relais lit ce dépôt comme une *source*. Chaque script et chaque configuration type apparaît, en lecture seule, dans le catalogue de scripts et dans la bibliothèque du hub. Un administrateur peut copier un élément dans sa propre bibliothèque pour l'adapter.

Les scripts sont écrits pour les techniciens réseau sur le terrain : pousser une configuration ou une image système, sauvegarder, diagnostiquer, régler des ports et des VLAN, retrouver un mot de passe perdu, inventorier un réseau. Cisco IOS et IOS-XE d'abord.

> Écrit pour Relais 1.0 et suivantes. Un hub fait les vérifications de `relais-hub check-library` quand il lit la source.

## Organisation

Le catalogue est rangé par constructeur, ou par domaine pour ce qui ne dépend d'aucun constructeur :

```
relais-library.yaml                        en-tête du catalogue (format, nom, description)
<constructeur>/scripts/<famille>/<slug>/   un script : relais.yaml + run.sh
<constructeur>/configs/<famille>/<nom>/    une configuration type : fichier.yaml + le fichier
network/scripts/<slug>/                    scripts indépendants du constructeur (sur le boîtier)
tests/                                     un test par script, bibliothèque d'aide factice
tools/verifier.py                          règles de la maison (complète relais-hub check-library)
docs/scripts.md                            écrire un script pour ce catalogue (en anglais)
```

Le hub trouve un élément où qu'il soit : un dossier qui contient `relais.yaml` est un script, un dossier qui contient `fichier.yaml` une configuration type. Le chemin parent d'un élément (`cisco/scripts/ios`) devient son dossier dans le hub. Les slugs (noms des dossiers d'éléments) sont uniques dans tout le catalogue.

Scripts, manifestes et messages sont en anglais. Les clés des manifestes (`nom`, `parametres`, `libelle`…), les identifiants de paramètres et les valeurs des choix font partie du format Relais et ne changent pas.

Le dépôt ne contient aucune image système (licences) : chacun fournit les siennes. Aucun fichier ne dépasse 16 Mio.

## Scripts

| Dossier | Script | Ce qu'il fait |
|---|---|---|
| `cisco/scripts/ios` | `push-config` | Pousse un fichier de configuration depuis le boîtier (TFTP ou HTTP) dans la startup-config (remplacée) ou la running-config (fusionnée) |
| `cisco/scripts/ios` | `push-ios` | Pousse une image IOS : place libre, copie, `verify /md5`, `boot system` (ancienne image gardée en secours), enregistrement, redémarrage sur demande |
| `cisco/scripts/ios` | `ios-upgrade` | Mise à jour IOS assistée lancée par le client depuis une opération préparée : chaque garde-fou revérifié, configuration envoyée au hub d'abord, version contrôlée au retour, alerte si l'équipement ne revient pas |
| `cisco/scripts/ios` | `replace-config` | Remplace toute la running-config (`configure replace` avec retour arrière automatique) |
| `cisco/scripts/ios` | `backup-config` | Fait copier par l'équipement sa running-config et sa startup-config vers le boîtier en TFTP ; le hub les range dans les configurations du site |
| `cisco/scripts/ios` | `get-config` | Récupère la running-config, la startup-config et `show version` par la session, envoyées au hub en fichiers ; les configurations sont rangées dans les configurations du site (rôle `sauvegarde-config`, panneau « Sauvegarder la configuration ») |
| `cisco/scripts/ios` | `diagnostic` | Relevé d'état en lecture seule |
| `cisco/scripts/ios` | `inventory` | Inventaire lisible : logiciel, numéros de série et modules, voisins CDP/LLDP, interfaces, en rapport Markdown envoyé au hub ; donne les interfaces et les VLAN aux formulaires (rôle `inventaire`, bouton « Lire ») |
| `cisco/scripts/ios` | `base-config` | Nom, domaine, utilisateur local, enable secret, bannière, NTP, SSH v2, VTY |
| `cisco/scripts/ios` | `vlan-trunk` | Crée un VLAN et l'ajoute aux trunks 802.1Q |
| `cisco/scripts/ios` | `access-ports` | Ports d'accès : VLAN données et voix, PortFast, BPDU Guard |
| `cisco/scripts/ios` | `port-security` | Sécurité de port : réglage, état, remise en service |
| `cisco/scripts/ios` | `errdisable` | Ports en err-disabled : cause, remise en service, récupération automatique |
| `cisco/scripts/ios` | `find-mac` | Trouve le port d'une adresse MAC ; à la demande, suit CDP de switch en switch (adresses privées seulement) |
| `cisco/scripts/ios` | `cable-test` | Test de câble TDR, expliqué paire par paire |
| `cisco/scripts/ios` | `poe-restart` | Coupe et rétablit le PoE de ports |
| `cisco/scripts/ios` | `cdp-descriptions` | Descriptions d'interfaces depuis les voisins CDP et LLDP |
| `cisco/scripts/ios` | `monitoring` | SNMPv3, syslog, fuseau horaire, NTP |
| `cisco/scripts/ios` | `dhcp-snooping` | DHCP snooping avec ports de confiance |
| `cisco/scripts/ios` | `flash-cleanup` | Liste les images inactives de la flash, supprime celles qu'on nomme après confirmation |
| `cisco/scripts/ios` | `password-recovery` | Récupération de mot de passe par le ROMMON (console) |
| `cisco/scripts/ios` | `factory-reset` | Remise à zéro (console) |
| `cisco/scripts/iosxe` | `push-ios-install` | Mise à jour de toute une pile en mode INSTALL, version contrôlée sur chaque membre |
| `cisco/scripts/iosxe` | `ios-upgrade-install` | Mise à jour assistée d'un commutateur seul en mode INSTALL, lancée par le client depuis une opération préparée |
| `cisco/scripts/iosxe` | `bundle-to-install` | Passe un Catalyst 9000 du mode BUNDLE au mode INSTALL |
| `cisco/scripts/iosxe` | `stack-status` | Membres et câbles de pile, priorité, renumérotation |
| `cisco/scripts/iosxe` | `install-cleanup` | `install remove inactive` |
| `cisco/scripts/router` | `router-internet-base` | WAN (DHCP ou fixe), NAT overload, DHCP LAN, administration depuis le LAN seulement |
| `cisco/scripts/router` | `router-diagnostic` | Relevé d'état d'un routeur |
| `network/scripts` | `discovery` | Inventaire non intrusif des équipements joignables depuis le boîtier (ARP, ping, liste courte de ports, LLDP/CDP, DHCP, mDNS, NetBIOS), en rapport Markdown ; s'exécute sur le boîtier |

Configurations types (`cisco/configs/`) : `access-switch-base`, `core-switch-base`, `isr-router-base`. À adapter avant envoi : les lignes à changer sont marquées `ADAPT`.

Chaque `relais.yaml` porte `compatibilite` et `notes`. Lisez-les : certaines commandes dépendent de la plateforme ou de la version du logiciel.

## Contrat d'exécution (résumé)

Le contrat complet est dans [docs/scripts.md](docs/scripts.md). En bref :

- les paramètres arrivent en variables d'environnement `RELAIS_PARAM_<ID>` (ID en majuscules). Un paramètre `fichier` donne le nom servi par le boîtier, plus `RELAIS_PARAM_<ID>_MD5` et `RELAIS_PARAM_<ID>_TAILLE` (octets). Le boîtier sert le fichier en TFTP (port 69) et en HTTP (port 8069) ;
- un paramètre identifiant donne `RELAIS_<ID>_USER`, `_PASS` et `_ENABLE`, utilisés par la bibliothèque d'aide ; les identifiants appartiennent au site et n'apparaissent jamais sur une ligne de commande ni dans la sortie ;
- `RELAIS_CONNEXION` vaut `console:<n>`, `ssh:<adresse>` ou `telnet:<adresse>` ; les valeurs d'un choix multiple sont séparées par une espace ;
- la bibliothèque d'aide shell est chargée depuis `RELAIS_AIDE` : `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`, `relais_deposer`, `relais_fin` ;
- le boîtier n'accepte un dépôt TFTP que pendant une exécution, depuis l'adresse de l'équipement annoncée par `relais_ip_vers` ;
- l'avancement s'écrit en lignes `@etape N ok|ko message`. Code de retour 0 = réussi ; sinon la dernière ligne dit pourquoi ;
- rien de destructif sans paramètre de confirmation explicite, aucun équipement laissé en ROMMON, et chaque paramètre en texte libre est vérifié contre une liste blanche avant d'atteindre l'équipement.

## Tests

```sh
sh tests/lancer.sh               # validateur + tous les tests
sh tests/lancer.sh push-ios      # un seul script, par son slug
RELAIS_AIDE=reelle sh tests/lancer.sh   # mêmes tests à travers la vraie relais.sh (RELAIS_DEPOT=<dépôt Relais>)
```

Il faut `sh`, `awk` et Python 3 avec PyYAML (pour le validateur). Chaque cas de test écrit dans un dossier temporaire neuf, sous `$TMPDIR`.

## Licence

MIT. Voir [LICENSE](LICENSE).
